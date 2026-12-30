#!/usr/bin/env bash
# codex-manifest.test.sh (shUnit2) — what lets Codex install this plugin must stay wired up.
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

test_codex_marketplace_lists_plugin() {
    grep -q '"./plugins/turbo-plugin-git-svn"' "$REPO_ROOT/.agents/plugins/marketplace.json"
    assertTrue '.agents/plugins/marketplace.json lists this plugin' $?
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
