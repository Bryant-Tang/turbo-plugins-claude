[CmdletBinding()]
param(
    [string]$Branch = '',
    # U9: the agent supplies ONLY the title. The body is read from the pin file written by
    # Build-SvnCommit (body-from-file) and combined here — the agent cannot pass a free message.
    [string]$Title = '',
    # Optional explicit repository root; omit to act on the current directory (see Resolve-GitRoot).
    [string]$RepoRoot = '',
    # Drop svn:mime-type from the files SVN decided were binary but git calls text. Off by default
    # and deliberately not inferable: it changes how SVN will treat those files from here on, so it
    # is the user's call. The SKILL shows the list at confirmation time and only passes this after
    # a yes.
    [switch]$ClearBinaryMime
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. ([System.IO.Path]::Combine($PSScriptRoot, 'lib', 'Common.ps1'))

# Pre-initialized so the finally restore is safe even if an early statement (e.g. Probe-GitVersion)
# throws before the OutputEncoding swap below — referencing an unset var under StrictMode would
# otherwise throw inside finally and mask the original error.
$tpPrevConsoleEnc = $null

try {
    Probe-GitVersion

    if ([string]::IsNullOrWhiteSpace($Branch)) { throw 'Missing required argument: -Branch <branch>' }
    if ([string]::IsNullOrWhiteSpace($Title)) { throw 'Missing required argument: -Title <title>' }

    # Encoding fix (zh-TW / non-ASCII filenames): plain `svn status` prints filenames in the
    # system ANSI codepage (CP_ACP, e.g. Big5), and — critically — PowerShell encodes native-
    # command ARGV using [Console]::OutputEncoding too. So we set OutputEncoding to the system
    # ANSI codepage for the whole svn-interacting region: `svn status` output decodes correctly
    # AND paths passed back to `svn add/delete/commit` are argv-encoded as ANSI, matching the
    # on-disk filenames. (NOTE: do NOT use `svn status --xml` here — its UTF-8 output would need
    # OutputEncoding=UTF8 to decode, which then mis-encodes the ANSI argv. Restored in finally.)
    # git DOES get read inside this region -- the svn:eol-style helpers list git's tracked paths --
    # and git prints UTF-8, not ANSI. That is safe only because Read-Git decodes git's stdout as
    # UTF-8 on its own; an inline `& git ... | Out-String` here would hand back mojibake for every
    # CJK path and silently match nothing (issue #213). Go through Read-Git.
    $tpPrevConsoleEnc = [Console]::OutputEncoding
    [Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage)

    $mainWorktree = Get-MainWorktree -RepoRoot $RepoRoot
    $worktreesDir = Get-WorktreesDir -MainWorktree $mainWorktree

    $remote = Resolve-RemoteWorktree -BranchName $Branch -WorktreesDir $worktreesDir
    if (-not (Test-Path -LiteralPath $remote.Path -PathType Container)) {
        throw "Remote worktree '$($remote.Name)' not found at: $($remote.Path)"
    }

    $ea = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    & git -C $remote.Path rev-parse --verify -q MERGE_HEAD 2>$null | Out-Null
    $hasMergeHead = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $ea
    if (-not $hasMergeHead) {
        throw "No pending merge in remote worktree '$($remote.Name)'. Run /tp-push-to-svn (which calls push-to-svn-prepare first) instead of invoking this script directly."
    }

    $svnUrl = (& svn info --show-item url $remote.Path | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { throw "Could not get SVN URL from '$($remote.Name)'." }
    # Staleness is measured against the last revision that touched THIS branch path, never against
    # the repository HEAD -- the same rule Build-SvnCommit states at length and follows. This end
    # had the older repository-HEAD version, so only half the fix was ever applied, and it showed:
    # in a repository holding several projects, `setup` commits under sibling paths bumped HEAD and
    # this guard refused the push with "SVN HEAD changed since prepare (local r85, head r87)" while
    # r86/r87 had not touched a single byte of ours. It then sent the user to /tp-pull-from-svn,
    # which correctly found nothing to replay for this path and answered "Already up to date at SVN
    # r85" -- the two commands contradicting each other with no way forward but a manual svn update.
    #
    # Cast to [int] and compare with `-lt`, not `-ne` on strings: the working copy legitimately sits
    # ABOVE the path's last-changed-revision (a sibling path moved HEAD on), and '9' sorts after
    # '10' as a string.
    $localRev = [int]((& svn info --show-item revision $remote.Path | Out-String).Trim())
    $pathRev = [int]((& svn info --show-item last-changed-revision $svnUrl | Out-String).Trim())
    if ($localRev -lt $pathRev) {
        throw "This SVN path changed since prepare (local r$localRev, this path last changed at r$pathRev). Abort the merge with 'git -C $($remote.Path) merge --abort', then run '/tp-pull-from-svn --branch $Branch'."
    }

    # Verify no new commits were added to the branch since prepare (SHA pinning check).
    # NOTE: in a linked worktree, .git is a pointer FILE; resolve via `git rev-parse --absolute-git-dir`.
    # Read-Git, not an inline capture: this is inside the ANSI region, and the answer is a PATH --
    # decoded as ANSI, any non-ASCII directory on the way to the bridge turns into mojibake, the pin
    # below is "missing", and the push can never go through (issue #216). The explicit throw keeps
    # the fail-loud behaviour the inline call had under EAP=Stop.
    $gitDirRes = Read-Git -Cwd $remote.Path -GitArgs @('rev-parse', '--absolute-git-dir')
    if ($gitDirRes.Code -ne 0 -or [string]::IsNullOrWhiteSpace($gitDirRes.Text)) {
        throw "Could not resolve the git directory of the bridge at: $($remote.Path)"
    }
    $shaGitDir = $gitDirRes.Text.Trim()
    $shaFile = Join-Path $shaGitDir 'MERGE_HEAD.tp_branch_sha'
    if (-not (Test-Path -LiteralPath $shaFile -PathType Leaf)) {
        # F-U(synth #18): fail-closed when MERGE_HEAD exists but the SHA pin file is missing.
        # That state means prepare didn't stage with current locking (older logic, manual MERGE_HEAD,
        # or hand-edit). Refuse to commit silently against the latest HEAD — require re-staging.
        throw "SHA pin file missing while merge state exists. Abort the merge with 'git -C $($remote.Path) merge --abort' and rerun /tp-push-to-svn to (re-)stage the merge with current locking."
    }
    $pinnedSha = (Get-Content -LiteralPath $shaFile -Raw).Trim()
    $currentSha = (& git -C $mainWorktree rev-parse $Branch | Out-String).Trim()
    if ($pinnedSha -ne $currentSha) {
        $pinShort = if ($pinnedSha.Length -ge 8) { $pinnedSha.Substring(0, 8) } else { $pinnedSha }
        $curShort = if ($currentSha.Length -ge 8) { $currentSha.Substring(0, 8) } else { $currentSha }
        throw "Branch '$Branch' has new commits since prepare (pinned: $pinShort, current: $curShort). Abort the merge with 'git -C $($remote.Path) merge --abort' and rerun /tp-push-to-svn to include new commits."
    }

    # F12: verify svn status drift — remote worktree must not have gained new files since prepare.
    $svnStatusFile = Join-Path $shaGitDir 'MERGE_HEAD.tp_svn_status'
    if (-not (Test-Path -LiteralPath $svnStatusFile -PathType Leaf)) {
        # Fail-closed: if the svn status pin is missing while MERGE_HEAD exists, the prepare
        # step was not run with drift detection (older logic). Require re-staging.
        throw "svn-status pin file missing while merge state exists. Abort the merge with 'git -C $($remote.Path) merge --abort' and rerun /tp-push-to-svn to (re-)stage."
    }
    $snapshotLines = @((Get-Content -LiteralPath $svnStatusFile -Encoding UTF8) | Where-Object { $_ -match '\S' })
    $currentSvnLines = @((& svn status $remote.Path) | Where-Object { $_ -match '\S' })
    $snapshotPaths = @{}
    # Directories the snapshot listed as unversioned ('?'), with '/' separators (issue #187). A path
    # inside one is not drift: svn status collapses a new directory to one line, so the snapshot
    # never names its files, but after a push attempt has run `svn add` they are listed one by one.
    # A retry after a failed push has to get past this check, and those are the prepared files. A
    # file appearing there after prepare was never visible to this check anyway. Same rule as
    # svn_status_drift_paths in common.sh.
    $snapshotUnversionedDirs = @{}
    foreach ($line in $snapshotLines) {
        if ($line -match '^(.)\s+(.+)$') {
            $snapPath = $Matches[2].Trim()
            $snapshotPaths[$snapPath] = $true
            if ($Matches[1] -eq '?') { $snapshotUnversionedDirs[($snapPath -replace '\\', '/')] = $true }
        }
    }
    $driftedFiles = @()
    foreach ($line in $currentSvnLines) {
        if ($line -match '^.\s+(.+)$') {
            $path = $Matches[1].Trim()
            if ($snapshotPaths.ContainsKey($path)) { continue }
            $inside = $false
            $parent = $path -replace '\\', '/'
            while ($parent.LastIndexOf('/') -gt 0) {
                $parent = $parent.Substring(0, $parent.LastIndexOf('/'))
                if ($snapshotUnversionedDirs.ContainsKey($parent)) { $inside = $true; break }
            }
            if (-not $inside) { $driftedFiles += $path }
        }
    }
    if ($driftedFiles.Count -gt 0) {
        $driftList = $driftedFiles -join ', '
        throw "Remote worktree changed since prepare — file(s) appeared: $driftList. Abort the merge with 'git -C $($remote.Path) merge --abort' and rerun /tp-push-to-svn to recompute."
    }

    # U9: assemble the final SVN message = agent title + LOCKED body-from-file. Read the body
    # pin (UTF-8, no BOM) written by Build-SvnCommit; fail closed if missing (same posture as the
    # SHA / svn-status pins — a missing body pin means prepare wasn't run with current locking).
    $bodyFile = Join-Path $shaGitDir 'MERGE_HEAD.tp_svn_body'
    if (-not (Test-Path -LiteralPath $bodyFile -PathType Leaf)) {
        throw "SVN body pin file missing while merge state exists. Abort the merge with 'git -C $($remote.Path) merge --abort' and rerun /tp-push-to-svn to (re-)stage."
    }
    # ReadAllText(UTF8) — Get-Content can mis-decode UTF-8 as Big5 on zh-TW (CLAUDE.md).
    $svnBody = [System.IO.File]::ReadAllText($bodyFile, [System.Text.Encoding]::UTF8)
    # Collapse the title to a single line so the agent cannot smuggle extra body content via
    # embedded newlines ('\n' would otherwise bypass the body lock).
    $titleLine = ($Title -replace '[\r\n]+', ' ').Trim()
    if ([string]::IsNullOrWhiteSpace($titleLine)) { throw 'Title is empty after removing line breaks.' }
    $fullMessage = "$titleLine`n$svnBody"

    # U4/KTD5: decide whether this push ADVANCES tp:last-aligned-rev (see submit-svn-commit.sh for
    # the full rationale). $tpNewAligned = the highest svn-revision trailer REACHABLE FROM THE BRANCH
    # (not main's tip, so a branch that merged an older main never over-advances). Advance only when
    # it exceeds a PRE-EXISTING stored alignment -- that excludes a main/trunk push (bridge has no tp
    # props) and any pre-U4 bridge. Folded into the content commit below; idempotent (no-op unchanged).
    # Trailer values are ASCII digits, so the ANSI OutputEncoding region does not affect the scan.
    $tpCurAligned = Get-TpBranchProp -Name 'last-aligned-rev' -Target $remote.Path
    # Greatest marked trunk revision reachable from the branch (refs/tp/svn/<N>). Because a `main`
    # push now marks the revision it created, a branch that merged main sees it here -- which the
    # trailer scan could not do (trailers existed only for PULLED revisions, so a repo that pushed
    # trunk itself never advanced its branches' alignment). 0 when the branch reaches no marker.
    $tpNewAligned = Get-SvnMaxRevReachable -RepoDir $mainWorktree -Ref $Branch
    $tpAdvance = $false
    if (-not [string]::IsNullOrWhiteSpace($tpCurAligned) -and $tpNewAligned -gt [int]$tpCurAligned) {
        $tpAdvance = $true
    }

    # The prepared merge is committed on the git side only AFTER svn has accepted the changeset
    # (issue #187; full rationale in submit-svn-commit.sh). Committing it first meant any svn step
    # failing afterwards left MERGE_HEAD gone and SVN unchanged, and a re-run answered "Nothing to
    # push". Committing last keeps MERGE_HEAD until SVN has the change, so a failure lands back on
    # PENDING_MERGE_DETECTED and a retry still reuses the merge.
    # $gitFinaliseFailed is set only when the git commit itself failed, after every svn step: that
    # state needs different guidance from the half-done one below.
    $gitFinaliseFailed = $false
    $svnCommitted = $false
    # issue #219 (full rationale in submit-svn-commit.sh): someone else committed to this SVN path
    # while the push ran. $pathChangedBeforeCommit = caught just before `svn commit`, nothing sent.
    # $foreignRevs = caught after it: revisions svn accepted alongside ours, missing from git.
    $pathChangedBeforeCommit = $false
    $foreignRevs = @()
    $foreignUnverified = $false
    $foreignReport = ''

    $newRev = '?'
    $noCommit = $false
    # UTF-8 (no BOM) message file: critical to keep Big5/CP_ACP from mangling non-ASCII.
    $msgFile = [System.IO.Path]::GetTempFileName()
    # Pre-created so the finally block can clean them up even if we throw before they are used
    # (StrictMode makes referencing an unset variable an error, not an empty string).
    $targetsAdd = [System.IO.Path]::GetTempFileName()
    $targetsDel = [System.IO.Path]::GetTempFileName()
    $targetsCommit = [System.IO.Path]::GetTempFileName()
    Push-Location $remote.Path
    try {
        Write-Utf8NoBom -Path $msgFile -Content $fullMessage

        $svnStatusLines = & svn status
        $toAdd = @()
        # The same '?' paths without the peg escape, for the binary prediction below (issue #186).
        $toAddRaw = @()
        $toDel = @()
        $modifiedToCommit = @()
        # issue #79: our own record of "what is being committed". Collected from the SAME status
        # passes that feed svn (already decoded to correct Unicode by the ANSI OutputEncoding scope
        # above), so it does not depend on how svn renders its own progress output. See the print
        # site after `svn commit`.
        $commitDisplay = @()

        $changed = New-Object System.Collections.Generic.List[object]
        foreach ($line in $svnStatusLines) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            if (-not ($line -match '^([?!M])\s+(.+)$')) { continue }
            $changed.Add([PSCustomObject]@{ Status = $Matches[1]; Path = $Matches[2].Trim() })
        }

        # Asked once for the whole list, not once per path (issue #228): a git process per file was
        # minutes of silence on a push of a few thousand files.
        Write-Output "Checking which of $($changed.Count) changed path(s) git ignores..."
        $ignoredSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        $changedPaths = @($changed | ForEach-Object { $_.Path })
        foreach ($ig in @(Get-GitIgnoredPath -RepoPath $remote.Path -Path $changedPaths)) { $null = $ignoredSet.Add($ig) }

        foreach ($ch in $changed) {
            $statusChar = $ch.Status
            $filePath   = $ch.Path

            if ($ignoredSet.Contains($filePath)) {
                Write-Output "Skipping git-ignored ($statusChar): $filePath"
                continue
            }

            # ConvertTo-SvnTarget: append the peg-revision escape. A filename containing '@' is legal
            # in SVN and checks out fine, but passing it as a TARGET makes svn read everything after
            # the last '@' as a revision (issue #34). Escaped here at collection time so every
            # downstream svn call gets it.
            switch ($statusChar) {
                '?' {
                    $toAdd += (ConvertTo-SvnTarget -Path $filePath)
                    $toAddRaw += $filePath
                }
                '!' { $toDel += (ConvertTo-SvnTarget -Path $filePath) }
                'M' {
                    $modifiedToCommit += (ConvertTo-SvnTarget -Path $filePath)
                    $commitDisplay += [pscustomobject]@{ Status = 'M'; Path = $filePath }
                }
            }
        }

        # `--` terminates option parsing so a filename beginning with '-' is never read as a flag.
        # It does NOT cover peg revisions -- that is what ConvertTo-SvnTarget above is for.
        # --targets, not argv: a push large enough (a first import of an existing project is
        # typically thousands of files) overflows the command-line length limit (issue #35). The
        # file carries the same escaped paths -- a targets file is peg-parsed line by line like argv.
        if ($toAdd.Count -gt 0) {
            Write-Output "SVN adding $($toAdd.Count) new file(s)..."
            # --quiet: svn echoes one "A <path>" line per file here, in the console codepage -- the
            # same mojibake as the commit listing (issue #79). The count is already announced above
            # and every path is listed after the commit, so this output is redundant as well as
            # unreadable. Errors still reach stderr.
            #
            # Files svn will stamp binary go in FIRST and without auto-props (issue #186): on a tree
            # whose svn:auto-props sets svn:eol-style for their extension, a plain add dies with
            # E200009 and never reaches the binary guard below. The main add then needs --force,
            # because --parents has already versioned any new directory those files live in; --force
            # makes it recurse into that directory and add the rest instead of refusing it as
            # already versioned. Only in that case -- an ordinary push runs the same add as before.
            # The same treatment covers a file git itself calls binary whose name an eol-style rule
            # matches (issue #212) -- see Get-SvnNewBinaryFile.
            $addForce = @()
            $noAutoProps = @(Get-SvnNewBinaryFile -Bridge $remote.Path -Path $toAddRaw |
                ForEach-Object { ConvertTo-SvnTarget -Path $_ })
            if ($noAutoProps.Count -gt 0) {
                Write-SvnTargetsFile -Path $targetsAdd -Targets $noAutoProps
                & svn add --quiet --parents --no-auto-props --targets $targetsAdd
                if ($LASTEXITCODE -ne 0) { throw 'svn add failed' }
                $addForce = @('--force')
            }
            Write-SvnTargetsFile -Path $targetsAdd -Targets $toAdd
            & svn add --quiet --parents @addForce --targets $targetsAdd
            if ($LASTEXITCODE -ne 0) { throw 'svn add failed' }
        }
        if ($toDel.Count -gt 0) {
            Write-Output "SVN deleting $($toDel.Count) removed file(s)..."
            Write-SvnTargetsFile -Path $targetsDel -Targets $toDel
            & svn delete --quiet --targets $targetsDel
            if ($LASTEXITCODE -ne 0) { throw 'svn delete failed' }
        }

        $commitTargets = @()
        foreach ($line in (& svn status)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            if ($line -match '^([AD])\s+(.+)$') {
                $scheduledPath = $Matches[2].Trim()
                $commitTargets += (ConvertTo-SvnTarget -Path $scheduledPath)
                $commitDisplay += [pscustomobject]@{ Status = $Matches[1]; Path = $scheduledPath }
            }
        }
        $commitTargets += $modifiedToCommit

        if ($commitTargets.Count -eq 0) {
            Write-Output "No changes to commit to SVN (all pending changes are git-ignored)"
            $noCommit = $true
        } else {
            # Every text file in this changeset must carry svn:eol-style before the commit, because
            # that property is the only reason SVN normalises line endings on the way in. Without it
            # svn stores the working copy's bytes verbatim -- and this bridge deliberately follows
            # the platform, so on Windows those bytes are CRLF. Setting it here is what lets the
            # bridge stop being pinned to LF while SVN still ends up holding LF, the same division
            # of labour git has with GitHub.
            #
            # SVN's own content heuristic can decide a plain-text file is binary -- it reads the
            # first 1024 bytes and counts every byte of UTF-8 CJK against the file, so prose with
            # few ASCII markers crosses the line -- and it stamps
            # svn:mime-type=application/octet-stream at `svn add` time. svn:eol-style CANNOT be set
            # on a file carrying a binary mime type, so those files stop the push one step below,
            # and until now they did it with no warning at any earlier point (issue #175).
            #
            # This asks svn what it actually stored rather than re-deriving it: by now the adds
            # have been scheduled, so the property is real and no longer a prediction. The
            # prediction belongs to Build-SvnCommit, which runs before anything is written and is
            # what the confirmation shows.
            $blockerEntries = @($commitDisplay | ForEach-Object { $_.Status + "`t" + $_.Path })
            $blockers = @(Get-SvnEolBlocker -Bridge $remote.Path -Entry $blockerEntries)
            if ($blockers.Count -gt 0) {
                $blockedPaths = @($blockers | ForEach-Object { $_.Path })
                if ($ClearBinaryMime) {
                    if (-not (Clear-SvnBinaryMime -Bridge $remote.Path -Path $blockedPaths)) {
                        throw 'Could not remove svn:mime-type from the files SVN marked binary; aborting (pins retained for retry).'
                    }
                    Write-Output "Removed svn:mime-type from $($blockedPaths.Count) file(s) SVN had marked binary."
                } else {
                    $listing = ($blockedPaths | ForEach-Object { "  $_" }) -join [Environment]::NewLine
                    throw @"
SVN treats these files as binary, so svn:eol-style cannot be set on them and this push
cannot go through (pins retained for retry):
$listing

git considers them text. SVN decides from the first 1024 bytes and counts every byte of
UTF-8 CJK against the file, so a prose document with few ASCII markers ends up on the
wrong side. Rerun with -ClearBinaryMime to drop svn:mime-type from them.
"@
                }
            }

            # Deletions are excluded: there is no working file left to translate.
            $eolScope = @($commitDisplay | Where-Object { $_.Status -ne 'D' } | ForEach-Object { $_.Path })
            if ($eolScope.Count -gt 0) {
                # Throws rather than committing anyway: pushing CRLF into a repository that stores
                # LF is precisely the silent corruption this mechanism exists to prevent, and it is
                # not visible afterwards in either tool.
                $eolMarked = Set-SvnEolStyle -Bridge $remote.Path -Path $eolScope
                if ($eolMarked -gt 0) {
                    Write-Output "Marked $eolMarked file(s) with svn:eol-style=native."
                }
            }

            # U4/KTD5: fold the tp:last-aligned-rev advance into THIS content commit. Set the property
            # on the branch root and add '.' as a --depth empty target so ONLY its property rides along
            # (no recursion, no separate property revision). Explicit file targets still commit under
            # --depth empty (proven by new-remote-bridge.sh's svn:ignore + '.git' commit). An ordinary
            # feature push ($tpAdvance = $false) leaves the commit byte-identical -- no '.', no --depth.
            $depthArgs = @()
            $dotTarget = @()
            if ($tpAdvance) {
                & svn propset tp:last-aligned-rev $tpNewAligned '.'
                if ($LASTEXITCODE -ne 0) { throw 'svn propset tp:last-aligned-rev failed' }
                # '.' stays on the COMMAND LINE rather than going into the targets file: it is svn's
                # "this directory" token, not a collected path, so it must not pick up the peg
                # escape every real path gets. Verified working alongside --targets + --depth empty.
                $dotTarget = @('.')
                $depthArgs = @('--depth', 'empty')
            }
            # issue #219, first half: the staleness check at the top runs once, and the steps
            # between it and the commit can take minutes on a large push. svn refuses a commit as
            # out-of-date only per file, so ask again as late as possible. This narrows the window;
            # the check after the commit is what closes the silent case.
            $pathRevNow = [int]((& svn info --show-item last-changed-revision $svnUrl | Out-String).Trim())
            if ($LASTEXITCODE -ne 0) { throw 'Could not read this SVN path''s last-changed revision before committing; aborting (pins retained for retry).' }
            if ($localRev -lt $pathRevNow) {
                $pathChangedBeforeCommit = $true
                throw "This SVN path changed while the push was being prepared (local r$localRev, this path last changed at r$pathRevNow). Nothing was sent to SVN."
            }

            Write-Output "Committing $(@($commitTargets).Count) item(s) to SVN..."
            Write-SvnTargetsFile -Path $targetsCommit -Targets $commitTargets
            $commitLines = & svn commit @depthArgs --file $msgFile --encoding UTF-8 --targets $targetsCommit @dotTarget
            if ($LASTEXITCODE -ne 0) { throw 'svn commit failed' }
            $svnCommitted = $true
            # issue #79: print OUR OWN path list rather than svn's. svn renders its per-path progress
            # lines in the console codepage, so a filename it cannot represent there arrives as '?'
            # -- and this listing is the one place the user sees WHAT was just written permanently,
            # at the moment it became permanent. The same paths are already in hand as correct
            # Unicode, so print those and drop svn's duplicates.
            #
            # ONLY the per-path action lines are dropped. Everything else svn says -- `Committed
            # revision`, warnings, anything a future svn version adds -- still passes through, so
            # this cannot silently swallow a message we did not anticipate. Worst case (a localised
            # svn whose verbs do not match) is that both listings show: redundant, not wrong.
            #
            # Status letters, not svn's verbs: `A` / `D` / `M` is the same vocabulary that
            # tp-svn-log --verbose already prints, and it keeps this output identical to the bash
            # twin's.
            # PRINTED AS UTF-8, not in the ANSI region this block sits inside. The region above
            # exists so svn's argv round-trips; it also governs how THIS process encodes its own
            # stdout, and every reader downstream (the agent harness, this plugin's tests) decodes
            # that stdout as UTF-8. Writing a Chinese path while ANSI is in force therefore sends
            # cp950 bytes to a UTF-8 reader -- mojibake, which is the very thing this change is
            # fixing. The paths are COLLECTED inside the region (that is where they decode
            # correctly) and only PRINTED outside it: the same two-region split Build-SvnCommit.ps1
            # uses to keep git's UTF-8 subjects out of its own ANSI scope.
            # [Console]::Out.WriteLine, NOT Write-Output, and the difference is load-bearing.
            # PowerShell's own output pipeline CACHES the writer it creates on first use together
            # with the encoding in force at that moment; assigning [Console]::OutputEncoding later
            # does not retroactively change it, so a Write-Output here would still leave as ANSI.
            # [Console]::Out is re-created by that assignment, so it honours the new encoding.
            # Measured on PS 5.1 (zh-TW, ACP 950) with the same string down both paths:
            #   Write-Output after the switch  -> a4 a4 a4 e5   (still cp950)
            #   [Console]::Out.WriteLine       -> e4 b8 ad e6 96 87 (UTF-8)
            # Ordering against the surrounding Write-Output lines is preserved (also measured).
            $tpEncForPaths = [Console]::OutputEncoding
            [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
            try {
                # ORDINAL sort, to match the bash twin's `LC_ALL=C sort` line for line.
                #
                # Sort-Object compares with the CURRENT CULTURE, so on a zh-TW host it orders by
                # language rules while the bash side orders by bytes. With one added and one
                # modified file nothing shows, which is exactly why it slipped through; with several
                # files, or names that differ only in case or in non-ASCII characters, the two
                # platforms print the same set in a different order -- and this listing is
                # documented as being identical on both.
                $displayLines = [string[]]@($commitDisplay | ForEach-Object { '{0}  {1}' -f $_.Status, $_.Path })
                [Array]::Sort($displayLines, [System.StringComparer]::Ordinal)
                foreach ($line in $displayLines) {
                    [Console]::Out.WriteLine($line)
                }
                [Console]::Out.Flush()
            } finally {
                [Console]::OutputEncoding = $tpEncForPaths
            }
            $commitLines |
                Where-Object { $_ -notmatch '^(Adding|Deleting|Sending|Replacing)( +\(bin\))?\s' } |
                ForEach-Object { Write-Output $_ }
            $newRevLine = $commitLines | Where-Object { $_ -match 'Committed revision (\d+)\.' } | Select-Object -Last 1
            if ($newRevLine -and $newRevLine -match 'Committed revision (\d+)\.') {
                $newRev = $Matches[1]
            }
            # issue #219, second half: did anyone else's revision land on this path between the
            # working copy's revision and ours? The staleness checks guarantee none of them was in
            # the working copy, so each one is someone else's -- and the revision we created holds
            # their changes too, which the closing `svn update` drops into the bridge as
            # uncommitted edits that /tp-pull-from-svn can never replay. Same as the bash twin.
            if ($newRev -match '^[0-9]+$' -and ([int]$newRev - 1) -gt $localRev) {
                $gapLo = $localRev + 1
                $gapHi = [int]$newRev - 1
                $gapEnc = [Console]::OutputEncoding
                $gapEAP = $ErrorActionPreference
                try {
                    # svn log --xml is UTF-8 whatever the codepage; decode it as such (authors and
                    # messages may be CJK). The URL argument is URI-encoded ASCII.
                    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
                    $ErrorActionPreference = 'Continue'
                    $gapXml = (& svn log --xml -r "${gapLo}:${gapHi}" "$svnUrl@$newRev" 2>$null | Out-String)
                    if ($LASTEXITCODE -ne 0) {
                        $foreignUnverified = $true
                    } else {
                        foreach ($fr in @(Get-SvnRevisions -LogXml $gapXml)) {
                            $frAuthor = if ([string]::IsNullOrEmpty($fr.Author)) { '(no author)' } else { $fr.Author }
                            $frSubject = ($fr.Message -split "`n")[0]
                            $foreignRevs += ('r{0} {1}: {2}' -f $fr.Rev, $frAuthor, $frSubject)
                        }
                    }
                } catch {
                    $foreignUnverified = $true
                } finally {
                    [Console]::OutputEncoding = $gapEnc
                    $ErrorActionPreference = $gapEAP
                }
            }
            if ($foreignRevs.Count -gt 0) {
                $nl = [Environment]::NewLine
                $repLines = @(
                    '',
                    'TP_TOKEN:SVN_REVISIONS_MISSING_IN_GIT',
                    "The push IS in SVN as r$newRev. But while it was being sent, other revision(s) were",
                    'committed to this same SVN path, and svn accepted ours anyway because no file overlapped:'
                )
                $repLines += @($foreignRevs | ForEach-Object { "  $_" })
                $repLines += @(
                    "So SVN r$newRev contains their changes too, and git does not: '$($remote.Branch)' and",
                    "'$Branch' are both missing them. The closing svn update has put those changes into the",
                    'bridge as uncommitted edits, and /tp-pull-from-svn cannot replay them (the bridge is past them).'
                )
                if ($Branch -eq 'main') { $repLines += "r$newRev was NOT recorded as matching '$Branch'." }
                $repLines += @(
                    '',
                    "To bring git back in line with SVN [check ``git -C `"$($remote.Path)`" status`` first: it should list",
                    'only the changes of the revision(s) above]:',
                    "  1. git -C `"$($remote.Path)`" add -A",
                    "  2. git -C `"$($remote.Path)`" commit -m `"<the message of the revision(s) above>`""
                )
                if ($Branch -eq 'main') {
                    $repLines += "  3. git -C `"$mainWorktree`" update-ref refs/tp/svn/$newRev `"`$(git -C `"$($remote.Path)`" rev-parse HEAD)`""
                    $repLines += "  4. with '$Branch' checked out in `"$mainWorktree`": git -C `"$mainWorktree`" merge --no-ff `"$($remote.Branch)`""
                } else {
                    $repLines += "  3. with '$Branch' checked out in `"$mainWorktree`": git -C `"$mainWorktree`" merge --no-ff `"$($remote.Branch)`""
                }
                $repLines += 'Anything built or tagged from this push before that is missing those revisions too.'
                $foreignReport = $repLines -join $nl
            }
            # R14 marker for a TRUNK push: this push CREATED revision $newRev, and the commit whose
            # tree is that revision is the branch tip just pushed. Recording it is what makes a
            # locally PUSHED revision resolvable -- pulls mark what they replay, pushes mark what
            # they create. Only the trunk branch is marked (refs/tp/svn/* maps TRUNK revisions; a
            # feature push creates a revision on the branch path, not on trunk).
            # Not when other revisions landed in between (issue #219): the branch tip then lacks
            # their changes, so it is NOT the tree of $newRev.
            if ($Branch -eq 'main' -and $newRev -match '^[0-9]+$' -and $foreignRevs.Count -eq 0) {
                # Read-Git (issue #128): this runs AFTER the SVN commit succeeded, so a throw here
                # would abort a push that already reached SVN, and an empty read would silently skip
                # the revision marker -- leaving a pushed revision that later pulls cannot resolve.
                $pushedSha = (Read-Git -Cwd $mainWorktree -GitArgs @('rev-parse', $Branch)).Text.Trim()
                if (-not [string]::IsNullOrWhiteSpace($pushedSha)) {
                    Set-SvnRevMark -RepoDir $mainWorktree -Rev ([int]$newRev) -Sha $pushedSha
                }
            }
        }
        # svn update is a post-commit resync; the SVN commit already succeeded above. Soften EAP so a
        # native-exe stderr write does NOT throw NativeCommandError under Set-StrictMode/EAP=Stop --
        # that throw would skip the pin cleanup below and falsely report the successful commit as
        # failed (exit 1), stranding the merge pins and wedging the next push on PENDING_MERGE.
        # Matches submit-svn-commit.sh, which runs `svn update` with `|| warn` outside `set -e`.
        $prevEAP = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        # issue #219: on the nothing-to-send path none of ours went in, so a revision someone else
        # committed to this path since the top check would arrive through this update as
        # uncommitted edits that /tp-pull-from-svn could never replay. Leave the working copy where
        # it is instead, so the pull still sees that revision as new.
        $skipUpdate = $false
        if ($noCommit) {
            try {
                $nowRev = [int]((& svn info --show-item last-changed-revision $svnUrl 2>$null | Out-String).Trim())
                if ($LASTEXITCODE -eq 0 -and $localRev -lt $nowRev) { $skipUpdate = $true }
            } catch { $skipUpdate = $false }
        }
        $svnUpdateExit = 0
        if ($skipUpdate) {
            [Console]::Error.WriteLine("Note: this SVN path changed to r$nowRev while the push was running; skipped the closing svn update. Run /tp-pull-from-svn --branch $Branch to bring that revision into git.")
        } else {
            & svn update 2>$null | Out-Null
            $svnUpdateExit = $LASTEXITCODE
        }
        $ErrorActionPreference = $prevEAP
        if ($svnUpdateExit -ne 0) {
            [Console]::Error.WriteLine('Warning: svn update after commit failed. Remote worktree may be stale; run /tp-pull-from-svn to resync.')
        }
        # Last, after SVN has the change and the working copy is resynced. A failure here is not the
        # half-done state -- nothing is left to send -- so it is flagged for the catch below, and
        # the revision is still reported, as it went through.
        Write-Output "Finalising merge commit..."
        & git -C $remote.Path commit --no-edit
        if ($LASTEXITCODE -ne 0) {
            $gitFinaliseFailed = $true
            if ($svnCommitted) { Write-Output "Pushed to SVN r$newRev" }
            if ($foreignReport) { [Console]::Error.WriteLine($foreignReport) }
            throw 'git commit failed when finalising the prepared merge.'
        }
    } catch {
        # Read-Git rather than an inline `2>$null` call (issue #128): under EAP=Stop a `2>`
        # redirection turns any stderr write into a throw, and this is the moment the user needs the
        # real pin directory to act on.
        $pinDir = (Read-Git -Cwd $remote.Path -GitArgs @('rev-parse', '--absolute-git-dir')).Text.Trim()
        if ($gitFinaliseFailed) {
            # Only the git commit of the prepared merge failed -- after SVN accepted the changeset,
            # or when every change was git-ignored and nothing needed sending. Nothing is left to
            # retry on the SVN side, so the pins go; the merge stays staged to be committed.
            foreach ($pin in @('MERGE_HEAD.tp_branch_sha', 'MERGE_HEAD.tp_svn_status', 'MERGE_HEAD.tp_svn_body')) {
                try { [System.IO.File]::Delete([System.IO.Path]::Combine($pinDir, $pin)) } catch { }
            }
            if ($svnCommitted) {
                $where = "The change IS in SVN (see the revision above). Only the local git commit of the prepared`nmerge failed, so the bridge still holds it staged."
            } else {
                $where = "Nothing needed sending to SVN (every change was git-ignored). Only the local git commit of`nthe prepared merge failed, so the bridge still holds it staged."
            }
            [Console]::Error.WriteLine(@"

TP_TOKEN:GIT_COMMIT_FAILED_AFTER_SVN
$where
Fix the git error above, then finish it with:
  git -C "$($remote.Path)" commit --no-edit
Do NOT re-run /tp-push-to-svn or abort the merge first.
"@)
        } elseif ($pathChangedBeforeCommit) {
            # Unlike the generic half-done state below, the cause is known and a retry cannot
            # succeed: the prepared merge is built on a stale base. Unwind, pull, push again.
            [Console]::Error.WriteLine(@"

TP_TOKEN:SVN_PATH_CHANGED_DURING_PUSH
Someone committed to this SVN path while the push was being prepared. Nothing reached SVN.
Retrying cannot work: the prepared merge is built on the old revision. To push again:
  1. svn revert -R "$($remote.Path)"
  2. git -C "$($remote.Path)" reset --hard HEAD
  3. remove the three MERGE_HEAD.tp_* files in "$pinDir"
  4. /tp-pull-from-svn --branch $Branch
  5. /tp-push-to-svn --branch $Branch
  ORDER MATTERS: revert BEFORE the reset (see the half-done guidance for why).
"@)
        } elseif (-not $svnCommitted) {
            # A failed svn step leaves the push half-way, and nothing else would report it (issue
            # #34). Since issue #187 the half is the git side staying UNcommitted: the merge is still
            # pending, svn may have adds/deletes/properties scheduled in the bridge working copy, and
            # the pins are kept -- so a re-run lands on PENDING_MERGE_DETECTED and "continue"
            # finishes the push without redoing the merge.
            #
            # No automatic rollback: whether to retry or unwind depends on WHY svn refused, and the
            # script cannot tell. A transient failure should be retried -- unwinding would throw away
            # a correct merge. A rejected commit needs unwinding -- retrying just fails again. So
            # state the position and give both exits. Same wording as submit-svn-commit.sh.
            [Console]::Error.WriteLine(@"

TP_TOKEN:SVN_COMMIT_FAILED_HALF_DONE
The push to SVN failed. Nothing reached SVN (an svn commit is atomic), and locally:
  - the merge is prepared on the bridge branch but NOT committed (it stays pending)
  - some add/delete/property changes may be scheduled in the bridge working copy
  - the prepare pins are kept, so a retry does not have to redo the merge

RETRY (the cause is fixed, or was transient -- network, lock, credentials): re-run
  /tp-push-to-svn; it reports the pending merge, and continuing finishes this push.
UNWIND (the commit was rejected and would be rejected again):
  1. svn revert -R "$($remote.Path)"
  2. git -C "$($remote.Path)" reset --hard HEAD
  3. remove the three MERGE_HEAD.tp_* files in "$pinDir"
  ORDER MATTERS: revert BEFORE the reset. The other way round deletes the files from disk
  while svn still has them scheduled, which is harder to clean up than this state.
  (reset, not ``git merge --abort``: after the revert the working files no longer match the
  staged merge, and merge --abort refuses to run over that.)
"@)
        }
        throw
    } finally {
        Pop-Location
        foreach ($tmp in @($msgFile, $targetsAdd, $targetsDel, $targetsCommit)) {
            if (-not [string]::IsNullOrWhiteSpace($tmp) -and (Test-Path -LiteralPath $tmp)) {
                # .NET, not Remove-Item. -LiteralPath still applies PowerShell's own path
                # resolution, and it answers "An object at the specified path C:\Users\XXXXXX~1 does
                # not exist" for a file that plainly exists whenever the USER-PROFILE segment is an
                # 8.3 short alias -- which is what GetTempPath() returns wherever TMP/TEMP hold the
                # short form. It is an argument-transformation error, so -ErrorAction cannot
                # suppress it: this line leaked every temp file it touched, silently.
                # (Measured: only the profile segment triggers it; an 8.3 alias elsewhere in the
                # path, or a plain `~` in a directory name, is fine.)
                try { [System.IO.File]::Delete($tmp) } catch { }
            }
        }
    }

    # SHA pin + svn-status pin cleanup runs on every success path (committed AND no-commit-needed).
    # Failure path skips this and retains the pins for retry (pins are checked at top).
    # NOTE: in a linked worktree, .git is a pointer FILE; resolve via `git rev-parse --absolute-git-dir`.
    try {
        # Read-Git for the same reason as at the top (issue #216): still inside the ANSI region.
        $shaGitDir = (Read-Git -Cwd $remote.Path -GitArgs @('rev-parse', '--absolute-git-dir')).Text.Trim()
        $shaFile = Join-Path $shaGitDir 'MERGE_HEAD.tp_branch_sha'
        if (Test-Path -LiteralPath $shaFile) {
            Remove-Item -LiteralPath $shaFile -Force -ErrorAction SilentlyContinue
        }
        $svnStatusFile = Join-Path $shaGitDir 'MERGE_HEAD.tp_svn_status'
        if (Test-Path -LiteralPath $svnStatusFile) {
            Remove-Item -LiteralPath $svnStatusFile -Force -ErrorAction SilentlyContinue
        }
        $bodyFile = Join-Path $shaGitDir 'MERGE_HEAD.tp_svn_body'
        if (Test-Path -LiteralPath $bodyFile) {
            Remove-Item -LiteralPath $bodyFile -Force -ErrorAction SilentlyContinue
        }
    } catch {
        # Best-effort cleanup; don't fail the script on cleanup error.
    }

    if ($noCommit) { exit 0 }
    Write-Output "Pushed to SVN r$newRev"
    if ($foreignUnverified) {
        [Console]::Error.WriteLine(@"
Warning: could not ask SVN whether anyone else committed to this path while the push ran.
  Check by hand: svn log -r $($localRev + 1):$newRev "$svnUrl"
  Any revision listed there other than r$newRev is missing from git.
"@)
    }
    # issue #219: SVN and the git merge are both done, so the pins went above as on success; what
    # is left is the repair this report describes, and the push must not read as plain success.
    if ($foreignReport) {
        [Console]::Error.WriteLine($foreignReport)
        exit 1
    }
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
finally {
    if ($null -ne $tpPrevConsoleEnc) { [Console]::OutputEncoding = $tpPrevConsoleEnc }
}
