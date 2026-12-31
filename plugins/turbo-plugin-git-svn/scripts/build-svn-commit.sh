#!/usr/bin/env bash
# Usage: build-svn-commit.sh --branch <branch>
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib/common.sh"   # provides svn_status_xml (UTF-8/entity-safe svn status parser)

BRANCH=''
# Optional explicit repository root; omit to act on the current directory (see resolve_git_root).
REPO_ROOT=''

while [[ $# -gt 0 ]]; do
  case "$1" in
    --branch)    [[ $# -ge 2 ]] || { echo "Error: --branch requires a value" >&2; exit 1; }; BRANCH="$2"; shift 2 ;;
    --repo-root) [[ $# -ge 2 ]] || { echo "Error: --repo-root requires a value" >&2; exit 1; }; REPO_ROOT="$2"; shift 2 ;;
    *) echo "Unknown argument: '$1'" >&2; exit 1 ;;
  esac
done

probe_git_version

if [[ -z "$BRANCH" ]]; then
  echo "Error: --branch is required (e.g. main or feat/login)" >&2; exit 1
fi

MAIN_WORKTREE="$(get_main_worktree "$REPO_ROOT")"
WORKTREES_DIR="$(get_worktrees_dir "$MAIN_WORKTREE")"

REMOTE_SPEC="$(resolve_remote_worktree "$BRANCH" "$WORKTREES_DIR")"
REMOTE_NAME="${REMOTE_SPEC%%|*}"
REMOTE_BRANCH="$(printf '%s' "$REMOTE_SPEC" | cut -d'|' -f2)"
REMOTE_PATH="${REMOTE_SPEC##*|}"

if [[ ! -d "$REMOTE_PATH" ]]; then
  echo "Error: remote worktree '$REMOTE_NAME' not found at: $REMOTE_PATH" >&2; exit 1
fi

# F23: detect --branch mismatch — emit a structured token when the requested branch differs
# from the current HEAD so the SKILL can prompt for user confirmation before pushing.
# prefix with TP_TOKEN: to match the pre-flight contract — the SKILL only
# trusts TP_TOKEN:-prefixed lines, so the backstop must use the same prefix or the warning
# is silently dropped on the normal push path.
#
# The predicate is "checked out in NO worktree at all", not "the main worktree is on something
# else" -- same change as the pre-flight gate, and it has to be the same or the two disagree on
# the identical question (issue #161; the full reasoning lives in get-push-preflight.sh). Under a
# worktree workflow the old form fired on every push and named the wrong branch while doing it.
CURRENT_HEAD_BRANCH="$(git -C "$MAIN_WORKTREE" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
if ! WT_LIST="$(git -C "$MAIN_WORKTREE" worktree list --porcelain 2>/dev/null)"; then
  echo "Error: git worktree list failed in $MAIN_WORKTREE" >&2; exit 1
fi
if [[ -n "$CURRENT_HEAD_BRANCH" && -z "$(worktree_for_branch "$BRANCH" "$WT_LIST")" ]]; then
  echo "TP_TOKEN:BRANCH_MISMATCH_WARNING current=$CURRENT_HEAD_BRANCH requested=$BRANCH"
fi

if git -C "$REMOTE_PATH" rev-parse --verify -q MERGE_HEAD >/dev/null 2>&1; then
  # Emit a structured token so tp-push-to-svn SKILL can offer abort/continue/cancel options.
  echo "PENDING_MERGE_DETECTED $REMOTE_PATH"
  exit 0
fi

# Before asking whether the bridge is clean, make sure the answer means something: files svn
# rewrote without changing their content read as modified until the index is refreshed.
# settle_bridge_before_guard explains; real changes are left alone and still stop this.
settle_bridge_before_guard "$REMOTE_PATH"
REMOTE_GIT_STATUS="$(git -C "$REMOTE_PATH" status --porcelain)"
if [[ -n "$REMOTE_GIT_STATUS" ]]; then
  echo "Error: remote worktree '$REMOTE_NAME' has uncommitted git changes." >&2; exit 1
fi

SVN_URL="$(svn info --show-item url "$REMOTE_PATH")"

# Staleness is measured against the last revision that touched THIS branch path, never against the
# repository HEAD. SVN revision numbers are repository-wide, so in a repository holding several
# projects a colleague's commit to a SIBLING path bumps HEAD without changing anything of ours.
# Comparing to HEAD made that look stale and refused the push -- while pull correctly found nothing
# to replay for this path, reported "already up to date" and returned. Push said "go pull", pull
# said "nothing to do": a deadlock only a manual `svn update` broke.
#
# This is safe because `svn commit` itself only rejects paths that are actually out of date: a
# working copy below HEAD commits fine as long as nothing under our path changed (measured on svn
# 1.14). And last-changed-revision bubbles up from files nested anywhere beneath the path, so a real
# change deep inside the branch is still caught.
LOCAL_REV="$(svn info --show-item revision "$REMOTE_PATH" | tr -d '[:space:]')"
PATH_REV="$(svn info --show-item last-changed-revision "$SVN_URL" | tr -d '[:space:]')"

# Arithmetic comparison, not string: "9" sorts after "10" lexically.
if (( LOCAL_REV < PATH_REV )); then
  echo "Error: remote SVN worktree is not up to date (local r$LOCAL_REV, this path last changed at r$PATH_REV). Run '/tp-pull-from-svn --branch $BRANCH' first." >&2
  exit 1
fi

RANGE="$REMOTE_BRANCH..$BRANCH"

# Empty range (no new commits at all, merges included) → nothing to push (existing short-circuit).
RANGE_COUNT="$(git -C "$MAIN_WORKTREE" rev-list --count "$RANGE")"
if [[ -z "$RANGE_COUNT" || "$RANGE_COUNT" == "0" ]]; then
  echo 'Nothing to push'
  exit 0
fi

# Locked SVN body = every non-merge subject (no commit-type filtering; merges excluded by parent
# count). Persisted to a pin file below so submit-svn-commit.sh combines it with the agent-supplied
# title — the agent cannot alter the body.
SVN_BODY="$(get_svn_push_body "$MAIN_WORKTREE" "$RANGE")"
if [[ -z "$SVN_BODY" ]]; then
  # Range has commits, but ALL are merges → no code-level subjects. Hard-stop BEFORE staging a
  # merge, keeping the SVN body and release-tag rule consistent (no merge commit is produced here).
  echo "Error: only merge commit(s) in range '$RANGE': nothing to record in the SVN body. Add a non-merge commit (or rebase), then retry." >&2
  exit 1
fi

# Re-assert the bridge EOL mode: this is the step that materialises files into the bridge,
# and the mode may have changed since the bridge was created -- /tp-init-svn-eol-style moves
# a repository from "git pins LF" to "svn normalises, git follows". Idempotent either way.
ensure_bridge_eol_mode "$MAIN_WORKTREE" "$REMOTE_PATH"

if ! git -C "$REMOTE_PATH" merge --no-ff --no-commit -m "Merge branch '$BRANCH' into $REMOTE_BRANCH" "$BRANCH" >/dev/null 2>&1; then
  CONFLICTS="$(git -C "$REMOTE_PATH" -c core.quotePath=false diff --name-only --diff-filter=U)"
  echo "Error: merge conflict in remote worktree. Resolve the following files in '$REMOTE_NAME', then re-run, or abort with 'git -C $REMOTE_PATH merge --abort':" >&2
  echo "$CONFLICTS" >&2
  exit 1
fi

# Pin the source branch HEAD SHA so push-to-svn-commit can detect new commits added after prepare.
# NOTE: in a linked worktree, .git is a pointer FILE; resolve via `git rev-parse --absolute-git-dir`.
SHA_GITDIR="$(git -C "$REMOTE_PATH" rev-parse --absolute-git-dir)"
BRANCH_HEAD_SHA="$(git -C "$MAIN_WORKTREE" rev-parse "$BRANCH")"
printf '%s' "$BRANCH_HEAD_SHA" > "$SHA_GITDIR/MERGE_HEAD.tp_branch_sha"

# F12: also snapshot svn status so push-to-svn-commit can detect files added/removed
# in the remote worktree after prepare (drift guard in addition to SHA pin).
# Capture before any svn-add/svn-delete — this is the starting state.
# Use --xml-based capture (UTF-8 paths) so the snapshot is encoding-consistent.
svn_status_xml "$REMOTE_PATH" > "$SHA_GITDIR/MERGE_HEAD.tp_svn_status"

# Persist the LOCKED body alongside the other prepare-time pins (read back by submit-svn-commit.sh).
write_utf8_no_bom "$SHA_GITDIR/MERGE_HEAD.tp_svn_body" "$SVN_BODY"

# Emit the locked body (for the SKILL to display) + the file list. Same string as the pin file.
echo 'BODY'
printf '%s\n' "$SVN_BODY"
echo ''
echo 'FILES'
# Captured rather than streamed: the BINARY section below is derived from these same lines, and
# deriving it from the printed list is what makes it cover the files inside an expanded
# unversioned directory too -- those are not in `svn status` at all, only in the expansion.
FILES_OUT="$(mktemp)"
STATUS_OUT="$(mktemp)"
trap 'rm -f "$FILES_OUT" "$STATUS_OUT"' EXIT
svn_status_xml "$REMOTE_PATH" > "$STATUS_OUT"

# Which of them git ignores, asked once for the whole list rather than once per path (issue #228):
# a git process per file is minutes of silence on a push of a few thousand files. Progress lines go
# to stderr -- stdout is the BODY / FILES / BINARY report the SKILL parses.
STATUS_COUNT="$(grep -c . "$STATUS_OUT" || true)"
echo "Checking which of $STATUS_COUNT changed path(s) git ignores..." >&2
declare -A IGNORED=()
while IFS= read -r ignored_path; do
  [[ -n "$ignored_path" ]] && IGNORED["p:$ignored_path"]=1
done < <(cut -f2- "$STATUS_OUT" | list_git_ignored_paths "$REMOTE_PATH")

while IFS=$'\t' read -r status filepath; do
  [[ -z "$filepath" ]] && continue
  case "$status" in
    '?') diff_status='A' ;;
    '!') diff_status='D' ;;
    'M') diff_status='M' ;;
    *)   continue ;;
  esac
  if [[ -n "${IGNORED[p:$filepath]:-}" ]]; then
    kind='ignored'
  else
    kind='tracked'
  fi
  echo "$diff_status|$kind|$filepath"

  # An unversioned DIRECTORY is one '?' line in svn status but many files on the way to SVN --
  # expand it so the confirmation shows the real scope (issue #24; full rationale on
  # expand_unversioned_dir in lib/common.sh).
  #
  # An ignored directory is NOT expanded: git-ignored trees (node_modules/, bin/) can hold
  # thousands of files, the folder line already says it is ignored, and listing its contents
  # would bury the entries that matter.
  if [[ "$diff_status" == 'A' && "$kind" == 'tracked' && -d "$REMOTE_PATH/$filepath" ]]; then
    expand_unversioned_dir "$REMOTE_PATH" "$filepath"
  fi
done < "$STATUS_OUT" > "$FILES_OUT"
echo "Listed $(grep -c . "$FILES_OUT" || true) file(s) for this push." >&2
cat "$FILES_OUT"

# Files SVN will call binary even though git calls them text. svn:eol-style cannot be set on such a
# file, and the push path refuses to commit without it -- so without this section the first anyone
# hears of it is an E200009 abort at the moment of writing to SVN, with nothing beforehand hinting
# that this push was any different (issue #175).
#
# It belongs next to the ignore check for the same reason that one exists: SVN commits are
# permanent, and this particular mistake is invisible in git AND in svn afterwards. Predicting it
# costs one read of the first 1024 bytes per file and no svn calls.
#
# Empty when the tree has not been migrated to svn:eol-style yet -- nothing sets the property then,
# so nothing can be blocked by it.
echo ''
echo 'BINARY'
awk -F'|' '
  $2 == "tracked" {
    st = ($1 == "A") ? "?" : (($1 == "D") ? "!" : $1)
    sub(/^[^|]*\|[^|]*\|/, "")
    print st "\t" $0
  }' "$FILES_OUT" | list_svn_eol_blockers "$REMOTE_PATH"
