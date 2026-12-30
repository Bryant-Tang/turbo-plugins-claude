#!/usr/bin/env bash
# codex-manifest.test.sh (shUnit2) — what lets Codex and Cursor install this plugin must stay wired up.
#
# release-please bumps `.claude-plugin/plugin.json` and, through a second `extra-files` entry,
# `.codex-plugin/plugin.json`. If that second entry is ever dropped, Codex keeps reporting the old
# version and `codex plugin marketplace upgrade` never offers the new one -- silently. This test is
# what makes that drift red. It deliberately does NOT open either plugin.json: both are inert to
# tools/affected-plugins.sh (release-please output), and a test that reads an inert file fails
# test_no_test_reads_an_inert_file. The config entry is the cause; checking it is enough.
#
# Also checks that every SKILL.md points non-Claude agents at assets/agent-compat.md: a skill that
# lacks the pointer runs on Codex with `${CLAUDE_PLUGIN_ROOT}` expanded to an empty string.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
REPO_ROOT="$(cd -- "$PLUGIN_ROOT/../.." && pwd)"
SHUNIT2="$PLUGIN_ROOT/tests/lib/shunit2"

test_release_please_bumps_codex_manifest() {
    grep -q '"path": "[.]codex-plugin/plugin[.]json"' "$REPO_ROOT/release-please-config.json"
    assertTrue 'release-please-config.json has an extra-files entry for .codex-plugin/plugin.json' $?
}

test_release_please_bumps_cursor_manifest() {
    # Same reasoning as the Codex entry: a third `extra-files` entry keeps .cursor-plugin/plugin.json
    # on the released version. Without it a Cursor install reports a stale version forever.
    grep -q '"path": "[.]cursor-plugin/plugin[.]json"' "$REPO_ROOT/release-please-config.json"
    assertTrue 'release-please-config.json has an extra-files entry for .cursor-plugin/plugin.json' $?
}

test_cursor_hooks_file_is_cursor_format() {
    # .cursor-plugin/plugin.json points `hooks` here. Without that pointer Cursor would discover
    # hooks/hooks.json by default -- Claude Code's format, not Cursor's. This file must stay in
    # Cursor's shape (`"version": 1` + a `hooks` object). It is deliberately empty for now: Cursor
    # runs hook commands through PowerShell on Windows and through sh elsewhere, with no per-OS
    # override, and the plugin no longer depends on any hook to find its scripts.
    local f="$PLUGIN_ROOT/hooks/cursor-hooks.json"
    assertTrue 'hooks/cursor-hooks.json exists' "[ -f '$f' ]"
    grep -Eq '"version"[[:space:]]*:[[:space:]]*1' "$f"; assertTrue 'cursor-hooks.json declares version 1' $?
    # Cursor event keys are camelCase (sessionStart, preToolUse, ...); Claude Code's are PascalCase.
    # Any capitalised key means someone pasted the Claude Code shape in here.
    grep -Eq '"[A-Z][A-Za-z]*"[[:space:]]*:' "$f"; assertFalse 'no PascalCase (Claude Code) event keys in the Cursor file' $?
    # The manifest's pointer to this file is what keeps Cursor off hooks/hooks.json. It cannot be
    # asserted here: .cursor-plugin/plugin.json is inert (release-please output) and reading it
    # fails test_no_test_reads_an_inert_file. Same constraint as the Codex manifest above.
}

test_codex_marketplace_lists_plugin() {
    grep -q '"./plugins/turbo-plugin-git-svn"' "$REPO_ROOT/.agents/plugins/marketplace.json"
    assertTrue '.agents/plugins/marketplace.json lists this plugin' $?
}

test_cursor_marketplace_lists_plugin() {
    # Grok Build's "import GitHub repository" reads the DEFAULT branch only [a branch URL is ignored].
    # Without this file it falls back to .claude-plugin/marketplace.json and lists every plugin,
    # most of which do not work on Cursor; this file narrows the list to git-svn.
    grep -q '"./plugins/turbo-plugin-git-svn"' "$REPO_ROOT/.cursor-plugin/marketplace.json"
    assertTrue '.cursor-plugin/marketplace.json lists this plugin' $?
    # Grok Build also shows the Claude Code marketplace installed on the same machine; imports
    # under that same name never appeared as their own section. Keep the names apart.
    grep -q '"name": "turbo-plugins-claude"' "$REPO_ROOT/.cursor-plugin/marketplace.json"
    assertFalse '.cursor-plugin/marketplace.json does not reuse the Claude Code marketplace name' $?
}

test_every_skill_points_to_agent_compat() {
    local f missing=''
    for f in "$PLUGIN_ROOT"/skills/*/SKILL.md; do
        grep -q 'assets/agent-compat.md' "$f" || missing+=" ${f#"$PLUGIN_ROOT"/}"
    done
    assertEquals "SKILL.md without the agent-compat pointer:$missing" '' "$missing"
    assertTrue 'assets/agent-compat.md exists' "[ -f '$PLUGIN_ROOT/assets/agent-compat.md' ]"
}

# shellcheck disable=SC1090
. "$SHUNIT2"
