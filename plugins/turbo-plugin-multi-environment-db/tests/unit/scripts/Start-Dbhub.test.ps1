# Start-Dbhub.test.ps1 (Pester 5)
#
# Script under test: scripts/start-dbhub.js -- the launcher `.mcp.json` runs for the tp-dbhub
# server. Everything is asserted through --print-command, so dbhub is never actually started.
#
# There is ONE launcher (a .js) rather than the usual .ps1 + .sh pair, because a plugin's
# `.mcp.json` takes a literal command with no per-platform branch and Claude Code spawns it RAW
# against the OS PATH -- where, on Windows, `bash` is the WSL relay and `sh` does not exist.
# `node` is the only interpreter on PATH under the same name everywhere. This suite and its
# shUnit2 twin drive that single launcher from both harnesses, so the pair rule's real goal -- the
# two platforms cannot drift -- is still enforced.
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

# Computed HERE, at DISCOVERY time, not in BeforeAll. Pester 5 evaluates `-Skip:` while it is
# discovering tests, which happens before any BeforeAll body runs -- a flag set in BeforeAll reads
# back as $null there, `-not $null` is $true, and every case silently SKIPs on a machine that can
# run them perfectly well. (Observed once: 7/7 skipped on Windows, reported as "0 failed".)
$script:HasNode = $null -ne (Get-Command node -ErrorAction SilentlyContinue)

BeforeAll {
    $pluginRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, '..', '..', '..'))
    $script:ScriptUnderTest = [System.IO.Path]::Combine($pluginRoot, 'scripts', 'start-dbhub.js')
    $script:DbhubSpec = '@bytebase/dbhub@2.9.0'

    function New-Workspace {
        # GetTempPath(), not $env:TEMP: TEMP is unset under pwsh on Linux, which would make the
        # path relative and drop the sandbox inside the repo.
        $dir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "turbo-dbhub-$([Guid]::NewGuid().ToString('N').Substring(0,12))")
        $null = New-Item -ItemType Directory -Path $dir -Force
        return $dir
    }

    function Remove-Workspace {
        param([string]$Dir)
        if ([string]::IsNullOrWhiteSpace($Dir)) { return }
        try { if ([System.IO.Directory]::Exists($Dir)) { [System.IO.Directory]::Delete($Dir, $true) } } catch { }
    }

    function Add-DbConfig {
        param([string]$Owner)
        $tp = [System.IO.Path]::Combine($Owner, '.turbo-plugin')
        $null = New-Item -ItemType Directory -Path $tp -Force
        [System.IO.File]::WriteAllText([System.IO.Path]::Combine($tp, 'dbhub.local.toml'), "[[sources]]`nid = `"dev`"`ndsn = `"sqlserver://example`"`n`n[[tools]]`nname = `"execute_sql`"`nsource = `"dev`"`nreadonly = true`n")
    }

    function Invoke-Launcher {
        param([string[]]$ScriptArgs, [string]$WorkingDirectory = '')
        $outFile = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "tp-dbh-out-$([Guid]::NewGuid().ToString('N')).txt")
        $errFile = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "tp-dbh-err-$([Guid]::NewGuid().ToString('N')).txt")
        try {
            $argList = @(('"' + $script:ScriptUnderTest + '"')) +
                       @($ScriptArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } })
            $startArgs = @{
                FilePath = 'node'; ArgumentList = $argList
                RedirectStandardOutput = $outFile; RedirectStandardError = $errFile
                NoNewWindow = $true; PassThru = $true; Wait = $true
            }
            if ($WorkingDirectory) { $startArgs['WorkingDirectory'] = $WorkingDirectory }
            $proc = Start-Process @startArgs
            $out = if (Test-Path -LiteralPath $outFile -PathType Leaf) { [System.IO.File]::ReadAllText($outFile) } else { '' }
            $err = if (Test-Path -LiteralPath $errFile -PathType Leaf) { [System.IO.File]::ReadAllText($errFile) } else { '' }
            return @{ Stdout = $out; Stderr = $err; Combined = ($out + "`n" + $err); Exit = $proc.ExitCode }
        } finally {
            foreach ($f in @($outFile, $errFile)) {
                if (Test-Path -LiteralPath $f -PathType Leaf) { try { [System.IO.File]::Delete($f) } catch { } }
            }
        }
    }
}

Describe 'start-dbhub' {

    It 'script-under-test exists' {
        Test-Path -LiteralPath $script:ScriptUnderTest -PathType Leaf | Should -BeTrue
    }

    It 'nothing configured: explains where it looked, exits 0, creates nothing' -Skip:(-not $script:HasNode) {
        $ws = New-Workspace
        try {
            $r = Invoke-Launcher -ScriptArgs @($ws, '--print-command')
            $r.Exit | Should -Be 0 -Because 'a non-zero exit is reported to the user as a crashed MCP server'
            $r.Combined | Should -Match 'no database config found'
            $r.Stdout | Should -Not -Match 'npx'
            # Both template names, because this branch is reachable for projects on either one:
            # the template is present, only the filled-in config is missing. Naming just the
            # current one sends anyone set up before the rename looking for a file they do not have.
            $r.Combined | Should -BeLike '*dbhub.example.toml*'
            $r.Combined | Should -BeLike '*dbhub.example.local.toml*'
            # The #13 regression: nothing was mounted, so nothing was created.
            (Test-Path -LiteralPath ([System.IO.Path]::Combine($ws, '.turbo-plugin'))) | Should -BeFalse
        } finally { Remove-Workspace -Dir $ws }
    }

    It 'finds a config one level down (the multi-project workspace case)' -Skip:(-not $script:HasNode) {
        $ws = New-Workspace
        try {
            Add-DbConfig -Owner ([System.IO.Path]::Combine($ws, 'proj-1'))
            $r = Invoke-Launcher -ScriptArgs @($ws, '--print-command')
            $r.Exit | Should -Be 0
            $r.Stdout | Should -Match 'proj-1'
            $r.Stdout | Should -Match '--config'
            $r.Stdout | Should -Match ([regex]::Escape($script:DbhubSpec))
            # No bind mount any more, so no path can be created on our behalf.
            $r.Stdout | Should -Not -Match '(?m)^-v$'
        } finally { Remove-Workspace -Dir $ws }
    }

    It 'pins an exact dbhub version, not a range or a floating tag' -Skip:(-not $script:HasNode) {
        # The pin trades "may go stale" for "may break one morning with no diagnosis"; only the
        # first of those can be covered by a reminder (.github/workflows/dbhub-version-check.yml).
        $ws = New-Workspace
        try {
            Add-DbConfig -Owner $ws
            $r = Invoke-Launcher -ScriptArgs @($ws, '--print-command')
            $r.Stdout | Should -Match '@bytebase/dbhub@\d+\.\d+\.\d+'
            $r.Stdout | Should -Not -Match '@bytebase/dbhub@(latest|\^|~)'
        } finally { Remove-Workspace -Dir $ws }
    }

    It 'stops and lists when several projects have a config' -Skip:(-not $script:HasNode) {
        $ws = New-Workspace
        try {
            Add-DbConfig -Owner ([System.IO.Path]::Combine($ws, 'proj-1'))
            Add-DbConfig -Owner ([System.IO.Path]::Combine($ws, 'proj-2'))
            $r = Invoke-Launcher -ScriptArgs @($ws, '--print-command')
            $r.Exit | Should -Be 0
            $r.Combined | Should -Match 'ambiguous'
            $r.Combined | Should -Match 'proj-1'
            $r.Combined | Should -Match 'proj-2'
            $r.Stdout | Should -Not -Match 'npx'
        } finally { Remove-Workspace -Dir $ws }
    }

    It 'a workspace-root config wins outright (that is how the user settles the ambiguity)' -Skip:(-not $script:HasNode) {
        $ws = New-Workspace
        try {
            Add-DbConfig -Owner ([System.IO.Path]::Combine($ws, 'proj-1'))
            Add-DbConfig -Owner ([System.IO.Path]::Combine($ws, 'proj-2'))
            Add-DbConfig -Owner $ws
            $r = Invoke-Launcher -ScriptArgs @($ws, '--print-command')
            $r.Exit | Should -Be 0
            $r.Combined | Should -Not -Match 'ambiguous'
            $r.Stdout | Should -Not -Match 'proj-'
            $r.Stdout | Should -Match 'dbhub\.local\.toml'
        } finally { Remove-Workspace -Dir $ws }
    }

    It 'a DIRECTORY named like the config is not treated as one' -Skip:(-not $script:HasNode) {
        # Exactly the state #13 left behind; passing it on would hand dbhub a directory.
        $ws = New-Workspace
        try {
            $null = New-Item -ItemType Directory -Path ([System.IO.Path]::Combine($ws, '.turbo-plugin', 'dbhub.local.toml')) -Force
            $r = Invoke-Launcher -ScriptArgs @($ws, '--print-command')
            $r.Exit | Should -Be 0
            $r.Combined | Should -Match 'no database config found'
        } finally { Remove-Workspace -Dir $ws }
    }

    It 'does not search deeper than one level' -Skip:(-not $script:HasNode) {
        # Which database you connect to must not depend on how far down someone buried a file.
        $ws = New-Workspace
        try {
            Add-DbConfig -Owner ([System.IO.Path]::Combine($ws, 'group', 'proj-1'))
            $r = Invoke-Launcher -ScriptArgs @($ws, '--print-command')
            $r.Combined | Should -Match 'no database config found'
        } finally { Remove-Workspace -Dir $ws }
    }

    It 'a missing or still-literal session root means the working directory' -Skip:(-not $script:HasNode) {
        # Codex substitutes no variables and passes no project path; it starts the server in the project.
        $ws = New-Workspace
        try {
            Add-DbConfig -Owner $ws
            $r = Invoke-Launcher -ScriptArgs @('--print-command') -WorkingDirectory $ws
            $r.Exit | Should -Be 0
            $r.Stdout | Should -Match ([regex]::Escape('dbhub.local.toml'))
            $r.Combined | Should -Match 'current directory'
            $r2 = Invoke-Launcher -ScriptArgs @('${CLAUDE_PROJECT_DIR}', '--print-command') -WorkingDirectory $ws
            $r2.Stdout | Should -Match ([regex]::Escape($script:DbhubSpec))
        } finally { Remove-Workspace -Dir $ws }
    }

    It 'a bad session root stops cleanly' -Skip:(-not $script:HasNode) {
        $ws = New-Workspace
        try {
            $r2 = Invoke-Launcher -ScriptArgs @(([System.IO.Path]::Combine($ws, 'does-not-exist')), '--print-command')
            $r2.Exit | Should -Be 0
            $r2.Combined | Should -Match 'not a directory'
        } finally { Remove-Workspace -Dir $ws }
    }
}

Describe 'start-dbhub: who may write' {

    BeforeAll {
        function Write-Dbhub {
            param([string]$Dir, [string]$DevReadonly)   # '' = no execute_sql tool for Dev
            $tp = [System.IO.Path]::Combine($Dir, '.turbo-plugin')
            $null = New-Item -ItemType Directory -Path $tp -Force
            $t = "[[sources]]`nid = `"Dev`"`ndsn = `"sqlserver://u:p#1@h/db`"  # comment`n`n" +
                 "[[sources]]`nid = `"Main`"`ndsn = `"sqlserver://u:p@h2/db`"`n`n"
            if ($DevReadonly) { $t += "[[tools]]`nname = `"execute_sql`"`nsource = `"Dev`"`nreadonly = $DevReadonly`n`n" }
            $t += "[[tools]]`nname = `"execute_sql`"`nsource = `"Main`"`nreadonly = true`n`n[[tools]]`nname = `"search_objects`"`nsource = `"Main`"`n"
            [System.IO.File]::WriteAllText([System.IO.Path]::Combine($tp, 'dbhub.local.toml'), $t)
        }
        function Write-Settings {
            param([string]$Dir, [string]$Body)
            $tp = [System.IO.Path]::Combine($Dir, '.turbo-plugin')
            $null = New-Item -ItemType Directory -Path $tp -Force
            [System.IO.File]::WriteAllText([System.IO.Path]::Combine($tp, 'config.toml'), $Body)
        }
    }

    BeforeEach { $script:W = New-Workspace }
    AfterEach { Remove-Workspace -Dir $script:W }

    It 'a read-only config starts' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly 'true'
        $r = Invoke-Launcher -ScriptArgs @($script:W, '--print-command')
        $r.Exit | Should -Be 0
        $r.Stdout | Should -Match ([regex]::Escape($script:DbhubSpec))
    }

    It 'a writable tool with no write environment is refused, exit 0' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly 'false'
        $r = Invoke-Launcher -ScriptArgs @($script:W, '--print-command')
        $r.Exit | Should -Be 0
        $r.Combined | Should -Match 'not starting'
        $r.Combined | Should -Match 'tool "execute_sql" must have readonly = true'
        $r.Stdout | Should -Not -Match ([regex]::Escape($script:DbhubSpec))
    }

    It 'a source with no execute_sql entry is refused (dbhub default is writable)' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly ''
        $r = Invoke-Launcher -ScriptArgs @($script:W, '--print-command')
        $r.Combined | Should -Match ([regex]::Escape('source "Dev": add [[tools]]'))
    }

    It 'the old string list grants no write' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly 'false'
        Write-Settings -Dir $script:W -Body "[db]`nenvironments = [`n  `"dev-db`",`n  `"main-db`",`n]`n"
        $r = Invoke-Launcher -ScriptArgs @($script:W, '--print-command')
        $r.Combined | Should -Match 'not starting'
    }

    It 'a write environment allows its own sources' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly 'false'
        Write-Settings -Dir $script:W -Body ("[db]`n[[db.environments]]`nname = `"dev-db`"`naccess = `"write`"`nconfirm = false`nsources = [`"Dev`"]  # shared dev`n" +
            "[[db.environments]]`nname = `"main-db`"`naccess = `"read`"`nsources = [`"Main`"]`nproduction = true`n")
        $r = Invoke-Launcher -ScriptArgs @($script:W, '--print-command')
        $r.Stdout | Should -Match ([regex]::Escape($script:DbhubSpec))
    }

    It 'access defaults to none, not write' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly 'false'
        Write-Settings -Dir $script:W -Body "[[db.environments]]`nname = `"dev-db`"`nsources = [`"Dev`"]`n"
        $r = Invoke-Launcher -ScriptArgs @($script:W, '--print-command')
        $r.Combined | Should -Match 'not starting'
    }

    It 'production cannot be writable' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly 'true'
        Write-Settings -Dir $script:W -Body "[[db.environments]]`nname = `"main-db`"`naccess = `"write`"`nproduction = true`nsources = [`"Main`"]`n"
        $r = Invoke-Launcher -ScriptArgs @($script:W, '--print-command')
        $r.Combined | Should -Match 'is production and cannot have access = "write"'
    }

    It 'bad values are refused' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly 'true'
        Write-Settings -Dir $script:W -Body "[[db.environments]]`nname = `"dev-db`"`naccess = `"rw`"`n"
        (Invoke-Launcher -ScriptArgs @($script:W, '--print-command')).Combined | Should -Match 'use "none", "read" or "write"'
        Write-Settings -Dir $script:W -Body "[[db.environments]]`nname = `"dev-db`"`nconfirm = `"no`"`n"
        (Invoke-Launcher -ScriptArgs @($script:W, '--print-command')).Combined | Should -Match 'confirm = "no"'
    }

    It 'a source under both a write and a read-only environment is refused' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly 'false'
        Write-Settings -Dir $script:W -Body ("[[db.environments]]`nname = `"dev-db`"`naccess = `"write`"`nsources = [`"Dev`"]`n" +
            "[[db.environments]]`nname = `"main-db`"`naccess = `"read`"`nproduction = true`nsources = [`"Dev`", `"Main`"]`n")
        $r = Invoke-Launcher -ScriptArgs @($script:W, '--print-command')
        $r.Combined | Should -Match ([regex]::Escape('source "Dev" is listed under an environment with access = "write" and also'))
        $r.Stdout | Should -Not -Match ([regex]::Escape($script:DbhubSpec))
    }

    It 'an unknown source under a write environment is reported' -Skip:(-not $script:HasNode) {
        Write-Dbhub -Dir $script:W -DevReadonly 'true'
        Write-Settings -Dir $script:W -Body "[[db.environments]]`nname = `"dev-db`"`naccess = `"write`"`nsources = [`"Dve`"]`n"
        (Invoke-Launcher -ScriptArgs @($script:W, '--print-command')).Combined | Should -Match 'has no source with that id'
    }

    It 'a dbhub config the reader cannot follow is refused' -Skip:(-not $script:HasNode) {
        $file = [System.IO.Path]::Combine($script:W, '.turbo-plugin', 'dbhub.local.toml')
        $null = New-Item -ItemType Directory -Path ([System.IO.Path]::Combine($script:W, '.turbo-plugin')) -Force
        $cases = @(
            @{ Body = "dsn = `"x`"`n"; Expect = 'no [[sources]] tables found' },
            @{ Body = "[[sources]]`ndsn = `"x`"`n"; Expect = 'has no id' },
            @{ Body = "[[sources]]`nid = `"Dev`"`n[ `"tools`" ]`nreadonly = true`n"; Expect = 'cannot read the table header' },
            @{ Body = "[[sources]]`nid = `"Dev`"`ndsn = `"`"`"`nreadonly = true`n`"`"`"`n"; Expect = 'multi-line strings are not supported' }
        )
        foreach ($c in $cases) {
            [System.IO.File]::WriteAllText($file, $c.Body)
            $r = Invoke-Launcher -ScriptArgs @($script:W, '--print-command')
            $r.Combined | Should -Match ([regex]::Escape($c.Expect))
            $r.Stdout | Should -Not -Match ([regex]::Escape($script:DbhubSpec))
        }
    }
}
