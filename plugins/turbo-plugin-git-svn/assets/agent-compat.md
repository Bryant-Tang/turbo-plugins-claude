# 在 Claude Code 以外的 agent 上執行這些 SKILL

本 plugin 的 SKILL 以 Claude Code 的寫法撰寫,但也能在 **Codex** 與 **Cursor** 上執行。每支 SKILL 開頭都指到這份檔。
**在 Claude Code 上讀到這裡就可以跳過**:下面每一條描述的都是 Claude Code 本來就會自己處理的事。

## `${CLAUDE_PLUGIN_ROOT}`:先換成安裝路徑再執行

SKILL 裡的每一條指令都用 `${CLAUDE_PLUGIN_ROOT}` 指到本 plugin 的安裝位置。Claude Code 會在載入 SKILL
時自動替換,**Codex 與 Cursor 不會**:原樣丟進 shell 會展開成空字串,變成 `bash "/scripts/xxx.sh"`,找不到檔案。

**安裝路徑從哪裡來**(只用 agent 環境**明確給你**的路徑,不要自己推測):

1. **主要來源:SKILL.md 本身的路徑。** Codex 列出可用 skill 時會附上每支 `SKILL.md` 的完整路徑
   (例如 `…/turbo-plugin-git-svn/<版本>/skills/tp-push-to-svn/SKILL.md`);Cursor 則是你開啟這份 `SKILL.md`
   時用的完整路徑(本機安裝在 `~/.cursor/plugins/local/turbo-plugin-git-svn/skills/<skill 名稱>/SKILL.md`)。安裝路徑就是它**往上兩層**的目錄
   (去掉 `skills/<skill 名稱>/SKILL.md`)。
2. **輔助來源(只有 Codex):SessionStart hook 的訊息**(「turbo-plugin-git-svn 安裝在 …」)。hook 沒被信任或在這台機器上
   跑不起來時就不會有這段,所以不能只靠它。
3. **執行任何指令前先確認推出來的位置真的是本 plugin**:`<安裝路徑>/assets/agent-compat.md` 與
   `<安裝路徑>/scripts/build-svn-commit.sh` 兩個檔案都要存在(用你讀檔或列目錄的方式確認,不要執行它們)。
   兩個來源都有、但指向不同位置時,以 SKILL.md 推出、且通過這個確認的那個為準,並告訴使用者兩者不一致。

**兩個來源都沒有,或確認不通過,就停下來,不要猜。** 不要執行任何指令,直接告訴使用者你找不到
turbo-plugin-git-svn 的安裝位置,然後結束這一輪:

- Codex:「看不到 skill 的檔案路徑,hook 也沒有回報;可能是 hook 還沒被信任,或在這台機器上執行失敗。請在 Codex CLI
  打 `/hooks`(桌面 App 是 **Settings > Hooks**)確認它的兩個 hook 已信任並開啟,然後**開一個新的對話**再叫我一次。」
- Cursor:「請確認 plugin 資料夾在 `~/.cursor/plugins/local/turbo-plugin-git-svn`(Windows 是
  `%USERPROFILE%\.cursor\plugins\local\turbo-plugin-git-svn`),裡面有 `skills`、`scripts`、`assets` 三個資料夾,
  然後執行 **Developer: Reload Window** 或重開 Cursor,再開一個新的對話叫我一次。」

推測出來的路徑如果錯了,最好的情況是找不到檔案,最壞的
情況是跑到別的版本的腳本,而這些腳本會寫入 SVN。

**路徑一律整段加引號。** 安裝路徑常在使用者資料夾底下,資料夾名稱可能有空格(例如 `C:/Users/<名字 姓氏>/…`)。
換好之後整個腳本路徑要放在雙引號裡:`bash "<安裝路徑>/scripts/<name>.sh" …`,不是 `bash <安裝路徑>/…`。
沒加引號時,shell 會在空格處把路徑切成兩個參數,找不到腳本。

讀 SKILL 提到的其他資產(例如 `${CLAUDE_PLUGIN_ROOT}/assets/repo-target.md`)也照同一個規則換。

## `AskUserQuestion`:停下來問,等使用者回答

SKILL 寫「`AskUserQuestion`:…」的地方,是要**問使用者並等他回答**之後才繼續。沒有這個工具時:

- 問題與選項照 SKILL 的原文,選項照 SKILL 寫的順序編號。**問完就結束這一輪,等使用者回覆。**
- **不可以自己替使用者選**,也不可以把「沒有回答」當成同意。使用者的回答對不上任何選項時,再問一次,不要猜。

**SVN 寫入前的確認用一般訊息列出選項,不要用提問工具;唯一的例外是 Cursor(Grok Build)的 `AskQuestion`。** 這指的是會寫入 SVN 的步驟:建立 SVN 路徑、推送、
遷移、設定 eol-style、從 SVN 移除檔案。SVN 的寫入是永久的,問題存在的唯一目的就是讓人在寫入前擋得住,所以只走
已經實測過的方式:用一般訊息列出問題與選項,然後結束這一輪;只有使用者在**下一則訊息**明確選了確認才往下做。
理由是這些 agent 的提問工具都不保證會等:Codex 的 `request_user_input_async` 送出後立刻回傳 `{"accepted":true}`,
而且畫面預選第一個選項;會等回答的 `request_user_input` 預設只有 Plan 模式能用。Cursor 的 `AskQuestion` 是例外(見下一段),但它
不是每個模型都有,被略過時還會回一句「continue with the information you already have」,所以要照下一段的條件用。

**Cursor(Grok Build)的 `AskQuestion` 可以用在 SVN 寫入確認。** 2026-12-30 在 Windows 的 Grok Build 實測,它會等
使用者點選才往下,而能點選的確認畫面比打字回覆好用。條件是:只有回傳內容是**使用者選了確認那一項**才算同意;略過、
取消、關閉、逾時,或回傳「continue with the information you already have」,都當成**沒有同意**,不寫入 SVN,改用一般
訊息再問一次。你的模型沒有 `AskQuestion` 時,照上面用一般訊息。

SKILL 的每個寫入關卡也寫了同一條保險,以防其他 agent 照樣用了提問工具:只有回傳是使用者選了確認那一項才算同意;
略過、取消、關閉、逾時、預設值、「已送出」「已接受」、「continue with the information you already have」都當成沒有
同意,不寫入 SVN。

**其他問題可以用你自己的提問工具**把選項做成可以點選的形式,但同樣問完就結束這一輪,不要把工具回報的「已送出」、
「已接受」、略過、逾時或預設值當成使用者的回答。

## 只有 Claude Code 才有的工具

- **`ExitWorktree`**(`tp-request-merge` 的收尾):這是 Claude Code 收掉隔離工作副本的工具。沒有它時,
  把「分支已經合併,現在可以安全移除那個 worktree」告訴使用者,讓他用自己的工具收;**不要**自己跑
  `git worktree remove` 或刪分支。
- **`ListAgents` / `SendMessage`**(`assets/occupied-worktree.md`):用來找出佔用某個 worktree 的另一條
  session 並請它處理。沒有它們時直接跳到該檔的「找不到對應的 session」那一步:把狀況與要執行的指令原文
  交給使用者。
- frontmatter 的 `allowed-tools` / `argument-hint` / `user-invocable` 是 Claude Code 的欄位,其他 agent
  會忽略,不影響執行。

## 「執行路由」裡的 Bash 工具 / PowerShell 工具

SKILL 的「執行路由」是照 Claude Code 的兩個 shell 工具寫的(Bash 工具跑 `.sh`、PowerShell 工具跑 `.ps1`)。
只有一個 shell 的 agent 照**要跑哪一支腳本**來對應:

- Linux / macOS → `bash "<安裝路徑>/scripts/<name>.sh" ...`
- **Windows → 一律用 PowerShell 跑 `.ps1`,不要經過 Git Bash:**
  `powershell -NoProfile -ExecutionPolicy Bypass -File "<安裝路徑>\scripts\<Name>.ps1" -Branch <b> ...`
  (`.ps1` 一律用單破折號、PascalCase 的參數,例如 `--branch` → `-Branch`、`--repo-root` → `-RepoRoot`)。
  每支 `.sh` 都有同名的 `.ps1`,行為相同,`.ps1` 內部也不會再呼叫 bash。

為什麼 Windows 不用 Git Bash:Codex 在 Windows 的 sandbox 裡(Cursor 論壇也有「Git Bash 在 Windows 的 sandbox 裡失敗」的回報;Cursor 上未實測,保守起見同樣用 PowerShell),Git Bash(MSYS2 執行環境)起不來——
它需要建立的具名物件與共享記憶體被 sandbox 擋下,行程直接結束,**常見的樣子是「沒有任何輸出、exit 1」**
(openai/codex issue #15016、#54449、#21715)。PATH 上的 `bash` 則常是 `System32\bash.exe`(WSL),同樣不能用。

腳本輸出的 `TP_TOKEN:` 行與 exit code 在兩種跑法下都一樣,SKILL 後續的判斷照常。

**腳本沒有任何輸出就非零結束時,問題在啟動那一層,不在腳本**:本 plugin 的腳本每條失敗路徑都會印出
`TP_TOKEN:ERROR` 或錯誤原因。這時把**你實際執行的那一行指令**與 exit code 原樣告訴使用者,不要只說「腳本設定有問題」。

## Codex / Cursor 的 sandbox:哪些步驟需要提高權限

Codex 預設的 sandbox 只允許寫入**專案資料夾與暫存目錄**,而且專案根的 **`.git` 是唯讀的**,網路預設關閉。
Cursor 的 sandbox 也只允許寫專案資料夾與暫存目錄、網路預設拒絕,並保護 `.git/config`、`.git/hooks` 等檔案。
本 plugin 的腳本因此分兩類:

- **只讀、不連線**(在 sandbox 裡就能跑):`Get-PushPreflight`、`Test-EncodingSupport`。`Get-SvnLog` 只讀,但 SVN 在網路上時需要連線。
- **會寫入 `.git`、SVN 或需要連線**(在 sandbox 裡會失敗):建立 bridge(`Initialize-GitSvnBridge`、`New-RemoteBridge`)、`Build-SvnCommit`(把分支合進 bridge
  worktree)、`Submit-SvnCommit`、`Sync-FromSvn`、`Checkout-SvnBranch`、`New-SvnPath`、`Tag-Release`、
  `Initialize-SvnEolStyle`、`Remove-SvnFile`、`Merge-MainIntoBranches`、`Request-Merge`。SVN 在網路上時,
  連 `svn log` / `svn info` 也需要連線。

跑第二類腳本時,**直接用你這個 agent 提高權限(在 sandbox 外執行)的方式**跑那一條指令,並說明原因
(例如「要寫入 .git 與 SVN」)。不要為了躲開 sandbox 改用別的指令、自己拼 `svn` / `git` 指令,
或把檔案搬到別處。

**提高權限的核准不等於 SKILL 的確認。** Codex 或 Cursor 的權限核准(包括「代我核准」、自動執行這類自動核准模式)只決定
這條指令能不能在 sandbox 外跑;SKILL 規定的「SVN 寫入前先問使用者、結束這一輪等回答」照樣要做,
而且要**先**問完、拿到明確的選項回答,**之後**才送出那條需要提高權限的指令。

## Read / Write / Edit / Glob / Grep

部分 SKILL 的「Tool Preference」要求優先用 Claude Code 的檔案工具。沒有這些工具時用你自己的檔案讀寫方式即可,
但「shell 只用來跑 `git` / `svn` / 本 plugin 的腳本」那條限制照樣適用:**不要**自己拼 `svn commit` / `svn rm` 這類
會寫入 SVN 的指令,一律透過 SKILL 指定的腳本。

## `.claude/settings.local.json`

`tp-setup` 在 Windows 編碼偵測的一個分支會叫你把 `TURBO_PLUGIN_SHELL_HINT` 寫進 `.claude/settings.local.json`。
那是 Claude Code 的設定檔,其他 agent 不會讀它:**跳過這一步**,只照 SKILL 把「改用 pwsh.exe 重啟」那段說明告訴使用者。

## 腳本訊息裡的 `/tp-…`

腳本的錯誤與提示訊息會寫「run /tp-pull-from-svn」之類的字樣。轉述給使用者時換成你這個 agent 呼叫 skill 的寫法
(見下一節)。

## 呼叫 SKILL 的方式

文件與訊息裡寫的 `/tp-setup`、`/tp-push-to-svn`,在 Codex 是 `$tp-setup`、`$tp-push-to-svn`(或用
`/skills` 挑選)。SessionStart hook 在 Codex 上給的提示已經會寫成 `$tp-setup`。Cursor 與 Claude Code 一樣用 `/tp-setup`。

## `CLAUDE.md` 與 `AGENTS.md`

Codex 與 Cursor 讀的是 `AGENTS.md`(Cursor 是否讀 `CLAUDE.md` 取決於它的第三方設定匯入選項,不要依賴)。`tp-setup` 寫專案規範時的處理方式見該 SKILL。
