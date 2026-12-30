# 在 Claude Code 以外的 agent 上執行這些 SKILL

本 plugin 的 SKILL 以 Claude Code 的寫法撰寫,但也能在 **Codex** 上執行。每支 SKILL 開頭都指到這份檔。
**在 Claude Code 上讀到這裡就可以跳過**:下面每一條描述的都是 Claude Code 本來就會自己處理的事。

## `${CLAUDE_PLUGIN_ROOT}`:先換成安裝路徑再執行

SKILL 裡的每一條指令都用 `${CLAUDE_PLUGIN_ROOT}` 指到本 plugin 的安裝位置。Claude Code 會在載入 SKILL
時自動替換,**Codex 不會**:原樣丟進 shell 會展開成空字串,變成 `bash "/scripts/xxx.sh"`,找不到檔案。

**安裝路徑從哪裡來**(只用 agent 環境**明確給你**的路徑,不要自己推測):

1. **主要來源:SKILL.md 本身的路徑。** Codex 列出可用 skill 時會附上每支 `SKILL.md` 的完整路徑
   (例如 `…/turbo-plugin-git-svn/<版本>/skills/tp-push-to-svn/SKILL.md`)。安裝路徑就是它**往上兩層**的目錄
   (去掉 `skills/<skill 名稱>/SKILL.md`)。
2. **輔助來源:SessionStart hook 的訊息**(「turbo-plugin-git-svn 安裝在 …」)。hook 沒被信任或在這台機器上
   跑不起來時就不會有這段,所以不能只靠它。
3. **執行任何指令前先確認推出來的位置真的是本 plugin**:`<安裝路徑>/assets/agent-compat.md` 與
   `<安裝路徑>/scripts/build-svn-commit.sh` 兩個檔案都要存在(用你讀檔或列目錄的方式確認,不要執行它們)。
   兩個來源都有、但指向不同位置時,以 SKILL.md 推出、且通過這個確認的那個為準,並告訴使用者兩者不一致。

**兩個來源都沒有,或確認不通過,就停下來,不要猜。** 不要執行任何指令,直接告訴使用者:「我找不到
turbo-plugin-git-svn 的安裝位置(看不到 skill 的檔案路徑,hook 也沒有回報;可能是 hook 還沒被信任,或在這台
機器上執行失敗)。請在 Codex CLI 打 `/hooks`(桌面 App 是 **Settings > Hooks**)確認它的兩個 hook 已信任並開啟,
然後**開一個新的對話**再叫我一次。」然後結束這一輪。推測出來的路徑如果錯了,最好的情況是找不到檔案,最壞的
情況是跑到別的版本的腳本,而這些腳本會寫入 SVN。

**路徑一律整段加引號。** 安裝路徑常在使用者資料夾底下,資料夾名稱可能有空格(例如 `C:/Users/<名字 姓氏>/…`)。
換好之後整個腳本路徑要放在雙引號裡:`bash "<安裝路徑>/scripts/<name>.sh" …`,不是 `bash <安裝路徑>/…`。
沒加引號時,shell 會在空格處把路徑切成兩個參數,找不到腳本。

讀 SKILL 提到的其他資產(例如 `${CLAUDE_PLUGIN_ROOT}/assets/repo-target.md`)也照同一個規則換。

## `AskUserQuestion`:停下來問,等使用者回答

SKILL 寫「`AskUserQuestion`:…」的地方,是要**問使用者並等他回答**之後才繼續。沒有這個工具時:

- 用一般訊息把問題與選項原文列出來(選項照 SKILL 寫的順序編號),**然後結束這一輪,等使用者回覆**。
- **不可以自己替使用者選**,也不可以把「沒有回答」當成同意。這條在會寫入 SVN 的步驟(建立 SVN 路徑、
  推送、遷移、從 SVN 移除檔案)是硬規則:SVN 的寫入是永久的,問題存在的唯一目的就是讓人在寫入前擋得住。
- 使用者的回答對不上任何選項時,再問一次,不要猜。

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
只有一個 shell 的 agent 照**要跑哪一支腳本**來對應,判斷 Git Bash 的方式不變:

- Linux / macOS → `bash "<安裝路徑>/scripts/<name>.sh" ...`
- Windows + 有 Git Bash → 用 Git Bash 跑 `.sh`:`& "C:\Program Files\Git\bin\bash.exe" "<安裝路徑>/scripts/<name>.sh" ...`
  (PowerShell 裡)。**不要**用 PATH 上的 `bash`,那常是 `System32\bash.exe`(WSL),會在 Linux 子系統裡跑、找不到 Windows 的 git / svn。
- Windows + 沒有 Git Bash → `powershell -NoProfile -ExecutionPolicy Bypass -File "<安裝路徑>\scripts\<Name>.ps1" -Branch <b> ...`
  (`.ps1` 一律用單破折號、PascalCase 的參數)。

腳本輸出的 `TP_TOKEN:` 行與 exit code 在兩種跑法下都一樣,SKILL 後續的判斷照常。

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
`/skills` 挑選)。SessionStart hook 在 Codex 上給的提示已經會寫成 `$tp-setup`。

## `CLAUDE.md` 與 `AGENTS.md`

Codex 讀的是 `AGENTS.md`,不讀 `CLAUDE.md`。`tp-setup` 寫專案規範時的處理方式見該 SKILL。
