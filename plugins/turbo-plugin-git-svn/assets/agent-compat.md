# 在 Claude Code 以外的 agent 上執行這些 SKILL

本 plugin 的 SKILL 以 Claude Code 的寫法撰寫,但也能在 **Codex** 上執行。每支 SKILL 開頭都指到這份檔。
**在 Claude Code 上讀到這裡就可以跳過**:下面每一條描述的都是 Claude Code 本來就會自己處理的事。

## `${CLAUDE_PLUGIN_ROOT}`:先換成安裝路徑再執行

SKILL 裡的每一條指令都用 `${CLAUDE_PLUGIN_ROOT}` 指到本 plugin 的安裝位置。Claude Code 會在載入 SKILL
時自動替換,**Codex 不會**:原樣丟進 shell 會展開成空字串,變成 `bash "/scripts/xxx.sh"`,找不到檔案。

- 本 plugin 的 SessionStart hook 會在 session 一開始告訴你安裝路徑(「turbo-plugin-git-svn 安裝在 …」)。
  **執行任何指令前,先把 `${CLAUDE_PLUGIN_ROOT}` 換成那個路徑。**
- **沒看到那段訊息就停下來,不要自己推測路徑。** 最常見的原因是 hook 還沒被信任:Codex 對新裝或更新過的
  plugin hook 一律先跳過,直到使用者審核並信任(plugin 更新改到腳本時也要重新信任)。這時不要執行任何指令,
  直接告訴使用者:「turbo-plugin-git-svn 的 hook 還沒被信任,我找不到腳本的位置。請在 Codex CLI 打 `/hooks`
  (桌面 App 是 **Settings > Hooks**)信任它的兩個 hook,然後**開一個新的 session** 再叫我一次。」然後結束這一輪。
  推測出來的路徑如果錯了,最好的情況是找不到檔案,最壞的情況是跑到別的版本的腳本,而這些腳本會寫入 SVN。
- 讀 SKILL 提到的其他資產(例如 `${CLAUDE_PLUGIN_ROOT}/assets/repo-target.md`)也照同一個規則換。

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

## 呼叫 SKILL 的方式

文件與訊息裡寫的 `/tp-setup`、`/tp-push-to-svn`,在 Codex 是 `$tp-setup`、`$tp-push-to-svn`(或用
`/skills` 挑選)。SessionStart hook 在 Codex 上給的提示已經會寫成 `$tp-setup`。

## `CLAUDE.md` 與 `AGENTS.md`

Codex 讀的是 `AGENTS.md`,不讀 `CLAUDE.md`。`tp-setup` 寫專案規範時的處理方式見該 SKILL。
