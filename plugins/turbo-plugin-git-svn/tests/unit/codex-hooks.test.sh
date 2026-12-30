#!/usr/bin/env bash
# codex-hooks.test.sh (shUnit2) — the Codex hook file and install paths that contain a space.
#
# Codex reads hooks/codex-hooks.json (named in .codex-plugin/plugin.json); Claude Code reads
# hooks/hooks.json. The two must run the same scripts. The Codex file only adds `commandWindows`,
# because Codex runs hook commands through cmd.exe on Windows, where the `bash` on PATH is usually
# missing or WSL's System32\bash.exe. If someone edits one file and not the other, the two agents
# silently drift apart -- the first three tests make that red.
#
# The last three copy the scripts under a directory whose name contains a space and run them from
# there. Codex installs plugins under the user's home (C:/Users/<name>/.codex/plugins/...), and a
# Windows user name with a space is ordinary. An unquoted path breaks only on those machines, and
# nothing else in the suite would notice. On the Windows runner the .sh entry points delegate to
# the .ps1 implementations, so the same tests cover `powershell -File "<path with space>"` too.
#
# Deliberately does NOT open .codex-plugin/plugin.json: it is inert to tools/affected-plugins.sh
# (release-please output) and test_no_test_reads_an_inert_file would fail.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
SHUNIT2="$PLUGIN_ROOT/tests/lib/shunit2"
CLAUDE_HOOKS="$PLUGIN_ROOT/hooks/hooks.json"
CODEX_HOOKS="$PLUGIN_ROOT/hooks/codex-hooks.json"

# `"command": "..."` lines only (not commandWindows), normalised to the value.
commands_of() {
    grep -E '^[[:space:]]*"command":' "$1" | sed -E 's/^[[:space:]]*"command":[[:space:]]*//; s/,[[:space:]]*$//'
}

test_codex_hooks_run_the_same_commands_as_claude_hooks() {
    assertTrue 'hooks/codex-hooks.json exists' "[ -f '$CODEX_HOOKS' ]"
    assertEquals 'codex-hooks.json "command" entries match hooks.json' \
        "$(commands_of "$CLAUDE_HOOKS")" "$(commands_of "$CODEX_HOOKS")"
}

test_every_codex_hook_has_a_windows_command() {
    local n_cmd n_win
    n_cmd="$(grep -cE '^[[:space:]]*"command":' "$CODEX_HOOKS")"
    n_win="$(grep -cE '^[[:space:]]*"commandWindows":' "$CODEX_HOOKS")"
    assertEquals 'one commandWindows per command' "$n_cmd" "$n_win"
    grep -E '"commandWindows":' "$CODEX_HOOKS" | grep -Eq '(^|[^\\])bash "'
    assertFalse 'no commandWindows relies on a bare `bash` from PATH' $?
}

test_every_hook_command_quotes_the_plugin_root() {
    local f bad=''
    for f in "$CLAUDE_HOOKS" "$CODEX_HOOKS"; do
        while IFS= read -r line; do
            printf '%s' "$line" | grep -qF '\"${CLAUDE_PLUGIN_ROOT}' || bad+=$'\n'"${f##*/}: $line"
        done < <(grep -F '${CLAUDE_PLUGIN_ROOT}' "$f" | grep -E '"command(Windows)?":')
    done
    assertEquals "hook command with an unquoted plugin root:$bad" '' "$bad"
}

# ── running from a path with a space ─────────────────────────────────────────

SPACED_BASE=''
SPACED_ROOT=''

oneTimeSetUp() {
    local stamp
    stamp="$(date +%s%N 2>/dev/null || date +%s)"
    SPACED_BASE="$PLUGIN_ROOT/tests/.sandbox/sandboxes/turbo-plugin-test-spaced-$stamp"
    SPACED_ROOT="$SPACED_BASE/user name/plugin"
    mkdir -p "$SPACED_ROOT"
    cp -R "$PLUGIN_ROOT/scripts" "$SPACED_ROOT/"
}

oneTimeTearDown() {
    [ -n "$SPACED_BASE" ] && rm -rf "$SPACED_BASE" 2>/dev/null
    return 0
}

test_sessionstart_hook_runs_from_spaced_root() {
    local nongit out e
    nongit="$(mktemp -d "${TMPDIR:-/tmp}/turbo-plugin-test-spaced-nongit-XXXXXX")"
    out="$(cd "$nongit" && env -u CLAUDECODE PLUGIN_ROOT="$SPACED_ROOT" CLAUDE_PLUGIN_ROOT="$SPACED_ROOT" \
        bash "$SPACED_ROOT/scripts/hooks/invoke-sessionstart.sh" 2>/dev/null)"; e=$?
    rm -rf "$nongit"
    assertEquals 'exit 0' 0 "$e"
    echo "$out" | grep -q '"hookEventName":"SessionStart"'; assertTrue "hookEventName: $out" $?
    echo "$out" | grep -qF 'user name'; assertTrue "context keeps the spaced path whole: $out" $?
}

test_commit_reminder_runs_from_spaced_root() {
    local out
    out="$(printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git commit -m x"}}' \
        | bash "$SPACED_ROOT/scripts/hooks/remind-commit-msg.sh" 2>/dev/null)"
    echo "$out" | grep -q '"additionalContext"'; assertTrue "reminder emitted: $out" $?
}

test_skill_script_runs_from_spaced_root() {
    local repo out
    repo="$SPACED_BASE/repo"
    mkdir -p "$repo"
    (
        cd "$repo" || exit 1
        git init -q -b main >/dev/null 2>&1
        git config user.email 'test@example.invalid'
        git config user.name 'Test'
        echo init > init.txt
        git add -A >/dev/null 2>&1
        git -c commit.gpgsign=false commit -q -m init >/dev/null 2>&1
    )
    out="$(cd "$repo" && bash "$SPACED_ROOT/scripts/get-push-preflight.sh" --branch main 2>&1)"
    echo "$out" | grep -q 'TP_TOKEN:BRIDGE_ABSENT'; assertTrue "preflight ran from the spaced root: $out" $?
}

# shellcheck disable=SC1090
. "$SHUNIT2"
