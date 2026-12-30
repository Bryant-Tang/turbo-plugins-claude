#!/usr/bin/env bash
# turbo-plugin SessionStart hook.
# On Windows / Git Bash: delegate to the native PowerShell implementation.
# On other platforms: run a slim native bash version (marker-missing setup prompt).
set -uo pipefail

# SessionStart hooks must never block Claude Code. Any unexpected non-zero exit
# falls through to emit empty JSON with exit 0 so the session always starts cleanly.
trap 'printf "{}"; exit 0' ERR

uname_s="$(uname -s 2>/dev/null || echo unknown)"

# Codex runs this same hooks.json (it sets PLUGIN_ROOT, and CLAUDE_PLUGIN_ROOT for compatibility),
# but unlike Claude Code it does NOT substitute ${CLAUDE_PLUGIN_ROOT} inside SKILL.md text. The
# skills locate every script through that token, so on Codex this hook is the one place that knows
# the install path: it hands it to the agent as context. Claude Code sets CLAUDECODE=1 for the
# processes it spawns; it never needs this and gets exactly the output it always did.
is_codex() {
  [[ -n "${PLUGIN_ROOT:-}" && "${CLAUDECODE:-}" != "1" ]]
}

if [[ "$uname_s" =~ ^(MINGW|MSYS|CYGWIN) || "$uname_s" == "Windows_NT" ]]; then
  TP_ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)}"
  PS1_PATH="${TP_ROOT}/scripts/hooks/Invoke-SessionStart.ps1"
  if [[ "$PS1_PATH" =~ ^/([a-zA-Z])/(.*)$ ]]; then
    PS1_PATH="${BASH_REMATCH[1]^^}:/${BASH_REMATCH[2]}"
  fi
  # Wrap in if-test so the ERR trap doesn't fire on non-zero powershell exit
  # (commands in `if` conditions bypass ERR / set -e), letting the diagnostic
  # echo below run with the captured exit code.
  if powershell -NoProfile -ExecutionPolicy Bypass -File "$PS1_PATH"; then
    exit_code=0
  else
    exit_code=$?
  fi
  if [[ $exit_code -ne 0 ]]; then
    echo "turbo-plugin invoke-sessionstart: powershell exited $exit_code" >&2
  fi
  exit 0
fi

# Non-Windows native bash impl.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="$(cd -- "$SCRIPT_DIR/../lib" && pwd)"
# shellcheck disable=SC1091
source "$LIB_DIR/common.sh"

json_str() {
  local v="$1"
  v="${v//\\/\\\\}"
  v="${v//\"/\\\"}"
  printf '"%s"' "$v"
}

# Codex-only context: where the plugin is installed. Empty on Claude Code.
ROOT_CTX=''
if is_codex; then
  ROOT_CTX="turbo-plugin-git-svn 安裝在 ${PLUGIN_ROOT}。這個 plugin 的 SKILL.md 裡出現的 \${CLAUDE_PLUGIN_ROOT} 一律代表這個路徑:執行 SKILL 裡的指令前,先把它換成這個路徑再跑(這個環境不會自動替換)。"
fi

# $1: optional user-facing systemMessage.
emit_json() {
  local msg="${1:-}" body=''
  if [[ -n "$msg" ]]; then
    body="\"systemMessage\":$(json_str "$msg")"
  fi
  if [[ -n "$ROOT_CTX" ]]; then
    [[ -n "$body" ]] && body+=','
    body+="\"hookSpecificOutput\":{\"hookEventName\":\"SessionStart\",\"additionalContext\":$(json_str "$ROOT_CTX")}"
  fi
  printf '{%s}' "$body"
}

# pre-check (1)
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  emit_json
  exit 0
fi

# pre-check (2)
if test_is_submodule; then
  emit_json
  exit 0
fi

CWD="$(pwd)"
MARKER_DIR="${CWD}/.turbo-plugin"

if [[ -d "$MARKER_DIR" ]]; then
  # Marker present — bootstrap done. turbo-plugin-git-svn has no marker-present runtime
  # concern (dbhub / IIS applicationhost live in sibling plugins), so silent exit.
  emit_json
  exit 0
fi

# Marker missing
COMMON_DIR="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
TOP_LEVEL="$(git rev-parse --path-format=absolute --show-toplevel 2>/dev/null || true)"
if [[ -z "$COMMON_DIR" || -z "$TOP_LEVEL" ]]; then
  emit_json
  exit 0
fi
MAIN_PATH="$(get_normalized_absolute_path "$(dirname "$COMMON_DIR")")"
CUR_PATH="$(get_normalized_absolute_path "$TOP_LEVEL")"

# How the user invokes a skill differs: `/tp-setup` in Claude Code, `$tp-setup` in Codex.
SETUP='/tp-setup'
AGENT='Claude'
if is_codex; then
  SETUP='$tp-setup'
  AGENT='Codex'
fi
if [[ "$MAIN_PATH" == "$CUR_PATH" ]]; then
  MSG="turbo-plugin: 偵測到本 worktree 尚未 bootstrap。請執行 ${SETUP} 完成設定。"
else
  MSG="turbo-plugin: 偵測到本 worktree 尚未 bootstrap,且這裡是 peer worktree。請到主 worktree (${MAIN_PATH}) 啟動 ${AGENT} 並執行 ${SETUP},完成 bootstrap 後再回此 worktree 工作。"
fi
emit_json "$MSG"
exit 0
