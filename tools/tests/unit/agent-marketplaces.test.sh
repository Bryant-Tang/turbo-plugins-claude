#!/usr/bin/env bash
# agent-marketplaces.test.sh (shUnit2) — checks the REPOSITORY, not a script.
#
# Every plugin offered to Codex [.agents/plugins/marketplace.json] must stay wired up the same way
# turbo-plugin-git-svn is. Each piece fails silently when it goes missing:
#
#   * no `extra-files` entry in release-please-config.json for .codex-plugin / .cursor-plugin
#     -> that agent keeps reporting the old version and never offers the update.
#   * not in .cursor-plugin/marketplace.json -> Grok Build does not list it [that file narrows
#     Grok Build's list; without it, Grok Build falls back to the Claude Code one and lists all].
#   * a SKILL.md that uses `${CLAUDE_PLUGIN_ROOT}` or AskUserQuestion without pointing to
#     assets/agent-compat.md -> on Codex the variable expands to an empty string.
#
# The manifests themselves are NOT opened here: they are release-please output and inert to
# tools/affected-plugins.sh [see test_no_test_reads_an_inert_file]. Their existence is checked by
# tools/verify-core-identical.sh instead.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TOOLS_DIR="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
REPO_ROOT="$(cd -- "$TOOLS_DIR/.." && pwd)"
SHUNIT2="$TOOLS_DIR/tests/lib/shunit2"

CODEX_MP="$REPO_ROOT/.agents/plugins/marketplace.json"
CURSOR_MP="$REPO_ROOT/.cursor-plugin/marketplace.json"
RP_CONFIG="$REPO_ROOT/release-please-config.json"

# JSON is read with jq [present on ubuntu-latest, where tools-tests runs] rather than grep/awk:
# a text match is tied to the current indentation and key order, and when it drifts it does not go
# red -- it starts matching the wrong block and passes.

# Plugin directory names listed in the Codex marketplace.
codex_plugins() {
    jq -r '.plugins[].source.path' "$CODEX_MP" | sed -E 's#^\./plugins/##'
}

# The extra-files paths release-please bumps for one plugin.
rp_extra_paths() {
    jq -r --arg k "plugins/$1" '.packages[$k]["extra-files"][]?.path' "$RP_CONFIG"
}

test_jq_is_available() {
    # Without jq every helper above prints nothing, and the loops below would pass vacuously.
    command -v jq >/dev/null 2>&1
    assertTrue 'jq is on PATH' $?
}

test_codex_marketplace_is_not_empty() {
    # A check that iterates over nothing passes exactly like one that found no problem.
    local n
    n="$(codex_plugins | grep -c .)"
    assertTrue "Codex marketplace lists at least one plugin (got $n)" "[ '$n' -ge 1 ]"
}

test_release_please_bumps_every_agent_manifest() {
    local p block missing=''
    for p in $(codex_plugins); do
        block="$(rp_extra_paths "$p")"
        printf '%s\n' "$block" | grep -qx '[.]codex-plugin/plugin[.]json' || missing+=" $p(codex)"
        printf '%s\n' "$block" | grep -qx '[.]cursor-plugin/plugin[.]json' || missing+=" $p(cursor)"
    done
    assertEquals "release-please extra-files missing for:$missing" '' "$missing"
}

test_cursor_marketplace_lists_every_codex_plugin() {
    local p missing=''
    for p in $(codex_plugins); do
        jq -r '.plugins[].source' "$CURSOR_MP" | grep -qx "\./plugins/$p" || missing+=" $p"
    done
    assertEquals "not in .cursor-plugin/marketplace.json:$missing" '' "$missing"
}

test_every_skill_needing_it_points_to_agent_compat() {
    local p f missing='' noasset=''
    for p in $(codex_plugins); do
        for f in "$REPO_ROOT/plugins/$p"/skills/*/SKILL.md; do
            [ -f "$f" ] || continue
            grep -qE 'CLAUDE_PLUGIN_ROOT|AskUserQuestion' "$f" || continue
            if ! grep -q 'assets/agent-compat.md' "$f"; then
                missing+=" ${f#"$REPO_ROOT"/}"
                continue
            fi
            [ -f "$REPO_ROOT/plugins/$p/assets/agent-compat.md" ] || noasset+=" $p"
        done
    done
    assertEquals "SKILL.md without the agent-compat pointer:$missing" '' "$missing"
    assertEquals "pointer present but assets/agent-compat.md missing in:$noasset" '' "$noasset"
}

test_no_skill_uses_a_bare_assets_path() {
    # A bare `assets/x` in SKILL.md is relative to the skill's own folder on Claude Code, but on
    # Codex the agent resolves it against the install root [agent-compat.md tells it the root is two
    # levels up], finds nothing and stops. Seen on real Codex 2026-12-31 with the knowledge-placement
    # snippet. Write `${CLAUDE_PLUGIN_ROOT}/...` with the full path instead.
    # The pointer to assets/agent-compat.md itself is fine: that file does live at the root.
    local p f hits found=''
    for p in $(codex_plugins); do
        for f in "$REPO_ROOT/plugins/$p"/skills/*/SKILL.md; do
            [ -f "$f" ] || continue
            hits="$(grep -nE '`assets/' "$f" | grep -v '`assets/agent-compat[.]md`' | head -n 1)"
            [ -n "$hits" ] && found+=" ${f#"$REPO_ROOT"/}:${hits%%:*}"
        done
    done
    assertEquals "SKILL.md with a bare assets/ path:$found" '' "$found"
}

# shellcheck disable=SC1090
. "$SHUNIT2"
