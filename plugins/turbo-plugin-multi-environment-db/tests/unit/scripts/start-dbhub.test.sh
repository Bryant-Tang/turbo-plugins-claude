#!/usr/bin/env bash
# start-dbhub.test.sh (shUnit2)
#
# Script under test: scripts/start-dbhub.js -- the launcher `.mcp.json` runs for the tp-dbhub
# server. Everything is asserted through --print-command, so dbhub is never actually started.
#
# There is ONE launcher (a .js) rather than the usual .ps1 + .sh pair, because a plugin's
# `.mcp.json` takes a literal command with no per-platform branch and Claude Code spawns it RAW
# against the OS PATH -- where, on Windows, `bash` is the WSL relay and `sh` does not exist.
# `node` is the only interpreter on PATH under the same name everywhere. This suite and its Pester
# twin drive that single launcher from both harnesses, so the pair rule's real goal -- the two
# platforms cannot drift -- is still enforced.
#
# The two defects this locks down (real machine, 2026-07-31):
#   #13 `docker run -v <missing path>` CREATES a directory, so every folder a session opened in
#       collected a stray `.turbo-plugin/dbhub.local.toml/` -- an empty DIRECTORY. It then blocked
#       its own fix (no file of that name can be created) and dbhub got a directory as its config.
#       Running the npm package takes no mount at all, so the whole class is now impossible; the
#       "creates nothing" assertions stay as the regression lock.
#   #14 `${CLAUDE_PROJECT_DIR}` is the session root, so in a multi-project workspace the config --
#       which lives inside a project -- was never found.
#
# Resolution order under test (D1): root config wins > exactly one project match > ambiguous stops
# > nothing found stops. Every stop must exit 0 (a non-zero exit shows up as a crashed MCP server)
# and must leave the filesystem untouched.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
SCRIPT_UNDER_TEST="$PLUGIN_ROOT/scripts/start-dbhub.js"
SHUNIT2="$PLUGIN_ROOT/tests/lib/shunit2"

CONFIG_REL='.turbo-plugin/dbhub.local.toml'
DBHUB_SPEC='@bytebase/dbhub@1.4.0'

setUp() {
    WS="$(mktemp -d -t turbo-dbhub-XXXXXX)"
    # Gate per-test rather than once: shUnit2 re-enables asserts between tests, so a one-time
    # startSkipping would not hold. Missing tooling SKIPs, it does not FAIL.
    if ! command -v node >/dev/null 2>&1; then
        startSkipping
    fi
}

tearDown() {
    [ -n "${WS:-}" ] && rm -rf "$WS" 2>/dev/null || true
}

add_config() {   # $1 = directory that should own a config
    mkdir -p "$1/.turbo-plugin"
    printf '[[sources]]\nid = "dev"\ndsn = "sqlserver://example"\n\n[[tools]]\nname = "execute_sql"\nsource = "dev"\nreadonly = true\n' > "$1/$CONFIG_REL"
}

run_it() { node "$SCRIPT_UNDER_TEST" "$@" --print-command 2>&1; }

test_script_exists() {
    [ -f "$SCRIPT_UNDER_TEST" ]
    assertTrue 'start-dbhub.js exists' $?
}

# Nothing configured: explain where it looked, exit 0, create nothing.
test_no_config_stops_cleanly() {
    local out rc
    out="$(run_it "$WS")"; rc=$?
    assertEquals 'exit 0 so the MCP server is not reported as crashed' 0 "$rc"
    echo "$out" | grep -q 'no database config found'; assertTrue 'says nothing was found' $?
    echo "$out" | grep -q 'npx'; assertFalse 'does not emit a run command' $?
    # Both template names, because this branch is reachable for projects on either one: the
    # template is present, only the filled-in config is missing. Naming just the current one sends
    # anyone set up before the rename looking for a file that is not in their directory.
    echo "$out" | grep -qF 'dbhub.example.toml'
    assertTrue 'names the current template' $?
    echo "$out" | grep -qF 'dbhub.example.local.toml'
    assertTrue 'also names the pre-rename template' $?
    [ -e "$WS/.turbo-plugin" ]; assertFalse 'created nothing (the #13 regression)' $?
}

# A config one level down is found -- this is the multi-project workspace case (#14).
test_single_project_config_is_found() {
    add_config "$WS/proj-1"
    local out
    out="$(run_it "$WS")"
    echo "$out" | grep -q "proj-1"; assertTrue 'resolved the project config' $?
    echo "$out" | grep -q -- '--config'; assertTrue 'passed it as --config' $?
    echo "$out" | grep -qF "$DBHUB_SPEC"; assertTrue 'runs the pinned dbhub package' $?
    echo "$out" | grep -qx -- '-v'; assertFalse 'no bind mount, so no path can be created for us' $?
}

# The pin is load-bearing: a floating spec trades "may go stale" for "may break with no diagnosis",
# and only the first of those can be covered by a reminder.
test_dbhub_version_is_pinned() {
    add_config "$WS"
    local out
    out="$(run_it "$WS")"
    echo "$out" | grep -qE '@bytebase/dbhub@[0-9]+\.[0-9]+\.[0-9]+$'; assertTrue 'exact version, not a range or latest' $?
}

# Ambiguity is not resolved by guessing: which database you connect to is not a recoverable slip.
test_multiple_project_configs_stop_and_list() {
    add_config "$WS/proj-1"
    add_config "$WS/proj-2"
    local out rc
    out="$(run_it "$WS")"; rc=$?
    assertEquals 'exit 0' 0 "$rc"
    echo "$out" | grep -q 'ambiguous'; assertTrue 'says it is ambiguous' $?
    echo "$out" | grep -q 'proj-1'; assertTrue 'lists the first candidate' $?
    echo "$out" | grep -q 'proj-2'; assertTrue 'lists the second candidate' $?
    echo "$out" | grep -q '^npx$'; assertFalse 'emits no run command' $?
}

# A workspace-root config is how the user settles that ambiguity, so it must win outright.
test_root_config_wins_over_projects() {
    add_config "$WS/proj-1"
    add_config "$WS/proj-2"
    add_config "$WS"
    local out
    out="$(run_it "$WS")"
    echo "$out" | grep -q 'ambiguous'; assertFalse 'no longer ambiguous' $?
    echo "$out" | grep -q 'proj-'; assertFalse 'did not pick a project config' $?
    echo "$out" | grep -q "dbhub.local.toml"; assertTrue 'used the root config' $?
}

# A DIRECTORY named like the config must not be treated as one -- that is exactly the state #13
# left behind, and handing it to dbhub would pass a directory as the config.
test_directory_named_like_config_is_not_used() {
    mkdir -p "$WS/.turbo-plugin/dbhub.local.toml"
    local out rc
    out="$(run_it "$WS")"; rc=$?
    assertEquals 'exit 0' 0 "$rc"
    echo "$out" | grep -q 'no database config found'; assertTrue 'treated the directory as "not a config"' $?
}

# Deeper nesting is deliberately NOT searched: which database you connect to must not depend on
# how far down someone buried a file.
test_does_not_search_deeper_than_one_level() {
    add_config "$WS/group/proj-1"
    local out
    out="$(run_it "$WS")"
    echo "$out" | grep -q 'no database config found'; assertTrue 'two levels down is not searched' $?
}

# Codex passes no project path at all and substitutes no variables, so the argument is either
# missing or still the literal ${CLAUDE_PROJECT_DIR}. Both mean "the directory we were started in",
# which in Codex (CLI and desktop app, measured 2026-12-30) is the project.
test_missing_or_literal_session_root_uses_cwd() {
    add_config "$WS"
    local out rc
    out="$(cd "$WS" && node "$SCRIPT_UNDER_TEST" --print-command 2>&1)"; rc=$?
    assertEquals 'exit 0 with no argument' 0 "$rc"
    # node's cwd is in Windows form under Git Bash, so look for the sandbox's own name, not $WS.
    local here; here="$(basename "$WS")"
    echo "$out" | grep -A1 -e '--config' | grep -qF "$here"; assertTrue 'no argument: found the config in cwd' $?
    echo "$out" | grep -q "current directory: .*$here"; assertTrue 'says which directory it used' $?

    # shellcheck disable=SC2016
    out="$(cd "$WS" && node "$SCRIPT_UNDER_TEST" '${CLAUDE_PROJECT_DIR}' --print-command 2>&1)"
    echo "$out" | grep -A1 -e '--config' | grep -qF "$here"; assertTrue 'literal variable: found the config in cwd' $?
}

test_missing_session_root_stops_cleanly() {
    local out rc
    out="$(run_it "$WS/does-not-exist")"; rc=$?
    assertEquals 'exit 0 for a non-directory root' 0 "$rc"
    echo "$out" | grep -q 'not a directory'; assertTrue 'explains the bad root' $?
}

# ---- who may write -------------------------------------------------------------------------

write_dbhub() {   # $1 = execute_sql readonly value for source Dev ("" = no execute_sql tool)
    mkdir -p "$WS/.turbo-plugin"
    {
        printf '[[sources]]\nid = "Dev"\ndsn = "sqlserver://u:p#1@h/db"  # comment\n\n'
        printf '[[sources]]\nid = "Main"\ndsn = "sqlserver://u:p@h2/db"\n\n'
        if [ -n "$1" ]; then
            printf '[[tools]]\nname = "execute_sql"\nsource = "Dev"\nreadonly = %s\n\n' "$1"
        fi
        printf '[[tools]]\nname = "execute_sql"\nsource = "Main"\nreadonly = true\n\n'
        printf '[[tools]]\nname = "search_objects"\nsource = "Main"\n'
    } > "$WS/$CONFIG_REL"
}

write_settings() {   # stdin = body of config.toml
    mkdir -p "$WS/.turbo-plugin"
    cat > "$WS/.turbo-plugin/config.toml"
}

assert_refused() {   # $1 = message, $2 = output, $3 = expected fragment
    echo "$2" | grep -q 'not starting'; assertTrue "$1: refused" $?
    echo "$2" | grep -qF -- "$3"; assertTrue "$1: says why ($3)" $?
    echo "$2" | grep -qF "$DBHUB_SPEC"; assertFalse "$1: emits no run command" $?
}

test_read_only_config_starts() {
    write_dbhub true
    local out rc
    out="$(run_it "$WS")"; rc=$?
    assertEquals 'exit 0' 0 "$rc"
    echo "$out" | grep -qF "$DBHUB_SPEC"; assertTrue 'starts dbhub' $?
}

test_writable_tool_without_write_environment_is_refused() {
    write_dbhub false
    local out rc
    out="$(run_it "$WS")"; rc=$?
    assertEquals 'exit 0 even when refusing' 0 "$rc"
    assert_refused 'no config.toml' "$out" 'tool "execute_sql" must have readonly = true'
}

# dbhub's own default for an execute_sql with no tool entry is WRITABLE.
test_missing_execute_sql_tool_is_refused() {
    write_dbhub ''
    local out
    out="$(run_it "$WS")"
    assert_refused 'no execute_sql entry' "$out" 'source "Dev": add [[tools]]'
}

test_old_string_list_grants_no_write() {
    write_dbhub false
    printf '[db]\nenvironments = [\n  "dev-db",\n  "main-db",\n]\n' | write_settings
    local out
    out="$(run_it "$WS")"
    assert_refused 'string list' "$out" 'must have readonly = true'
}

test_write_environment_allows_its_sources_only() {
    write_dbhub false
    write_settings <<'EOF'
# >>> turbo-plugin:db >>>
[db]
[[db.environments]]
name = "dev-db"
access = "write"
confirm = false
sources = ["Dev"]   # the shared dev database
[[db.environments]]
name = "main-db"
access = "read"
sources = ["Main"]
production = true
# <<< turbo-plugin:db <<<
EOF
    local out
    out="$(run_it "$WS")"
    echo "$out" | grep -qF "$DBHUB_SPEC"; assertTrue 'starts dbhub' $?
}

test_access_defaults_to_none_not_write() {
    write_dbhub false
    printf '[[db.environments]]\nname = "dev-db"\nsources = ["Dev"]\n' | write_settings
    local out
    out="$(run_it "$WS")"
    assert_refused 'no access line' "$out" 'must have readonly = true'
}

test_production_cannot_be_writable() {
    write_dbhub true
    printf '[[db.environments]]\nname = "main-db"\naccess = "write"\nproduction = true\nsources = ["Main"]\n' | write_settings
    local out
    out="$(run_it "$WS")"
    assert_refused 'production write' "$out" 'is production and cannot have access = "write"'
}

test_bad_values_are_refused() {
    write_dbhub true
    printf '[[db.environments]]\nname = "dev-db"\naccess = "rw"\n' | write_settings
    assert_refused 'bad access' "$(run_it "$WS")" 'use "none", "read" or "write"'
    printf '[[db.environments]]\nname = "dev-db"\nproduction = "yes"\n' | write_settings
    assert_refused 'bad production' "$(run_it "$WS")" 'production = "yes"'
    printf '[[db.environments]]\nname = "dev-db"\nconfirm = "no"\n' | write_settings
    assert_refused 'bad confirm' "$(run_it "$WS")" 'confirm = "no"'
}

# A source listed under a write environment AND a read-only one: the safe reading wins.
test_source_in_write_and_read_environment_is_refused() {
    write_dbhub false
    printf '[[db.environments]]\nname = "dev-db"\naccess = "write"\nsources = ["Dev"]\n[[db.environments]]\nname = "main-db"\naccess = "read"\nproduction = true\nsources = ["Dev", "Main"]\n' | write_settings
    assert_refused 'listed twice' "$(run_it "$WS")" 'source "Dev" is listed under an environment with access = "write" and also'
}

# A typo in a write environment's sources would otherwise make it silently write-less.
test_unknown_source_in_write_environment_is_reported() {
    write_dbhub true
    printf '[[db.environments]]\nname = "dev-db"\naccess = "write"\nsources = ["Dve"]\n' | write_settings
    assert_refused 'typo' "$(run_it "$WS")" 'has no source with that id'
}

# What the reader cannot follow must not be read as "nothing to check".
test_unreadable_dbhub_config_is_refused() {
    mkdir -p "$WS/.turbo-plugin"
    printf 'dsn = "sqlserver://example"\n' > "$WS/$CONFIG_REL"
    assert_refused 'no sources' "$(run_it "$WS")" 'no [[sources]] tables found'

    printf '[[sources]]\ndsn = "sqlserver://example"\n' > "$WS/$CONFIG_REL"
    assert_refused 'source without id' "$(run_it "$WS")" 'has no id'

    printf '[[sources]]\nid = "Dev"\ndsn = "x"\n[ "tools" ]\nreadonly = true\n' > "$WS/$CONFIG_REL"
    assert_refused 'odd header' "$(run_it "$WS")" 'cannot read the table header'

    printf '[[sources]]\nid = "Dev"\ndsn = """\nreadonly = true\n"""\n' > "$WS/$CONFIG_REL"
    assert_refused 'multi-line string' "$(run_it "$WS")" 'multi-line strings are not supported'

    printf '[[sources]]\nid = "Dev"\n"dsn" = "x"\n' > "$WS/$CONFIG_REL"
    assert_refused 'quoted key' "$(run_it "$WS")" 'with a bare key'
}

# shellcheck disable=SC1090
. "$SHUNIT2"
