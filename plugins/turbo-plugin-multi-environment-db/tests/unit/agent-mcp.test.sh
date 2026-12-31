#!/usr/bin/env bash
# agent-mcp.test.sh (shUnit2) — the tp-dbhub declarations for Codex and Grok Build.
#
# Codex expands no ${...} variable in a plugin's MCP declaration and tells the server nothing about
# the project; with no `cwd` it starts the server IN the project (Windows CLI and desktop app,
# measured 2026-12-30). So mcp/codex.json carries a tiny `node -e` bootstrap that finds this
# plugin's newest start-dbhub.js in Codex's plugin cache and hands it the working directory.
# These tests run that exact bootstrap string against a fake cache.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
SHUNIT2="$PLUGIN_ROOT/tests/lib/shunit2"
CODEX_MCP="$PLUGIN_ROOT/mcp/codex.json"
CURSOR_MCP="$PLUGIN_ROOT/mcp/cursor.json"
NAME='turbo-plugin-multi-environment-db'

setUp() {
    WS="$(mktemp -d -t turbo-agent-mcp-XXXXXX)"
    if ! command -v node >/dev/null 2>&1; then
        startSkipping
    fi
}

tearDown() {
    [ -n "${WS:-}" ] && rm -rf "$WS" 2>/dev/null || true
}

# Prints the bootstrap code from mcp/codex.json.
boot_code() {
    node -e 'const j=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));
             const s=j.mcpServers["tp-dbhub"]; if(s.cwd!==undefined) process.exit(3);
             if(s.command!=="node"||s.args[0]!=="-e") process.exit(4);
             process.stdout.write(s.args[1]);' "$CODEX_MCP"
}

fake_version() {   # $1 = marketplace dir, $2 = version
    local d="$WS/codex/plugins/cache/$1/$NAME/$2/scripts"
    mkdir -p "$d"
    printf 'process.stdout.write("ran %s root=" + process.argv[2] + " extra=" + process.argv.length);\n' "$2" > "$d/start-dbhub.js"
}

test_codex_declaration_has_no_cwd_and_uses_node_e() {
    boot_code >/dev/null
    assertEquals 'tp-dbhub: node -e and no cwd' 0 $?
}

test_codex_bootstrap_runs_newest_version_with_cwd_as_root() {
    fake_version turbo-plugins 0.9.1
    fake_version turbo-plugins 0.10.0
    fake_version old-name 0.7.4
    mkdir -p "$WS/project"
    local code out
    code="$(boot_code)"
    out="$(cd "$WS/project" && CODEX_HOME="$WS/codex" node -e "$code" 2>&1)"
    assertEquals "picks 0.10.0 over 0.9.1 [semver, not text] and passes the project" \
        "ran 0.10.0 root=$(cd "$WS/project" && node -p 'process.cwd()') extra=3" "$out"   # Windows form on Windows
}

test_codex_bootstrap_without_install_exits_0_and_says_so() {
    local code out rc
    code="$(boot_code)"
    out="$(cd "$WS" && CODEX_HOME="$WS/none" node -e "$code" 2>&1)"; rc=$?
    assertEquals 'exit 0 so it is not shown as a crashed server' 0 "$rc"
    echo "$out" | grep -q "cannot find $NAME"; assertTrue 'explains what is missing' $?
}

test_cursor_declaration_points_at_the_launcher() {
    node -e 'const j=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));
             const s=j.mcpServers["tp-dbhub"];
             process.exit(s.command==="node" && s.args.length===1 &&
                          s.args[0]==="${CLAUDE_PLUGIN_ROOT}/scripts/start-dbhub.js" ? 0 : 1);' "$CURSOR_MCP"
    assertTrue 'node ${CLAUDE_PLUGIN_ROOT}/scripts/start-dbhub.js, project = working directory' $?
}

# shellcheck disable=SC1090
. "$SHUNIT2"
