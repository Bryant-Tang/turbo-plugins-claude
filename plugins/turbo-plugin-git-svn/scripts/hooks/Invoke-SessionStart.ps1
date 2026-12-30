Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'

. ([System.IO.Path]::Combine($PSScriptRoot, '..', 'lib', 'Common.ps1'))

# Codex runs this same hooks.json (it sets PLUGIN_ROOT, and CLAUDE_PLUGIN_ROOT for compatibility),
# but unlike Claude Code it does NOT substitute ${CLAUDE_PLUGIN_ROOT} inside SKILL.md text. The
# skills locate every script through that token, so on Codex this hook is the one place that knows
# the install path: it hands it to the agent as context. Claude Code sets CLAUDECODE=1 for the
# processes it spawns; it never needs this and gets exactly the output it always did.
$script:IsCodex = (-not [string]::IsNullOrEmpty($env:PLUGIN_ROOT)) -and ($env:CLAUDECODE -ne '1')

# Emit-Json: $Message is the optional user-facing systemMessage. On Codex the plugin root is added
# as additionalContext on every path, including the silent ones.
function Emit-Json {
    param([string]$Message)
    $payload = @{}
    if (-not [string]::IsNullOrEmpty($Message)) {
        $payload['systemMessage'] = $Message
    }
    if ($script:IsCodex) {
        $ctx = "turbo-plugin-git-svn 安裝在 $($env:PLUGIN_ROOT)。這個 plugin 的 SKILL.md 裡出現的 `${CLAUDE_PLUGIN_ROOT} 一律代表這個路徑:執行 SKILL 裡的指令前,先把它換成這個路徑再跑(這個環境不會自動替換)。"
        $payload['hookSpecificOutput'] = @{ hookEventName = 'SessionStart'; additionalContext = $ctx }
    }
    $json = ($payload | ConvertTo-Json -Compress -Depth 6)
    [Console]::Out.Write($json)
}

try {
    # pre-check (1): inside a git work tree?
    $inside = (& git rev-parse --is-inside-work-tree 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $inside -ne 'true') {
        Emit-Json
        exit 0
    }

    # pre-check (2): inside a submodule? silent exit if so
    if (Test-IsSubmodule) {
        Emit-Json
        exit 0
    }

    $cwd = (Get-Location).Path
    $markerDir = Join-Path $cwd '.turbo-plugin'

    if (Test-Path -LiteralPath $markerDir -PathType Container) {
        # Marker present — bootstrap is done. turbo-plugin-git-svn has no marker-present
        # runtime concern (dbhub / IIS applicationhost live in sibling plugins), so this
        # is a silent exit.
        Emit-Json
        exit 0
    }

    # Marker missing — plugin installed but bootstrap not done
    $commonDir = (& git rev-parse --path-format=absolute --git-common-dir 2>$null | Out-String).Trim()
    $topLevel = (& git rev-parse --path-format=absolute --show-toplevel 2>$null | Out-String).Trim()
    if ([string]::IsNullOrWhiteSpace($commonDir) -or [string]::IsNullOrWhiteSpace($topLevel)) {
        Emit-Json
        exit 0
    }
    $mainPath = Get-NormalizedAbsolutePath -Path ([System.IO.Path]::GetDirectoryName($commonDir))
    $curPath = Get-NormalizedAbsolutePath -Path $topLevel

    # How the user invokes a skill differs: `/tp-setup` in Claude Code, `$tp-setup` in Codex.
    $setup = '/tp-setup'
    $agent = 'Claude'
    if ($script:IsCodex) {
        $setup = '$tp-setup'
        $agent = 'Codex'
    }
    if ($mainPath -eq $curPath) {
        Emit-Json -Message "turbo-plugin: 偵測到本 worktree 尚未 bootstrap。請執行 $setup 完成設定。"
    } else {
        Emit-Json -Message "turbo-plugin: 偵測到本 worktree 尚未 bootstrap,且這裡是 peer worktree。請到主 worktree ($mainPath) 啟動 $agent 並執行 $setup,完成 bootstrap 後再回此 worktree 工作。"
    }
    exit 0
} catch {
    [Console]::Error.WriteLine("turbo-plugin Invoke-SessionStart: $($_.Exception.Message)")
    Emit-Json
    exit 0
}
