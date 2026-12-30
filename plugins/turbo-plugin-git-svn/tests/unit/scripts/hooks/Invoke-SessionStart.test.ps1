# Invoke-SessionStart.test.ps1 (Pester 5)
#
# Script: scripts/hooks/Invoke-SessionStart.ps1 (turbo-plugin-git-svn)
# Behavior: advisory hook(全部走 advisory message，不會 block session):
#   pre-check (1) — 非 git work tree → silent emit `{}` exit 0
#   pre-check (2) — 在 git submodule → silent emit `{}` exit 0
#   主邏輯:
#     (a) marker (.turbo-plugin/) 存在 → silent 通過(git-svn 無 marker-present 執行期關切)
#     (b) marker 不存在 + main worktree → advisory(請跑 /tp-setup)
#     (c) marker 不存在 + peer worktree → advisory(請回主 worktree 跑 /tp-setup)
#
# 因為設計是 advisory + 永遠 exit 0，本測試 focus 在「stdout JSON payload 內容」上。
#
# Cases:
#   1. non-git cwd: 非 git repo → silent exit 0 + `{}`
#   2. 沒 marker(main worktree):git init + 沒 .turbo-plugin/ → exit 0 + stdout 含
#      systemMessage 含 /tp-setup 提示
#   3. Codex(PLUGIN_ROOT 有設、CLAUDECODE 沒設)+ non-git:additionalContext 帶出安裝路徑
#   4. Codex + 沒 marker:提示改成 $tp-setup,同時帶 systemMessage 與 additionalContext
#   5. Claude Code(CLAUDECODE=1)即使 PLUGIN_ROOT 有值也維持 `{}`
#   6. 安裝路徑含空格:把 scripts/ 複製到含空格的目錄,照 hooks/codex-hooks.json 的 commandWindows
#      寫法(`powershell -File "<路徑>"`)從那裡跑;路徑要完整出現在 additionalContext 裡
#
# Invoke-Hook 每次都明確設定這兩個變數:測試本身可能就跑在 Codex 或 Claude Code 裡,
# 繼承下來的值會讓 case 1 / 2 的預期失準。

BeforeAll {
    $pluginRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, '..', '..', '..', '..'))
    $script:ScriptUnderTest = [System.IO.Path]::Combine($pluginRoot, 'scripts', 'hooks', 'Invoke-SessionStart.ps1')
    $script:SandboxRoot = [System.IO.Path]::Combine($pluginRoot, 'tests', '.sandbox', 'sandboxes')

    function New-Sandbox {
        param([string]$Purpose)
        $guid = [Guid]::NewGuid().ToString('N').Substring(0, 12)
        $dir = [System.IO.Path]::Combine($script:SandboxRoot, "turbo-plugin-test-$Purpose-$guid")
        $null = New-Item -ItemType Directory -Path $dir -Force
        return $dir
    }
    # The non-git case MUST run from a dir that is NOT inside any git work tree. The repo-relative
    # tests/.sandbox/ lives INSIDE this repo's work tree, so a sandbox there would inherit the outer
    # repo. Use OS temp (outside the repo) for that one case only; long-form via GetFullPath so 8.3
    # short-names never appear.
    function New-NonGitSandbox {
        param([string]$Purpose)
        $guid = [Guid]::NewGuid().ToString('N').Substring(0, 12)
        $dir = [System.IO.Path]::GetFullPath(
            [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "turbo-plugin-test-$Purpose-$guid"))
        $null = New-Item -ItemType Directory -Path $dir -Force
        return $dir
    }
    function Remove-Sandbox {
        param([string]$Dir)
        if ([string]::IsNullOrWhiteSpace($Dir)) { return }
        try {
            if ([System.IO.Directory]::Exists($Dir)) {
                Get-ChildItem -LiteralPath $Dir -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                    try {
                        $fa = [System.IO.File]::GetAttributes($_.FullName)
                        if ($fa -band [System.IO.FileAttributes]::ReadOnly) {
                            [System.IO.File]::SetAttributes($_.FullName, $fa -band (-bnot [System.IO.FileAttributes]::ReadOnly))
                        }
                    } catch { }
                }
                [System.IO.Directory]::Delete($Dir, $true)
            }
        } catch { }
    }

    function Invoke-GitSilent {
        $allArgs = $args
        $oldEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            & git @allArgs 2>$null | Out-Null
        } catch {
            # tolerate noisy git stderr
        } finally {
            $ErrorActionPreference = $oldEap
        }
    }

    function Invoke-Hook {
        param([string]$WorkDir, [string]$PluginRoot = '', [string]$ClaudeCode = '', [string]$ScriptPath = '')
        # Start-Process inherits this process's environment, so set (or clear) the two variables
        # the hook branches on for the duration of the call and restore them afterwards.
        $savedRoot = $env:PLUGIN_ROOT
        $savedCc = $env:CLAUDECODE
        if ($PluginRoot) { $env:PLUGIN_ROOT = $PluginRoot } else { Remove-Item Env:PLUGIN_ROOT -ErrorAction SilentlyContinue }
        if ($ClaudeCode) { $env:CLAUDECODE = $ClaudeCode } else { Remove-Item Env:CLAUDECODE -ErrorAction SilentlyContinue }
        $tmpStdout = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "tp-hookout-$([Guid]::NewGuid().ToString('N')).txt")
        $tmpStderr = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "tp-hookerr-$([Guid]::NewGuid().ToString('N')).txt")
        try {
            # Quote -File so a spaced repo/parent path (AE8) survives Start-Process's space-join.
            $target = if ($ScriptPath) { $ScriptPath } else { $script:ScriptUnderTest }
            $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $target + '"'))
            $proc = Start-Process -FilePath 'powershell.exe' `
                -ArgumentList $argList -WorkingDirectory $WorkDir `
                -RedirectStandardOutput $tmpStdout `
                -RedirectStandardError $tmpStderr `
                -NoNewWindow -PassThru -Wait
            $stdout = if (Test-Path -LiteralPath $tmpStdout -PathType Leaf) { [System.IO.File]::ReadAllText($tmpStdout, [System.Text.Encoding]::UTF8) } else { '' }
            $stderr = if (Test-Path -LiteralPath $tmpStderr -PathType Leaf) { [System.IO.File]::ReadAllText($tmpStderr, [System.Text.Encoding]::UTF8) } else { '' }
            return @{ Stdout = $stdout; Stderr = $stderr; Exit = $proc.ExitCode }
        } finally {
            if ($null -ne $savedRoot) { $env:PLUGIN_ROOT = $savedRoot } else { Remove-Item Env:PLUGIN_ROOT -ErrorAction SilentlyContinue }
            if ($null -ne $savedCc) { $env:CLAUDECODE = $savedCc } else { Remove-Item Env:CLAUDECODE -ErrorAction SilentlyContinue }
            foreach ($t in @($tmpStdout, $tmpStderr)) {
                if (Test-Path -LiteralPath $t -PathType Leaf) {
                    try { [System.IO.File]::Delete($t) } catch { }
                }
            }
        }
    }
}

Describe 'Invoke-SessionStart' {

    Context 'Case 1: non-git cwd silent' {
        BeforeAll {
            # Must be OUTSIDE any git work tree (see New-NonGitSandbox note above).
            $script:sb1 = New-NonGitSandbox 'hook-ss-nongit'
            $script:r1 = Invoke-Hook -WorkDir $script:sb1
        }
        AfterAll { Remove-Sandbox $script:sb1 }

        It 'non-git exits 0' { $script:r1.Exit | Should -Be 0 }
        # contract: 非 git → emit `{}` silent。不應該 emit systemMessage。
        It 'stdout is empty JSON object' { $script:r1.Stdout | Should -Match '^\{\s*\}\s*$' }
    }

    Context 'Case 2: no marker main worktree prompts setup' {
        BeforeAll {
            $script:sb3 = New-Sandbox 'hook-ss-nomarker'
            Push-Location -LiteralPath $script:sb3
            try {
                Invoke-GitSilent init -q -b main
                Invoke-GitSilent config user.email 'test@example.invalid'
                Invoke-GitSilent config user.name 'Test'
                [System.IO.File]::WriteAllText((Join-Path $script:sb3 'init.txt'), 'init', (New-Object System.Text.UTF8Encoding($false)))
                Invoke-GitSilent add -A
                & git -c commit.gpgsign=false commit -q -m init *>$null
            } finally { Pop-Location }
            $script:r3 = Invoke-Hook -WorkDir $script:sb3
        }
        AfterAll { Remove-Sandbox $script:sb3 }

        It 'no-marker exits 0' { $script:r3.Exit | Should -Be 0 }
        It 'stdout 含 systemMessage 欄' { $script:r3.Stdout | Should -Match '"systemMessage"' }
        It '訊息提到 /tp-setup' { $script:r3.Stdout | Should -Match '/tp-setup' }
    }

    Context 'Case 3: Codex non-git reports plugin root' {
        BeforeAll {
            $script:sb5 = New-NonGitSandbox 'hook-ss-codex-nongit'
            $script:r5 = Invoke-Hook -WorkDir $script:sb5 -PluginRoot 'C:\codex\plugins\git-svn'
            $script:j5 = $script:r5.Stdout | ConvertFrom-Json
        }
        AfterAll { Remove-Sandbox $script:sb5 }

        It 'exits 0' { $script:r5.Exit | Should -Be 0 }
        It 'hookEventName is SessionStart' { $script:j5.hookSpecificOutput.hookEventName | Should -Be 'SessionStart' }
        It 'context names the install path' {
            $script:j5.hookSpecificOutput.additionalContext.Contains('C:\codex\plugins\git-svn') | Should -BeTrue
        }
        It 'no systemMessage on the silent path' { $script:r5.Stdout | Should -Not -Match 'systemMessage' }
    }

    Context 'Case 4: Codex no marker uses $tp-setup' {
        BeforeAll {
            $script:sb6 = New-Sandbox 'hook-ss-codex-nomarker'
            Push-Location -LiteralPath $script:sb6
            try {
                Invoke-GitSilent init -q -b main
                Invoke-GitSilent config user.email 'test@example.invalid'
                Invoke-GitSilent config user.name 'Test'
                [System.IO.File]::WriteAllText((Join-Path $script:sb6 'init.txt'), 'init', (New-Object System.Text.UTF8Encoding($false)))
                Invoke-GitSilent add -A
                & git -c commit.gpgsign=false commit -q -m init *>$null
            } finally { Pop-Location }
            $script:r6 = Invoke-Hook -WorkDir $script:sb6 -PluginRoot 'C:\codex\plugins\git-svn'
            $script:j6 = $script:r6.Stdout | ConvertFrom-Json
        }
        AfterAll { Remove-Sandbox $script:sb6 }

        It 'prompt says $tp-setup' { $script:j6.systemMessage.Contains('$tp-setup') | Should -BeTrue }
        It 'prompt does not say /tp-setup' { $script:j6.systemMessage.Contains('/tp-setup') | Should -BeFalse }
        It 'context still added' { $script:j6.hookSpecificOutput.additionalContext | Should -Not -BeNullOrEmpty }
    }

    Context 'Case 5: Claude Code ignores PLUGIN_ROOT' {
        BeforeAll {
            $script:sb7 = New-NonGitSandbox 'hook-ss-claude-nongit'
            $script:r7 = Invoke-Hook -WorkDir $script:sb7 -PluginRoot 'C:\somewhere' -ClaudeCode '1'
        }
        AfterAll { Remove-Sandbox $script:sb7 }

        It 'stdout is still {}' { $script:r7.Stdout | Should -Match '^\{\s*\}\s*$' }
    }

    Context 'Case 6: install path with a space' {
        BeforeAll {
            $script:sb8 = New-NonGitSandbox 'hook-ss-spaced'
            $script:spacedRoot = [System.IO.Path]::Combine($script:sb8, 'user name', 'plugin')
            $null = New-Item -ItemType Directory -Path $script:spacedRoot -Force
            $srcScripts = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetDirectoryName($script:ScriptUnderTest))
            Copy-Item -LiteralPath $srcScripts -Destination $script:spacedRoot -Recurse
            $spacedScript = [System.IO.Path]::Combine($script:spacedRoot, 'scripts', 'hooks', 'Invoke-SessionStart.ps1')
            $script:r8 = Invoke-Hook -WorkDir $script:sb8 -PluginRoot $script:spacedRoot -ScriptPath $spacedScript
            $script:j8 = $script:r8.Stdout | ConvertFrom-Json
        }
        AfterAll { Remove-Sandbox $script:sb8 }

        It 'exits 0' { $script:r8.Exit | Should -Be 0 }
        It 'context names the whole spaced path' {
            $script:j8.hookSpecificOutput.additionalContext.Contains($script:spacedRoot) | Should -BeTrue
        }
    }
}
