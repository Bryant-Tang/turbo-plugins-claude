[CmdletBinding()]
param(
    [string]$Branch = '',
    # Optional explicit repository root; omit to act on the current directory (see Resolve-GitRoot).
    [string]$RepoRoot = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. ([System.IO.Path]::Combine($PSScriptRoot, 'lib', 'Common.ps1'))

# System ANSI codepage (CP_ACP, e.g. 950/Big5 on zh-TW). `svn` reads/writes filenames in this
# codepage, and PowerShell encodes native-command ARGV using [Console]::OutputEncoding. We scope
# OutputEncoding=ANSI ONLY around `svn status` (so non-ASCII filenames decode + round-trip
# correctly), and keep `git log` OUTSIDE that scope (git emits UTF-8 commit subjects, which must
# NOT be decoded as Big5). Do NOT use `svn status --xml` here: its UTF-8 output would require
# OutputEncoding=UTF8, which then mis-encodes the ANSI argv on the commit side.
$tpAnsiEnc = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)

try {
    Probe-GitVersion

    if ([string]::IsNullOrWhiteSpace($Branch)) {
        throw 'Missing required argument: -Branch <branch>'
    }

    $mainWorktree = Get-MainWorktree -RepoRoot $RepoRoot
    $worktreesDir = Get-WorktreesDir -MainWorktree $mainWorktree

    $remote = Resolve-RemoteWorktree -BranchName $Branch -WorktreesDir $worktreesDir
    if (-not (Test-Path -LiteralPath $remote.Path -PathType Container)) {
        throw "Remote worktree '$($remote.Name)' not found at: $($remote.Path)"
    }

    # F23: detect --branch mismatch — emit a structured token when the requested branch differs
    # from the current HEAD so the SKILL can prompt for user confirmation before pushing.
    # prefix with TP_TOKEN: to match the pre-flight contract — the SKILL
    # only trusts TP_TOKEN:-prefixed lines, so the backstop must use the same prefix or the
    # warning is silently dropped on the normal push path.
    # Read-Git (issue #128): inline, a git that writes to stderr throws under EAP=Stop and kills the
    # push before this backstop can warn -- the one call whose whole job is to catch a wrong branch.
    #
    # The predicate is "checked out in NO worktree at all", not "the main worktree is on something
    # else" -- same change as the pre-flight gate, and it has to be the same or the two disagree on
    # the identical question (issue #161; the full reasoning lives in Get-PushPreflight.ps1). Under
    # a worktree workflow the old form fired on every push and named the wrong branch while doing it.
    $currentHeadBranch = (Read-Git -Cwd $mainWorktree -GitArgs @('rev-parse', '--abbrev-ref', 'HEAD')).Text.Trim()
    $wt = Read-Git -Cwd $mainWorktree -GitArgs @('worktree', 'list', '--porcelain')
    if ($wt.Code -ne 0) { throw "git worktree list failed (exit $($wt.Code)) in $mainWorktree" }
    $wtLines = @($wt.Text -split "`n" | ForEach-Object { $_.Trim() })
    if (-not [string]::IsNullOrWhiteSpace($currentHeadBranch) -and
        (Get-WorktreeForBranch -Want $Branch -WorktreeLines $wtLines) -eq '') {
        Write-Output "TP_TOKEN:BRANCH_MISMATCH_WARNING current=$currentHeadBranch requested=$Branch"
    }

    $ea = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    & git -C $remote.Path rev-parse --verify -q MERGE_HEAD 2>$null | Out-Null
    $hasMergeHead = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $ea
    if ($hasMergeHead) {
        # Emit a structured token so tp-push-to-svn SKILL can offer abort/continue/cancel options.
        Write-Output "PENDING_MERGE_DETECTED $($remote.Path)"
        exit 0
    }

    # Before asking whether the bridge is clean, make sure the answer means something: files svn
    # rewrote without changing their content read as modified until the index is refreshed.
    # Update-BridgeBeforeGuard explains; real changes are left alone and still stop this.
    Update-BridgeBeforeGuard -Bridge $remote.Path
    $remoteGitStatus = (& git -C $remote.Path status --porcelain | Out-String).Trim()
    if ($remoteGitStatus) {
        throw "Remote worktree '$($remote.Name)' has uncommitted git changes. Resolve before pushing."
    }

    $svnUrl = (& svn info --show-item url $remote.Path | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { throw "Could not get SVN URL from '$($remote.Name)'. Is it a valid SVN working copy?" }

    # Staleness is measured against the last revision that touched THIS branch path, never against
    # the repository HEAD. SVN revision numbers are repository-wide, so in a repository holding
    # several projects a colleague's commit to a SIBLING path bumps HEAD without changing anything
    # of ours. Comparing to HEAD made that look stale and refused the push -- while pull correctly
    # found nothing to replay for this path, reported "already up to date" and returned. Push said
    # "go pull", pull said "nothing to do": a deadlock only a manual `svn update` broke.
    #
    # This is safe because `svn commit` itself only rejects paths that are actually out of date: a
    # working copy below HEAD commits fine as long as nothing under our path changed (measured on
    # svn 1.14). And last-changed-revision bubbles up from files nested anywhere beneath the path,
    # so a real change deep inside the branch is still caught.
    $localRev = [int]((& svn info --show-item revision $remote.Path | Out-String).Trim())
    $pathRev = [int]((& svn info --show-item last-changed-revision $svnUrl | Out-String).Trim())
    if ($LASTEXITCODE -ne 0) { throw "Could not query the last changed SVN revision for: $svnUrl" }

    # Integer comparison, not string: '9' -lt '10' is FALSE when compared as text.
    if ($localRev -lt $pathRev) {
        throw "Remote SVN worktree is not up to date (local r$localRev, this path last changed at r$pathRev). Run '/tp-pull-from-svn --branch $Branch' first."
    }

    $range = "$($remote.Branch)..$Branch"

    # Empty range (no new commits at all, merges included) → nothing to push (existing short-circuit).
    $eaCount = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    $rangeCount = (& git -C $mainWorktree rev-list --count $range 2>$null | Out-String).Trim()
    $ErrorActionPreference = $eaCount
    if ([string]::IsNullOrWhiteSpace($rangeCount) -or $rangeCount -eq '0') {
        Write-Output 'Nothing to push'
        exit 0
    }

    # Locked SVN body = every NON-merge subject (no commit-type filtering; merges excluded by
    # parent count). git subjects are UTF-8, so this MUST run OUTSIDE the ANSI OutputEncoding scope
    # used for svn below (KTD6). The body is later persisted to a pin file so push-to-svn-commit
    # combines it with the agent-supplied title — the agent cannot alter the body.
    $svnBody = Get-SvnPushBody -RepoDir $mainWorktree -Range $range

    if ([string]::IsNullOrWhiteSpace($svnBody)) {
        # Range has commits, but ALL of them are merges → no code-level subjects for the body.
        # Hard-stop BEFORE staging a merge: this keeps the SVN body and the release-tag rule
        # consistent (a tag fires only when a real merge commit is produced — none is here).
        throw "Only merge commit(s) in range '$range': nothing to record in the SVN body. Add a non-merge commit (or rebase), then retry."
    }

    $mergeMsg = "Merge branch '$Branch' into $($remote.Branch)"
    # The EAP softening is DELIBERATE and must stay (issue #128 classed this as "do not convert"):
    # a conflicting merge is an EXPECTED outcome here, reported through $mergeExit and the throw
    # below. Under EAP=Stop the `2>` redirect would turn git's conflict notice into a terminating
    # NativeCommandError and the user would lose the conflicting-file list entirely.
    $ea3 = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    # Re-assert the bridge EOL mode: this is the step that materialises files into the bridge,
    # and the mode may have changed since the bridge was created -- /tp-init-svn-eol-style moves
    # a repository from "git pins LF" to "svn normalises, git follows". Idempotent either way.
    Set-BridgeEolMode -MainWorktree $mainWorktree -Bridge $remote.Path
    & git -C $remote.Path merge --no-ff --no-commit -m $mergeMsg $Branch 2>$null | Out-Null
    $mergeExit = $LASTEXITCODE
    $ErrorActionPreference = $ea3
    if ($mergeExit -ne 0) {
        $conflicts = (& git -C $remote.Path -c core.quotePath=false diff --name-only --diff-filter=U | Out-String).Trim()
        throw "Merge conflict in remote worktree. Resolve the following files in '$($remote.Name)', then re-run, or abort with 'git -C $($remote.Path) merge --abort':`n$conflicts"
    }

    # Pin the source branch HEAD SHA so push-to-svn-commit can detect new commits added after prepare.
    # NOTE: in a linked worktree, .git is a pointer FILE (not a directory). Use `git rev-parse --absolute-git-dir`
    # to resolve the pointer to the actual linked-worktree gitdir (which IS a directory).
    $branchHeadSha = (& git -C $mainWorktree rev-parse $Branch | Out-String).Trim()
    $shaGitDir = (& git -C $remote.Path rev-parse --absolute-git-dir | Out-String).Trim()
    $shaFile = Join-Path $shaGitDir 'MERGE_HEAD.tp_branch_sha'
    Write-Utf8NoBom -Path $shaFile -Content $branchHeadSha

    # F12: also snapshot svn status so push-to-svn-commit can detect files added/removed
    # in the remote worktree after prepare (drift guard in addition to SHA pin).
    # Capture before any svn-add/svn-delete — this is the starting state.
    # Capture under ANSI OutputEncoding so non-ASCII filenames decode to correct Unicode, then
    # persist as UTF-8 (matching how submit reads the snapshot back with -Encoding UTF8).
    $svnStatusFile = Join-Path $shaGitDir 'MERGE_HEAD.tp_svn_status'
    $prevEnc = [Console]::OutputEncoding
    [Console]::OutputEncoding = $tpAnsiEnc
    try {
        $svnStatusSnap = (& svn status $remote.Path | Out-String)
    } finally {
        [Console]::OutputEncoding = $prevEnc
    }
    # svn status prints nothing when the merge brought in nothing svn can see -- commits that
    # cancel out, or changes only to git-ignored files (issue #189). Write-Utf8NoBom's -Content is
    # Mandatory and PowerShell refuses to bind an empty string to it, so write the empty pin
    # directly; submit reads an empty snapshot as "no lines", same as the bash empty file.
    if ([string]::IsNullOrEmpty($svnStatusSnap)) {
        [System.IO.File]::WriteAllText($svnStatusFile, '', (New-Object System.Text.UTF8Encoding($false)))
    } else {
        Write-Utf8NoBom -Path $svnStatusFile -Content $svnStatusSnap
    }

    # Persist the LOCKED body alongside the other prepare-time pins. push-to-svn-commit reads this
    # back (body-from-file) and combines it with the agent's title; the agent never sees a free
    # --message, so the body cannot be tampered with after prepare. Cleaned up on commit success.
    $bodyFile = Join-Path $shaGitDir 'MERGE_HEAD.tp_svn_body'
    Write-Utf8NoBom -Path $bodyFile -Content $svnBody

    # Build the FILES section under ANSI OutputEncoding (correct Unicode paths), collect into a
    # list, then emit after restoring the encoding so all stdout is encoded consistently.
    $fileLines = @()
    $prevEnc = [Console]::OutputEncoding
    [Console]::OutputEncoding = $tpAnsiEnc
    try {
        Push-Location $remote.Path
        try {
            $statusLines = & svn status
            $changed = New-Object System.Collections.Generic.List[object]
            foreach ($line in $statusLines) {
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                if ($line.Length -lt 9) { continue }
                $statusChar = $line.Substring(0, 1)
                $filepath   = $line.Substring(8).Trim()
                if (-not $filepath) { continue }
                $diffStatus = switch ($statusChar) {
                    '?' { 'A' }
                    '!' { 'D' }
                    'M' { 'M' }
                    default { $null }
                }
                if (-not $diffStatus) { continue }
                $changed.Add([PSCustomObject]@{ Status = $diffStatus; Path = $filepath })
            }

            # Which of them git ignores, asked once for the whole list rather than once per path
            # (issue #228): a git process per file is minutes of silence on a push of a few thousand
            # files. Progress goes to stderr -- stdout is the report the SKILL parses.
            [Console]::Error.WriteLine("Checking which of $($changed.Count) changed path(s) git ignores...")
            $ignoredSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
            $changedPaths = @($changed | ForEach-Object { $_.Path })
            foreach ($ig in @(Get-GitIgnoredPath -RepoPath $remote.Path -Path $changedPaths)) { $null = $ignoredSet.Add($ig) }

            foreach ($ch in $changed) {
                $diffStatus = $ch.Status
                $filepath = $ch.Path
                $isIgnored = $ignoredSet.Contains($filepath)

                $kind = if ($isIgnored) { 'ignored' } else { 'tracked' }
                $fileLines += "$diffStatus|$kind|$filepath"

                # An unversioned DIRECTORY is one '?' line in svn status but many files on the way
                # to SVN -- expand it so the confirmation shows the real scope (issue #24; the
                # full rationale lives on Get-UnversionedDirectoryFiles in lib/Common.ps1).
                #
                # An ignored directory is NOT expanded: git-ignored trees (node_modules/, bin/) can
                # hold thousands of files, the folder line already says it is ignored, and listing
                # its contents would bury the entries that matter.
                if ($diffStatus -eq 'A' -and -not $isIgnored -and (Test-Path -LiteralPath $filepath -PathType Container)) {
                    $fileLines += Get-UnversionedDirectoryFiles -RemotePath $remote.Path -RelativeDir $filepath
                }
            }
        } finally {
            Pop-Location
        }
    } finally {
        [Console]::OutputEncoding = $prevEnc
    }

    [Console]::Error.WriteLine("Listed $(@($fileLines).Count) file(s) for this push.")

    # Emit the locked body (for the SKILL to display) + the file list. The body shown here is the
    # SAME string written to the pin file, so what the user confirms is what gets committed.
    Write-Output 'BODY'
    Write-Output $svnBody
    Write-Output ''
    Write-Output 'FILES'
    foreach ($fl in $fileLines) { Write-Output $fl }

    # Files SVN will call binary even though git calls them text. svn:eol-style cannot be set on
    # such a file, and the push path refuses to commit without it -- so without this section the
    # first anyone hears of it is an E200009 abort at the moment of writing to SVN, with nothing
    # beforehand hinting that this push was any different (issue #175).
    #
    # It belongs next to the ignore check for the same reason that one exists: SVN commits are
    # permanent, and this particular mistake is invisible in git AND in svn afterwards. Derived
    # from the printed lines rather than from `svn status` so it covers the files inside an
    # expanded unversioned directory too -- those are not in svn status at all.
    #
    # Empty when the tree has not been migrated to svn:eol-style yet: nothing sets the property
    # then, so nothing can be blocked by it.
    $blockerEntries = @()
    foreach ($fl in $fileLines) {
        $parts = $fl -split '\|', 3
        if ($parts.Count -lt 3) { continue }
        if ($parts[1] -ne 'tracked') { continue }
        $st = switch ($parts[0]) { 'A' { '?' } 'D' { '!' } default { $parts[0] } }
        $blockerEntries += ($st + "`t" + $parts[2])
    }
    Write-Output ''
    Write-Output 'BINARY'
    foreach ($b in @(Get-SvnEolBlocker -Bridge $remote.Path -Entry $blockerEntries)) {
        Write-Output ($b.Why + "`t" + $b.Path)
    }
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
