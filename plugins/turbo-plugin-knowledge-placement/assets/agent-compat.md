# 在 Claude Code 以外的 agent 上執行這些 SKILL

本 plugin 的 SKILL 以 Claude Code 的寫法撰寫,但也能在 **Codex** 與 **Grok Build(原 Cursor)** 上執行。
每支用到下面這些東西的 SKILL,開頭都指到這份檔。
**在 Claude Code 上讀到這裡就可以跳過**:下面每一條描述的都是 Claude Code 本來就會自己處理的事。

> 這份檔在多個 turbo-plugin 裡**逐字相同**(CI 會檢查)。只對單一 plugin 成立的事寫在該 plugin 的 SKILL 或 README,
> 不寫在這裡。

## `${CLAUDE_PLUGIN_ROOT}`:先換成安裝路徑再執行

SKILL 裡的指令與檔案路徑用 `${CLAUDE_PLUGIN_ROOT}` 指到本 plugin 的安裝位置。Claude Code 會在載入 SKILL
時自動替換,**Codex 與 Grok Build 不會**:原樣丟進 shell 會展開成空字串,變成 `"/scripts/xxx.ps1"`,找不到檔案。

**安裝路徑從哪裡來**(只用 agent 環境**明確給你**的路徑,不要自己推測):

1. **SKILL.md 本身的路徑。** Codex 列出可用 skill 時會附上每支 `SKILL.md` 的完整路徑
   (例如 `…/<plugin 名稱>/<版本>/skills/<skill 名稱>/SKILL.md`);Grok Build 則是你開啟這份 `SKILL.md` 時用的
   完整路徑。安裝路徑就是它**往上兩層**的目錄(去掉 `skills/<skill 名稱>/SKILL.md`)。
2. **執行任何指令前先確認推出來的位置真的是這個 plugin**:`<安裝路徑>/assets/agent-compat.md` 要存在,而且
   `<安裝路徑>/.claude-plugin/plugin.json` 的 `name` 要等於 SKILL 開頭那段寫的 plugin 名稱
   (用你讀檔或列目錄的方式確認,不要執行任何東西)。

**拿不到 SKILL.md 的路徑,或確認不通過,就停下來,不要猜。** 不要執行任何指令,告訴使用者你找不到這個 plugin
的安裝位置,請他確認 plugin 已安裝並啟用,然後**開一個新的對話**再叫你一次,接著結束這一輪。
推測出來的路徑如果錯了,最好的情況是找不到檔案,最壞的情況是跑到別的版本的腳本。

**路徑一律整段加引號。** 安裝路徑常在使用者資料夾底下,名稱可能有空格(例如 `C:/Users/<名字 姓氏>/…`)。

讀 SKILL 提到的其他資產(例如 `${CLAUDE_PLUGIN_ROOT}/assets/…`)也照同一個規則換。

## `AskUserQuestion`:停下來問,等使用者回答

SKILL 寫「用 `AskUserQuestion` 問…」的地方,是要**問使用者並等他回答**之後才繼續。沒有這個工具時:

- 問題與選項照 SKILL 的原文,選項照 SKILL 寫的順序編號,用一般訊息列出來。**問完就結束這一輪,等使用者回覆。**
- **不可以自己替使用者選**,也不可以把「沒有回答」當成同意。回答對不上任何選項時再問一次,不要猜。
- 想用你自己的提問工具把選項做成可以點選的形式也可以,但同樣問完就結束這一輪。工具回報的「已送出」「已接受」、
  略過、取消、關閉、逾時、預設值,或「continue with the information you already have」都**不是**使用者的回答。
  原因是這些工具不保證會等:Codex 的 `request_user_input_async` 送出後立刻回傳 `{"accepted":true}`,畫面還預選
  第一個選項;Grok Build 的 `AskQuestion` 會等使用者點選,但不是每個模型都有,被略過時會回「continue…」。

**對外或無法復原的動作**(SKILL 會在那一步寫明,例如送出 GitHub issue、提交 commit、刪除檔案、停掉別的程序):
只有使用者**明確選了確認那一項**才往下。Grok Build 的 `AskQuestion` 回傳使用者選了確認那一項時可以算數;
Codex 一律用一般訊息問,等使用者在**下一則訊息**明確回答。只是「好」「繼續」這類沒指明選項的話不算同意,再問一次。

## 只有一個 shell 時怎麼跑腳本

SKILL 的「執行路由」是照 Claude Code 的兩個 shell 工具寫的(Bash 工具跑 `.sh`、PowerShell 工具跑 `.ps1`)。
只有一個 shell 的 agent 照**要跑哪一支腳本**對應:

- Linux / macOS → `bash "<安裝路徑>/scripts/<name>.sh" ...`
- **Windows → 一律用 PowerShell 跑 `.ps1`,不要經過 Git Bash:**
  `powershell -NoProfile -ExecutionPolicy Bypass -File "<安裝路徑>\scripts\<Name>.ps1" -Project <p> ...`
  (`.ps1` 一律用單破折號、PascalCase 的參數,例如 `--repo-root` → `-RepoRoot`)。

為什麼 Windows 不用 Git Bash:Codex 在 Windows 的 sandbox 裡,Git Bash(MSYS2 執行環境)起不來,
**常見的樣子是「沒有任何輸出、exit 1」**(openai/codex issue #15016、#54449、#21715);Grok Build 上沒有實測,
保守起見同樣用 PowerShell。PATH 上的 `bash` 則常是 `System32\bash.exe`(WSL),同樣不能用。

**腳本沒有任何輸出就非零結束時,問題多半在啟動那一層,不在腳本**:把**你實際執行的那一行指令**與 exit code
原樣告訴使用者,不要只說「腳本有問題」。

## sandbox:哪些步驟需要提高權限

Codex 預設的 sandbox 只允許寫入**專案資料夾與暫存目錄**,專案根的 `.git` 是唯讀的,網路預設關閉。
Grok Build 的 sandbox 同樣只允許寫專案資料夾與暫存目錄、網路預設拒絕。所以**需要連網、要寫到專案以外、
要寫 `.git`(包括 `git commit`),或要啟動、停止其他程序**的指令,在 sandbox 裡會失敗。SKILL 在這類步驟會寫明。

遇到時,**直接用你這個 agent 提高權限(在 sandbox 外執行)的方式**跑那一條指令,並說明原因
(例如「要連網下載套件」)。不要為了躲開 sandbox 改用別的指令,或把檔案搬到別處。

**提高權限的核准不等於 SKILL 的確認。** 權限核准(包括自動核准模式)只決定這條指令能不能在 sandbox 外跑;
SKILL 規定要先問使用者的事照樣要**先**問完、拿到明確回答,**之後**才送出那條指令。

## 只有 Claude Code 才有的東西

- **Read / Write / Edit / Glob / Grep**:SKILL 的「Tool Preference」要求優先用這些檔案工具。沒有時用你自己的
  檔案讀寫方式即可。
- **subagent**:「委派 subagent」那類說明在沒有 subagent 的 agent 上直接自己做。
- frontmatter 的 `allowed-tools` / `argument-hint` / `user-invocable` 是 Claude Code 的欄位,其他 agent 會忽略。
- **相依的 plugin 不會自動裝上**:Codex 與 Grok Build 的 plugin 沒有相依機制。SKILL 或 README 提到的另一個
  turbo-plugin(例如回報問題用的 `turbo-plugin-feedback` / `tp-report-issue`)要使用者另外安裝;沒裝就照實告訴使用者。

## 呼叫 SKILL 的方式

文件與訊息裡寫的 `/tp-…`,在 Codex 是 `$tp-…`(或用 `/skills` 挑選);Grok Build 與 Claude Code 一樣用 `/tp-…`。

## `CLAUDE.md` 與 `AGENTS.md`

Codex 與 Grok Build 讀的是 `AGENTS.md`(Grok Build 是否讀 `CLAUDE.md` 取決於它的第三方設定匯入選項,不要依賴)。
SKILL 要把東西寫進 `CLAUDE.md` 時怎麼處理,見該 SKILL。
