#!/usr/bin/env bash
# Antigravity × (Codex CLI 主力 / Claude Code CLI 降级) 环境检测、故障识别与非 Rex 兜底脚本
# 常规 Rex 协作场景：
#   - Stage 0 使用 `check` / `check --probe` 检测 Codex 与 Claude Code 双引擎可用性；
#   - Stage 4/5 使用 `classify` 辅助判断 Rex 分屏抓取文本是否触发 Codex 额度耗尽或不可恢复故障；
#   - 严禁在 Rex 内用 exec/resume 将 Codex/Claude 隐藏为后台 task！
# exec / resume 仅限当前明确不在 Rex 环境内且经用户显式授权降级时使用。
# 支持模式: check | classify | plan | exec | resume

set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  codex_bridge.sh check [--probe] [--probe-timeout <sec>]
  codex_bridge.sh classify [--file <path>]
  codex_bridge.sh plan   --cwd <dir> --prompt-file <file> --out <file> [--engine auto|codex|claude] [--meta <file>] [--events <file>] [--log <file>] [--model <m>] [--effort <e>] [--image <file> ...] [--keep-session]
  codex_bridge.sh exec   --cwd <dir> --prompt-file <file> --out <file> [--engine auto|codex|claude] [--meta <file>] [--events <file>] [--log <file>] [--sandbox <mode>] [--model <m>] [--effort <e>] [--image <file> ...] [--worktree]
  codex_bridge.sh resume (--session-id <id> | --meta <exec_meta.json>) --prompt-file <file> --out <file> [--engine auto|codex|claude] [--cwd <dir>] [--out-meta <file>] [--events <file>] [--log <file>] [--model <m>] [--effort <e>] [--image <file> ...]

Notes:
  - Codex 编码阶段（exec/resume）默认沿用 ~/.codex/config.toml 中的模型与推理配置。
  - Codex 双方案规划阶段（plan）默认显式使用 gpt-6.3-astra + model_reasoning_effort="ultra"（可通过 --model / --effort 或 CODEX_PLAN_MODEL / CODEX_PLAN_EFFORT 覆盖）。
  - Claude Code 默认不覆写 --model / --effort，完整沿用 ~/.claude/settings.json 中已配置的默认模型与网关。
  - --engine 默认值为 auto：优先 Codex，若 Codex 缺失、无额度、限流、认证失败或服务异常，自动无缝降级至 Claude Code CLI。
  - 在 Rex 环境下请直接通过 rex split 在当前 Tab 内打开可见分屏运行 Codex 或 Claude（Stage 1 只读规划屏与 Stage 4/5 编码屏均须同 Tab 可见，并先用 rex window rename 重命名当前 Tab），不要使用本脚本隐藏后台执行，也不要擅自新建独立 Tab。
  - plan 模式强制锁定只读权限（Codex read-only / Claude plan），防止误改仓库文件。
EOF
}

resolve_bin() {
  local name="$1"
  local found=""
  if command -v "${name}" >/dev/null 2>&1; then
    found="$(command -v "${name}")"
  else
    # 优先扫描 nvm（按版本号倒序选最新，避免依赖 BSD sort -V）
    if [[ -d "${HOME}/.nvm/versions/node" ]]; then
      local dir
      while IFS= read -r dir; do
        if [[ -x "${dir}/bin/${name}" ]]; then
          found="${dir}/bin/${name}"
          export PATH="${dir}/bin:${PATH}"
          break
        fi
      done < <(python3 -c '
import os, re, sys
root = sys.argv[1]
def ver_key(name):
    return tuple(int(x) for x in re.findall(r"\d+", name))
entries = [os.path.join(root, d) for d in os.listdir(root) if os.path.isdir(os.path.join(root, d))]
entries.sort(key=lambda p: ver_key(os.path.basename(p)), reverse=True)
for e in entries:
    print(e)
' "${HOME}/.nvm/versions/node" 2>/dev/null)
    fi

    if [[ -z "${found}" ]]; then
      local -a cands=(
        "/opt/homebrew/bin/${name}"
        "/usr/local/bin/${name}"
        "${HOME}/.local/bin/${name}"
        "${HOME}/.volta/bin/${name}"
        "${HOME}/.pnpm/${name}"
        "${HOME}/.bun/bin/${name}"
        "${HOME}/.cargo/bin/${name}"
      )
      if [[ "${name}" == "codex" ]]; then
        cands+=("/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
      fi
      local cand
      for cand in "${cands[@]}"; do
        if [[ -x "${cand}" ]]; then
          found="${cand}"
          export PATH="$(dirname "${cand}"):${PATH}"
          break
        fi
      done
    fi
  fi

  printf '%s' "${found}"
}

resolve_codex_optional() {
  CODEX_BIN="$(resolve_bin "codex")"
}

resolve_claude_optional() {
  CLAUDE_BIN="$(resolve_bin "claude")"
}

is_git_repo() {
  local dir="$1"
  git -C "${dir}" rev-parse --is-inside-work-tree >/dev/null 2>&1
}

read_meta_field() {
  local meta_file="$1"
  local field="$2"
  python3 - "$meta_file" "$field" <<'PY'
import json, sys
path, field = sys.argv[1], sys.argv[2]
try:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if field == "session_id":
        print(data.get("session_id") or data.get("thread_id") or "")
    else:
        val = data.get(field, "")
        print(val if isinstance(val, str) else "")
except Exception:
    print("")
PY
}

# 检测文本/日志是否命中 Codex 额度耗尽、限流、认证或后端不可用等应触发降级的故障
classify_failure_text() {
  local target_file="${1:-}"
  python3 -c '
import json, re, sys

path = sys.argv[1] if len(sys.argv) > 1 else ""
if path and path != "-":
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            text = f.read()
    except Exception as e:
        print(json.dumps({
            "should_fallback": False,
            "category": "read_error",
            "matched": str(e),
            "account_wide": False,
        }, ensure_ascii=False, indent=2))
        sys.exit(0)
else:
    text = sys.stdin.read()

rules = [
    ("quota", True, [
        r"insufficient_quota",
        r"usage\s+limit",
        r"you[\x27\u2019]?ve\s+hit\s+your.*limit",
        r"hit\s+your\s+(?:usage|weekly|daily|rate|plan)\s+limit",
        r"quota\s+(?:exceeded|exhausted|reached|limit)",
        r"exceeded\s+your\s+current\s+quota",
        r"out\s+of\s+(?:credits|usage|quota)",
        r"billing\s+(?:hard\s+limit|issue|error|required)",
        r"credit\s+balance\s+is\s+too\s+low",
        r"plan\s+limit\s+reached",
        r"no\s+remaining\s+(?:credits|quota|usage)",
        r"额度(?:不足|已用完|耗尽|超限)",
    ]),
    ("rate_limit", True, [
        r"\b429\b.*(?:too\s+many\s+requests|rate\s+limit|limit|quota)",
        r"too\s+many\s+requests",
        r"rate[_\s-]?limit(?:ed|\s+exceeded|\s+reached)?",
        r"requests\s+per\s+(?:min|minute|hour|day)\s+limit",
        r"tokens\s+per\s+(?:min|minute|hour|day)\s+limit",
    ]),
    ("auth", True, [
        r"\b401\b.*(?:unauthorized|invalid|expired|auth)",
        r"\b403\b.*(?:forbidden|access\s+denied|suspended|account)",
        r"invalid[_\s-]?api[_\s-]?key",
        r"authentication\s+(?:failed|error|required)",
        r"token\s+(?:expired|invalid|revoked)",
        r"not\s+logged\s+in",
        r"please\s+log\s+in",
        r"session\s+expired",
    ]),
    ("service", False, [
        r"\b50[0234]\b.*(?:error|bad\s+gateway|unavailable|timeout|overloaded)",
        r"internal\s+server\s+error",
        r"service\s+unavailable",
        r"server\s+(?:error|overloaded)",
        r"connection\s+(?:refused|reset|timed\s+out|failed)",
        r"econnrefused|econnreset|etimedout|enotfound",
        r"stream\s+disconnected\s+before\s+completion",
        r"failed\s+to\s+connect\s+to",
        r"model[_\s-]?not[_\s-]?found",
    ]),
]

matched_cat = "none"
matched_snippet = ""
account_wide = False

for cat, is_acct, patterns in rules:
    for pat in patterns:
        m = re.search(pat, text, re.IGNORECASE)
        if m:
            matched_cat = cat
            start = max(0, m.start() - 40)
            end = min(len(text), m.end() + 80)
            matched_snippet = re.sub(r"\s+", " ", text[start:end]).strip()
            account_wide = is_acct
            break
    if matched_cat != "none":
        break

print(json.dumps({
    "should_fallback": matched_cat != "none",
    "category": matched_cat,
    "account_wide": account_wide,
    "matched": matched_snippet,
}, ensure_ascii=False, indent=2))
' "${target_file}"
}

cmd_classify() {
  local target_file="-"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --file) target_file="$2"; shift 2 ;;
      -h|--help) usage; exit 0 ;;
      *) echo "ERROR: 未知参数: $1" >&2; exit 2 ;;
    esac
  done
  classify_failure_text "${target_file}"
}

cmd_check() {
  local do_probe="false"
  local probe_timeout="20"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --probe) do_probe="true"; shift ;;
      --probe-timeout) probe_timeout="$2"; shift 2 ;;
      -h|--help) usage; exit 0 ;;
      *) echo "ERROR: 未知参数: $1" >&2; exit 2 ;;
    esac
  done

  resolve_codex_optional
  resolve_claude_optional

  local codex_version="" codex_login=""
  if [[ -n "${CODEX_BIN}" ]]; then
    codex_version="$("${CODEX_BIN}" --version 2>&1 || true)"
    codex_login="$("${CODEX_BIN}" login status 2>&1 || true)"
  fi

  local claude_version="" claude_auth=""
  if [[ -n "${CLAUDE_BIN}" ]]; then
    claude_version="$("${CLAUDE_BIN}" --version 2>&1 || true)"
    claude_auth="$("${CLAUDE_BIN}" auth status --json 2>&1 || true)"
  fi

  local probe_status="skipped"
  local probe_category="none"
  local probe_detail=""

  if [[ "${do_probe}" == "true" ]]; then
    if [[ -z "${CODEX_BIN}" ]]; then
      probe_status="failed"
      probe_category="missing"
      probe_detail="codex binary not found"
    else
      local tmp_probe_out
      tmp_probe_out="$(mktemp)"
      local probe_res
      probe_res="$(python3 - "${CODEX_BIN}" "${probe_timeout}" "${tmp_probe_out}" <<'PY'
import json, re, subprocess, sys

codex_bin, timeout_s, out_path = sys.argv[1], int(sys.argv[2]), sys.argv[3]
cmd = [
    codex_bin, "exec",
    "-s", "read-only",
    "--ephemeral",
    "--skip-git-repo-check",
    "-o", out_path,
    "Reply with exactly OK and nothing else.",
]
try:
    p = subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=timeout_s,
    )
    combined = (p.stdout or "") + "\n" + (p.stderr or "")
    out_text = ""
    try:
        with open(out_path, "r", encoding="utf-8", errors="replace") as f:
            out_text = f.read().strip()
    except Exception:
        pass
    if p.returncode == 0 and out_text:
        print(json.dumps({"status": "ok", "category": "ok", "detail": out_text[:120]}, ensure_ascii=False))
    else:
        snippet = re.sub(r"\s+", " ", combined).strip()[-240:]
        print(json.dumps({"status": "failed", "category": "error", "detail": snippet or f"exit_code={p.returncode}"}, ensure_ascii=False))
except subprocess.TimeoutExpired:
    print(json.dumps({"status": "failed", "category": "timeout", "detail": f"probe timed out after {timeout_s}s"}, ensure_ascii=False))
except Exception as e:
    print(json.dumps({"status": "failed", "category": "error", "detail": str(e)}, ensure_ascii=False))
PY
)"
      rm -f "${tmp_probe_out}" || true
      probe_status="$(printf '%s' "${probe_res}" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("status","failed"))')"
      probe_category="$(printf '%s' "${probe_res}" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("category","error"))')"
      probe_detail="$(printf '%s' "${probe_res}" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("detail",""))')"
      if [[ "${probe_status}" != "ok" && -n "${probe_detail}" ]]; then
        local cls
        cls="$(printf '%s' "${probe_detail}" | classify_failure_text -)"
        local cls_cat
        cls_cat="$(printf '%s' "${cls}" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("category","none"))')"
        if [[ "${cls_cat}" != "none" ]]; then
          probe_category="${cls_cat}"
        fi
      fi
    fi
  fi

  python3 - \
    "${CODEX_BIN}" "${codex_version}" "${codex_login}" "${HOME}/.codex/config.toml" \
    "${CLAUDE_BIN}" "${claude_version}" "${claude_auth}" "${HOME}/.claude/settings.json" \
    "${probe_status}" "${probe_category}" "${probe_detail}" <<'PY'
import json, os, re, sys

(
    codex_bin, codex_ver, codex_login, codex_cfg,
    claude_bin, claude_ver, claude_auth_raw, claude_cfg,
    probe_status, probe_category, probe_detail,
) = sys.argv[1:12]

# 解析 Codex config.toml
codex_toml = {"model": "", "model_reasoning_effort": "", "approval_policy": "", "sandbox_mode": ""}
if os.path.isfile(codex_cfg):
    with open(codex_cfg, "r", encoding="utf-8", errors="replace") as f:
        text = f.read()
    for k in list(codex_toml.keys()):
        m = re.search(rf'^\s*{k}\s*=\s*"([^"]+)"', text, re.MULTILINE)
        if m:
            codex_toml[k] = m.group(1)

# 容错解析 claude auth status --json（过滤可能伴随的尾部噪声字符）
claude_auth = {}
m_json = re.search(r"\{.*\}", claude_auth_raw, re.DOTALL)
if m_json:
    try:
        claude_auth = json.loads(m_json.group(0))
    except Exception:
        claude_auth = {"raw": claude_auth_raw.strip()[:200]}

# 脱敏解析 ~/.claude/settings.json（绝不输出任何 key/token）
claude_settings = {
    "model": "",
    "effortLevel": "",
    "tui": "",
    "has_custom_base_url": False,
    "has_auth_token": False,
    "anthropic_model_env": "",
    "has_auto_mode": False,
}
if os.path.isfile(claude_cfg):
    try:
        with open(claude_cfg, "r", encoding="utf-8", errors="replace") as f:
            s = json.load(f)
        claude_settings["model"] = str(s.get("model", "") or "")
        claude_settings["effortLevel"] = str(s.get("effortLevel", "") or "")
        claude_settings["tui"] = str(s.get("tui", "") or "")
        claude_settings["has_auto_mode"] = isinstance(s.get("autoMode"), dict) and len(s.get("autoMode")) > 0
        env = s.get("env") if isinstance(s.get("env"), dict) else {}
        claude_settings["has_custom_base_url"] = bool(env.get("ANTHROPIC_BASE_URL"))
        claude_settings["has_auth_token"] = bool(env.get("ANTHROPIC_AUTH_TOKEN") or env.get("ANTHROPIC_API_KEY"))
        claude_settings["anthropic_model_env"] = str(env.get("ANTHROPIC_MODEL", "") or "")
    except Exception:
        pass

codex_installed = bool(codex_bin)
codex_logged_in = ("logged in" in codex_login.lower())
codex_ready = codex_installed and codex_logged_in and (probe_status in ("ok", "skipped"))

claude_installed = bool(claude_bin)
claude_authed = bool(claude_auth.get("loggedIn")) or claude_settings["has_auth_token"]
claude_ready = claude_installed and claude_authed

fallback_reason = ""
if codex_ready:
    recommended = "codex"
elif claude_ready:
    recommended = "claude"
    if not codex_installed:
        fallback_reason = "codex_not_installed"
    elif not codex_logged_in:
        fallback_reason = "codex_not_logged_in"
    elif probe_status == "failed":
        fallback_reason = f"codex_probe_failed:{probe_category}"
else:
    recommended = "none"
    fallback_reason = "both_engines_unavailable"

# 保持向后兼容字段，同时输出双引擎结构
result = {
    "recommended_engine": recommended,
    "fallback_reason": fallback_reason,
    "codex_bin": codex_bin,
    "version": codex_ver.strip(),
    "login_status": codex_login.strip(),
    "config_toml": codex_toml,
    "codex": {
        "available": codex_ready,
        "bin": codex_bin,
        "version": codex_ver.strip(),
        "login_status": codex_login.strip(),
        "config_toml": codex_toml,
        "plan_defaults": {
            "model": os.environ.get("CODEX_PLAN_MODEL", "gpt-6.3-astra"),
            "reasoning_effort": os.environ.get("CODEX_PLAN_EFFORT", "ultra"),
        },
        "probe": {
            "status": probe_status,
            "category": probe_category,
            "detail": probe_detail,
        },
    },
    "claude": {
        "available": claude_ready,
        "bin": claude_bin,
        "version": claude_ver.strip(),
        "logged_in": claude_authed,
        "auth_method": claude_auth.get("authMethod", "settings_env" if claude_settings["has_auth_token"] else ""),
        "settings": claude_settings,
    },
}

print(json.dumps(result, ensure_ascii=False, indent=2))
PY
}

write_codex_meta_and_summary() {
  local mode="$1"
  local cwd="$2"
  local sandbox="$3"
  local exit_code="$4"
  local events_file="$5"
  local out_file="$6"
  local log_file="$7"
  local meta_file="$8"
  local fallback_sid="${9:-}"
  local effective_model="${10:-}"
  local effective_effort="${11:-}"

  python3 - "$mode" "$cwd" "$sandbox" "$exit_code" "$events_file" "$out_file" "$log_file" "$meta_file" "$fallback_sid" "$effective_model" "$effective_effort" <<'PY'
import json, os, sys
from datetime import datetime, timezone

mode, cwd, sandbox, exit_code_s, events_file, out_file, log_file, meta_file, fallback_sid, effective_model, effective_effort = sys.argv[1:12]
exit_code = int(exit_code_s)

thread_id = fallback_sid
usage = {}
last_agent_text = ""
errors = []

if os.path.isfile(events_file):
    with open(events_file, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line or not line.startswith("{"):
                continue
            try:
                ev = json.loads(line)
            except Exception:
                continue
            ev_type = ev.get("type")
            if ev_type == "thread.started" and ev.get("thread_id"):
                thread_id = ev["thread_id"]
            elif ev_type == "turn.completed" and isinstance(ev.get("usage"), dict):
                usage = ev["usage"]
            elif ev_type == "item.completed" and isinstance(ev.get("item"), dict):
                item = ev["item"]
                if item.get("type") == "agent_message" and isinstance(item.get("text"), str):
                    last_agent_text = item["text"]
                elif item.get("type") == "error" and isinstance(item.get("message"), str):
                    errors.append(item["message"])
            elif ev_type == "error" and isinstance(ev.get("message"), str):
                errors.append(ev["message"])

out_exists = os.path.isfile(out_file) and os.path.getsize(out_file) > 0
if not out_exists and last_agent_text:
    os.makedirs(os.path.dirname(os.path.abspath(out_file)), exist_ok=True)
    with open(out_file, "w", encoding="utf-8") as f:
        f.write(last_agent_text)

out_bytes = os.path.getsize(out_file) if os.path.isfile(out_file) else 0

meta = {
    "engine": "codex",
    "fallback_triggered": False,
    "fallback_reason": "",
    "mode": mode,
    "status": "ok" if exit_code == 0 else "error",
    "exit_code": exit_code,
    "session_id": thread_id,
    "thread_id": thread_id,
    "cwd": cwd,
    "sandbox": sandbox,
    "model_override": effective_model,
    "reasoning_effort_override": effective_effort,
    "out_file": os.path.abspath(out_file),
    "out_bytes": out_bytes,
    "events_file": os.path.abspath(events_file),
    "log_file": os.path.abspath(log_file),
    "usage": usage,
    "warnings_or_errors_count": len(errors),
    "errors_preview": errors[:5],
    "completed_at": datetime.now(timezone.utc).isoformat(),
}

if meta_file:
    os.makedirs(os.path.dirname(os.path.abspath(meta_file)), exist_ok=True)
    with open(meta_file, "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False, indent=2)

print(json.dumps({
    "engine": "codex",
    "fallback_triggered": False,
    "mode": meta["mode"],
    "status": meta["status"],
    "exit_code": meta["exit_code"],
    "session_id": meta["session_id"],
    "out_file": meta["out_file"],
    "out_bytes": meta["out_bytes"],
    "meta_file": os.path.abspath(meta_file) if meta_file else "",
    "usage": meta["usage"],
}, ensure_ascii=False, indent=2))
PY
}

write_claude_meta_and_summary() {
  local mode="$1"
  local cwd="$2"
  local perm_mode="$3"
  local exit_code="$4"
  local json_out_file="$5"
  local out_file="$6"
  local log_file="$7"
  local meta_file="$8"
  local fallback_triggered="$9"
  local fallback_reason="${10:-}"
  local fallback_sid="${11:-}"

  python3 - \
    "$mode" "$cwd" "$perm_mode" "$exit_code" "$json_out_file" \
    "$out_file" "$log_file" "$meta_file" "$fallback_triggered" "$fallback_reason" "$fallback_sid" <<'PY'
import json, os, re, sys
from datetime import datetime, timezone

(
    mode, cwd, perm_mode, exit_code_s, json_out_file,
    out_file, log_file, meta_file, fb_trig_s, fb_reason, fallback_sid
) = sys.argv[1:12]
exit_code = int(exit_code_s)
fb_trig = (fb_trig_s == "true")

session_id = fallback_sid
usage = {}
result_text = ""
is_error = False

if os.path.isfile(json_out_file):
    with open(json_out_file, "r", encoding="utf-8", errors="replace") as f:
        raw = f.read().strip()
    parsed = None
    if raw:
        try:
            parsed = json.loads(raw)
        except Exception:
            # 容错提取最后一个 JSON 对象
            for line in reversed(raw.splitlines()):
                line = line.strip()
                if line.startswith("{") and line.endswith("}"):
                    try:
                        parsed = json.loads(line)
                        break
                    except Exception:
                        pass
    if isinstance(parsed, dict):
        session_id = parsed.get("session_id") or session_id
        if isinstance(parsed.get("usage"), dict):
            usage = parsed["usage"]
        if isinstance(parsed.get("result"), str):
            result_text = parsed["result"]
        is_error = bool(parsed.get("is_error"))
    elif raw:
        result_text = raw

os.makedirs(os.path.dirname(os.path.abspath(out_file)), exist_ok=True)
with open(out_file, "w", encoding="utf-8") as f:
    f.write(result_text)

out_bytes = os.path.getsize(out_file) if os.path.isfile(out_file) else 0
effective_ok = (exit_code == 0 and not is_error)

meta = {
    "engine": "claude",
    "fallback_triggered": fb_trig,
    "fallback_reason": fb_reason,
    "mode": mode,
    "status": "ok" if effective_ok else "error",
    "exit_code": exit_code if exit_code != 0 else (1 if is_error else 0),
    "session_id": session_id,
    "cwd": cwd,
    "permission_mode": perm_mode,
    "out_file": os.path.abspath(out_file),
    "out_bytes": out_bytes,
    "events_file": os.path.abspath(json_out_file),
    "log_file": os.path.abspath(log_file),
    "usage": usage,
    "completed_at": datetime.now(timezone.utc).isoformat(),
}

if meta_file:
    os.makedirs(os.path.dirname(os.path.abspath(meta_file)), exist_ok=True)
    with open(meta_file, "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False, indent=2)

print(json.dumps({
    "engine": "claude",
    "fallback_triggered": fb_trig,
    "fallback_reason": fb_reason,
    "mode": meta["mode"],
    "status": meta["status"],
    "exit_code": meta["exit_code"],
    "session_id": meta["session_id"],
    "out_file": meta["out_file"],
    "out_bytes": meta["out_bytes"],
    "meta_file": os.path.abspath(meta_file) if meta_file else "",
    "usage": meta["usage"],
}, ensure_ascii=False, indent=2))
PY
}

run_claude_exec() {
  local mode="$1"
  local cwd="$2"
  local prompt_file="$3"
  local out_file="$4"
  local events_file="$5"
  local log_file="$6"
  local target_meta="$7"
  local session_id="$8"
  local model="$9"
  local effort="${10}"
  local fb_triggered="${11}"
  local fb_reason="${12}"
  local prepend_handoff="${13:-false}"

  resolve_claude_optional
  if [[ -z "${CLAUDE_BIN}" ]]; then
    echo "ERROR: 未能在本机找到 claude 可执行文件，无法降级执行。" >&2
    return 127
  fi

  local perm_mode="auto"
  if [[ "${mode}" == "plan" ]]; then
    perm_mode="plan"
  fi

  local -a cmd=("${CLAUDE_BIN}" "-p" "--permission-mode" "${perm_mode}" "--output-format" "json")

  # 默认严禁覆写 --model / --effort，完整沿用 ~/.claude/settings.json；仅当显式传入才附加
  if [[ -n "${model}" ]]; then
    cmd+=("--model" "${model}")
  fi
  if [[ -n "${effort}" ]]; then
    cmd+=("--effort" "${effort}")
  fi

  if [[ "${mode}" == "resume" && -n "${session_id}" ]]; then
    cmd+=("--resume" "${session_id}")
  fi

  local effective_prompt="${prompt_file}"
  local tmp_prompt=""
  if [[ "${prepend_handoff}" == "true" ]]; then
    tmp_prompt="$(mktemp)"
    cat > "${tmp_prompt}" <<'EOF'
[系统自动降级交接提示]
前序 Codex 执行器因额度耗尽或运行异常中断，现已自动切换由你（Claude Code）接管继续完成本任务。
请先执行 `git status --short` 与 `git diff --stat` 盘点当前工作目录中是否已有前序半成品改动：
- 保留正确且符合方案的已有代码；
- 修复缺失、冲突或未完成的部分，并完整跑通方案要求的全部验收命令。

--- 以下为原始任务说明 ---
EOF
    cat "${prompt_file}" >> "${tmp_prompt}"
    effective_prompt="${tmp_prompt}"
  fi

  local exit_code=0
  set +e
  if [[ -n "${cwd}" && -d "${cwd}" ]]; then
    (cd "${cwd}" && "${cmd[@]}" < "${effective_prompt}" > "${events_file}" 2> "${log_file}")
    exit_code=$?
  else
    "${cmd[@]}" < "${effective_prompt}" > "${events_file}" 2> "${log_file}"
    exit_code=$?
  fi
  set -e

  if [[ -n "${tmp_prompt}" ]]; then
    rm -f "${tmp_prompt}" || true
  fi

  write_claude_meta_and_summary \
    "${mode}" "${cwd}" "${perm_mode}" "${exit_code}" "${events_file}" \
    "${out_file}" "${log_file}" "${target_meta}" "${fb_triggered}" "${fb_reason}" "${session_id}"
  return "${exit_code}"
}

cmd_run() {
  local mode="$1"
  shift

  local engine="${DUAL_WORKFLOW_ENGINE:-auto}"
  local cwd=""
  local prompt_file=""
  local out_file=""
  local meta_file=""
  local out_meta_file=""
  local events_file=""
  local log_file=""
  local sandbox=""
  local model=""
  local effort=""
  local session_id=""
  local keep_session="false"
  local use_worktree="false"
  local -a images=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --engine) engine="$2"; shift 2 ;;
      --cwd) cwd="$2"; shift 2 ;;
      --prompt-file) prompt_file="$2"; shift 2 ;;
      --out) out_file="$2"; shift 2 ;;
      --meta) meta_file="$2"; shift 2 ;;
      --out-meta) out_meta_file="$2"; shift 2 ;;
      --events) events_file="$2"; shift 2 ;;
      --log) log_file="$2"; shift 2 ;;
      --sandbox) sandbox="$2"; shift 2 ;;
      --model) model="$2"; shift 2 ;;
      --effort) effort="$2"; shift 2 ;;
      --session-id) session_id="$2"; shift 2 ;;
      --image) images+=("$2"); shift 2 ;;
      --keep-session) keep_session="true"; shift ;;
      --worktree) use_worktree="true"; shift ;;
      -h|--help) usage; exit 0 ;;
      *) echo "ERROR: 未知参数: $1" >&2; usage >&2; exit 2 ;;
    esac
  done

  case "${engine}" in
    auto|codex|claude) ;;
    *) echo "ERROR: --engine 仅支持 auto | codex | claude，收到: ${engine}" >&2; exit 2 ;;
  esac

  if [[ -z "${prompt_file}" || ! -f "${prompt_file}" ]]; then
    echo "ERROR: 缺少有效的 --prompt-file" >&2
    exit 2
  fi
  if [[ -z "${out_file}" ]]; then
    echo "ERROR: 缺少 --out" >&2
    exit 2
  fi

  local out_dir
  out_dir="$(dirname "${out_file}")"
  mkdir -p "${out_dir}"

  [[ -z "${events_file}" ]] && events_file="${out_file}.events.jsonl"
  [[ -z "${log_file}" ]] && log_file="${out_file}.stderr.log"

  local target_meta="${meta_file}"
  local prev_engine=""
  if [[ "${mode}" == "resume" ]]; then
    if [[ -n "${meta_file}" && -f "${meta_file}" ]]; then
      [[ -z "${session_id}" ]] && session_id="$(read_meta_field "${meta_file}" "session_id")"
      [[ -z "${cwd}" ]] && cwd="$(read_meta_field "${meta_file}" "cwd")"
      prev_engine="$(read_meta_field "${meta_file}" "engine")"
    fi
    if [[ -z "${session_id}" && "${engine}" != "claude" ]]; then
      echo "ERROR: resume 模式需要通过 --session-id 或有效的 --meta 提供 session_id" >&2
      exit 2
    fi
    target_meta="${out_meta_file:-${out_file}.meta.json}"
    # 若前序本来就是 claude 会话且当前为 auto，直接用 claude resume
    if [[ "${engine}" == "auto" && "${prev_engine}" == "claude" ]]; then
      engine="claude"
    fi
  else
    if [[ -z "${cwd}" || ! -d "${cwd}" ]]; then
      echo "ERROR: 缺少有效的 --cwd 目录" >&2
      exit 2
    fi
    [[ -z "${target_meta}" ]] && target_meta="${out_file}.meta.json"
  fi

  # 直接指定 claude
  if [[ "${engine}" == "claude" ]]; then
    local claude_sid=""
    if [[ "${mode}" == "resume" && "${prev_engine}" == "claude" ]]; then
      claude_sid="${session_id}"
    fi
    local claude_mode="${mode}"
    if [[ "${mode}" == "resume" && -z "${claude_sid}" ]]; then
      claude_mode="exec"
    fi
    run_claude_exec \
      "${claude_mode}" "${cwd}" "${prompt_file}" "${out_file}" \
      "${events_file}" "${log_file}" "${target_meta}" "${claude_sid}" \
      "${model}" "${effort}" "false" "" "false"
    return $?
  fi

  # 尝试 Codex
  resolve_codex_optional
  if [[ -z "${CODEX_BIN}" ]]; then
    if [[ "${engine}" == "auto" ]]; then
      echo "WARN: 未找到 codex，自动降级至 Claude Code CLI 执行..." >&2
      local fb_mode="${mode}"
      [[ "${fb_mode}" == "resume" ]] && fb_mode="exec"
      run_claude_exec \
        "${fb_mode}" "${cwd}" "${prompt_file}" "${out_file}" \
        "${events_file}" "${log_file}" "${target_meta}" "" \
        "" "" "true" "codex_not_installed" "false"
      return $?
    else
      echo "ERROR: 未能在本机找到 codex 可执行文件。" >&2
      return 127
    fi
  fi

  local codex_model="${model:-${CODEX_MODEL:-}}"
  local codex_effort="${effort:-${CODEX_REASONING_EFFORT:-}}"
  if [[ "${mode}" == "plan" ]]; then
    codex_model="${codex_model:-${CODEX_PLAN_MODEL:-gpt-6.3-astra}}"
    codex_effort="${codex_effort:-${CODEX_PLAN_EFFORT:-ultra}}"
  fi

  local -a cmd=("${CODEX_BIN}" "exec")
  if [[ "${mode}" == "resume" ]]; then
    cmd+=("resume")
    if [[ -n "${cwd}" && -d "${cwd}" ]] && ! is_git_repo "${cwd}"; then
      cmd+=("--skip-git-repo-check")
    fi
  else
    cmd+=("-C" "${cwd}")
    if [[ "${mode}" == "plan" ]]; then
      sandbox="read-only"
      cmd+=("-s" "read-only")
      [[ "${keep_session}" != "true" ]] && cmd+=("--ephemeral")
    else
      sandbox="${sandbox:-workspace-write}"
      cmd+=("-s" "${sandbox}")
      [[ "${use_worktree}" == "true" ]] && cmd+=("--worktree")
    fi
    if ! is_git_repo "${cwd}"; then
      cmd+=("--skip-git-repo-check")
    fi
  fi

  [[ -n "${codex_model}" ]] && cmd+=("-m" "${codex_model}")
  [[ -n "${codex_effort}" ]] && cmd+=("-c" "model_reasoning_effort=\"${codex_effort}\"")

  if [[ ${#images[@]} -gt 0 ]]; then
    local img
    for img in "${images[@]}"; do
      cmd+=("-i" "${img}")
    done
  fi

  cmd+=("--json" "-o" "${out_file}")
  if [[ "${mode}" == "resume" ]]; then
    cmd+=("${session_id}" "-")
  else
    cmd+=("-")
  fi

  local exit_code=0
  set +e
  if [[ "${mode}" == "resume" && -n "${cwd}" && -d "${cwd}" ]]; then
    (cd "${cwd}" && "${cmd[@]}" < "${prompt_file}" > "${events_file}" 2> "${log_file}")
    exit_code=$?
  else
    "${cmd[@]}" < "${prompt_file}" > "${events_file}" 2> "${log_file}"
    exit_code=$?
  fi
  set -e

  # Codex 失败时，若为 auto 模式，检查是否命中降级条件并自动切 Claude Code
  if [[ "${exit_code}" -ne 0 && "${engine}" == "auto" ]]; then
    local combined_tmp
    combined_tmp="$(mktemp)"
    cat "${log_file}" "${events_file}" 2>/dev/null > "${combined_tmp}" || true
    local cls_json fb_cat
    cls_json="$(classify_failure_text "${combined_tmp}")"
    rm -f "${combined_tmp}" || true
    fb_cat="$(printf '%s' "${cls_json}" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("category","none"))')"
    local fb_reason="codex_exit_${exit_code}"
    if [[ "${fb_cat}" != "none" ]]; then
      fb_reason="codex_${fb_cat}"
    fi

    echo "WARN: Codex 执行失败（exit=${exit_code}, reason=${fb_reason}），自动降级至 Claude Code CLI（沿用默认模型配置）..." >&2
    # 备份 Codex 现场日志
    cp "${log_file}" "${log_file}.codex_failed" 2>/dev/null || true
    cp "${events_file}" "${events_file}.codex_failed" 2>/dev/null || true

    local fb_mode="${mode}"
    local need_handoff="true"
    if [[ "${fb_mode}" == "resume" ]]; then
      fb_mode="exec"
    elif [[ "${fb_mode}" == "plan" ]]; then
      need_handoff="false"
    fi

    # 降级至 Claude 时不传递原 Codex 的 model/effort，完整沿用 ~/.claude/settings.json
    run_claude_exec \
      "${fb_mode}" "${cwd}" "${prompt_file}" "${out_file}" \
      "${events_file}" "${log_file}" "${target_meta}" "" \
      "" "" "true" "${fb_reason}" "${need_handoff}"
    return $?
  fi

  write_codex_meta_and_summary "${mode}" "${cwd}" "${sandbox:-inherited}" "${exit_code}" "${events_file}" "${out_file}" "${log_file}" "${target_meta}" "${session_id}" "${codex_model}" "${codex_effort}"
  return "${exit_code}"
}

main() {
  if [[ $# -lt 1 ]]; then
    usage >&2
    exit 2
  fi

  local subcmd="$1"
  shift

  case "${subcmd}" in
    check) cmd_check "$@" ;;
    classify) cmd_classify "$@" ;;
    plan) cmd_run "plan" "$@" ;;
    exec) cmd_run "exec" "$@" ;;
    resume) cmd_run "resume" "$@" ;;
    -h|--help) usage ;;
    *) echo "ERROR: 未知子命令: ${subcmd}" >&2; usage >&2; exit 2 ;;
  esac
}

main "$@"
