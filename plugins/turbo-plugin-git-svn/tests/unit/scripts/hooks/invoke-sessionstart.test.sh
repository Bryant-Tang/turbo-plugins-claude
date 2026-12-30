#!/usr/bin/env bash
# invoke-sessionstart.test.sh (shUnit2) — bash sibling for invoke-sessionstart.sh (advisory hook)
#
# Behavior on Windows / Git Bash: delegate to .ps1 native impl。
# 在 Linux / macOS:跑 .sh native impl(marker-missing setup prompt)。
#
# Cases (bash entry smoke):
#   1. non-git cwd:     非 git repo → exit 0 + stdout = `{}`
#   2. 沒 marker(main worktree):git repo + 沒 .turbo-plugin/ → exit 0 + stdout 含 /tp-setup
#   3. Codex(PLUGIN_ROOT 有設、CLAUDECODE 沒設)+ non-git:additionalContext 帶出安裝路徑
#   4. Codex + 沒 marker:提示改成 $tp-setup,且同時帶 systemMessage 與 additionalContext
#   5. Claude Code(CLAUDECODE=1)即使 PLUGIN_ROOT 有值也維持原本輸出
#
# 每個 case 都明確設定這兩個變數:測試本身可能就跑在 Codex 或 Claude Code 裡,
# 繼承下來的值會讓 case 1 / 2 的預期失準。

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd -- "$SCRIPT_DIR/../../../.." && pwd)"
SCRIPT_UNDER_TEST="$PLUGIN_ROOT/scripts/hooks/invoke-sessionstart.sh"
SHUNIT2="$PLUGIN_ROOT/tests/lib/shunit2"

mk_sandbox() {
    local tag="$1" stamp
    stamp="$(date +%s%N 2>/dev/null || date +%s)"
    local dir="$PLUGIN_ROOT/tests/.sandbox/sandboxes/turbo-plugin-test-hook-${tag}-${stamp}"
    mkdir -p "$dir"
    echo "$dir"
}
rm_sandbox() {
    local dir="$1"
    [ -z "$dir" ] || [ ! -d "$dir" ] && return 0
    rm -rf "$dir" 2>/dev/null || true
}

# The non-git case MUST run from a dir OUTSIDE any git work tree. The repo-relative
# tests/.sandbox/ lives INSIDE this repo, so a sandbox there would inherit the outer repo and
# the hook would no longer see a non-git cwd. Use OS temp (outside the repo) for that case only.
mk_nongit_sandbox() {
    local tag="$1" stamp
    stamp="$(date +%s%N 2>/dev/null || date +%s)"
    local base="${TMPDIR:-/tmp}"
    [ -d "$base" ] || base="/tmp"
    local dir="$base/turbo-plugin-test-hook-${tag}-${stamp}"
    mkdir -p "$dir"
    echo "$dir"
}

# Case 1: non-git cwd
test_non_git_cwd() {
    local sb out e
    sb="$(mk_nongit_sandbox 'ss-nongit')"
    out="$(cd "$sb" && env -u PLUGIN_ROOT -u CLAUDECODE bash "$SCRIPT_UNDER_TEST" 2>/dev/null)"; e=$?
    assertEquals 'case1: non-git exit 0' 0 "$e"
    echo "$out" | grep -Eq '^\{[[:space:]]*\}[[:space:]]*$'; assertTrue 'case1: stdout empty JSON {}' $?
    rm_sandbox "$sb"
}

# Case 2: 沒 marker(main worktree)→ setup prompt
test_no_marker_setup_prompt() {
    local sb out e
    sb="$(mk_sandbox 'ss-nomarker')"
    (
        cd "$sb"
        git init -q -b main >/dev/null 2>&1
        git config user.email 'test@example.invalid' >/dev/null 2>&1
        git config user.name 'Test' >/dev/null 2>&1
        echo "init" > init.txt
        git add -A >/dev/null 2>&1
        git -c commit.gpgsign=false commit -q -m init >/dev/null 2>&1
    )
    out="$(cd "$sb" && env -u PLUGIN_ROOT -u CLAUDECODE bash "$SCRIPT_UNDER_TEST" 2>/dev/null)"; e=$?
    assertEquals 'case3: no-marker exit 0' 0 "$e"
    echo "$out" | grep -Eq 'systemMessage'; assertTrue 'case3: stdout 含 systemMessage' $?
    echo "$out" | grep -Eq '/tp-setup'; assertTrue 'case3: 訊息提到 /tp-setup' $?
    rm_sandbox "$sb"
}

mk_repo_sandbox() {
    local sb
    sb="$(mk_sandbox "$1")"
    (
        cd "$sb"
        git init -q -b main >/dev/null 2>&1
        git config user.email 'test@example.invalid' >/dev/null 2>&1
        git config user.name 'Test' >/dev/null 2>&1
        echo "init" > init.txt
        git add -A >/dev/null 2>&1
        git -c commit.gpgsign=false commit -q -m init >/dev/null 2>&1
    )
    echo "$sb"
}

# Case 3: Codex + non-git → only the plugin-root context, valid JSON
test_codex_non_git_reports_plugin_root() {
    local sb out e
    sb="$(mk_nongit_sandbox 'ss-codex-nongit')"
    out="$(cd "$sb" && env -u CLAUDECODE PLUGIN_ROOT='/opt/codex/plugins/x "q"' bash "$SCRIPT_UNDER_TEST" 2>/dev/null)"; e=$?
    assertEquals 'case3: exit 0' 0 "$e"
    echo "$out" | grep -q '"hookEventName":"SessionStart"'; assertTrue 'case3: hookEventName' $?
    echo "$out" | grep -qF '/opt/codex/plugins/x \"q\"'; assertTrue "case3: path escaped into context: $out" $?
    echo "$out" | grep -q 'systemMessage'; assertFalse 'case3: no systemMessage on silent path' $?
    if command -v python3 >/dev/null 2>&1; then
        printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)'; assertTrue "case3: valid JSON: $out" $?
    fi
    rm_sandbox "$sb"
}

# Case 4: Codex + no marker → $tp-setup prompt plus the context
test_codex_no_marker_uses_dollar_invocation() {
    local sb out e
    sb="$(mk_repo_sandbox 'ss-codex-nomarker')"
    out="$(cd "$sb" && env -u CLAUDECODE PLUGIN_ROOT=/opt/codex/plugins/git-svn bash "$SCRIPT_UNDER_TEST" 2>/dev/null)"; e=$?
    assertEquals 'case4: exit 0' 0 "$e"
    echo "$out" | grep -qF '$tp-setup'; assertTrue "case4: \$tp-setup: $out" $?
    echo "$out" | grep -qF '/tp-setup'; assertFalse 'case4: no /tp-setup on Codex' $?
    echo "$out" | grep -q '"systemMessage"'; assertTrue 'case4: systemMessage kept' $?
    echo "$out" | grep -q '"additionalContext"'; assertTrue 'case4: additionalContext added' $?
    if command -v python3 >/dev/null 2>&1; then
        printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)'; assertTrue "case4: valid JSON: $out" $?
    fi
    rm_sandbox "$sb"
}

# Case 5: Claude Code is unchanged even when PLUGIN_ROOT happens to be set
test_claude_code_ignores_plugin_root() {
    local sb out
    sb="$(mk_nongit_sandbox 'ss-claude-nongit')"
    out="$(cd "$sb" && CLAUDECODE=1 PLUGIN_ROOT=/somewhere bash "$SCRIPT_UNDER_TEST" 2>/dev/null)"
    echo "$out" | grep -Eq '^\{[[:space:]]*\}[[:space:]]*$'; assertTrue "case5: still {}: $out" $?
    rm_sandbox "$sb"
}

# shellcheck disable=SC1090
. "$SHUNIT2"
