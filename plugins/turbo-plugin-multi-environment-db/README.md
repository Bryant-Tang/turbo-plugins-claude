# turbo-plugin-multi-environment-db

多環境 DB 開發輔助 plugin。turbo-plugins-claude marketplace 的獨立 plugin。**0.7.4 以前叫 `turbo-plugin-three-environment-db`**，從舊名升級見下方「升級」。

## 內容

- **`tp-setup`** skill — 設定入口:先跑共用 base 段（建 `.turbo-plugin/` + concern-neutral 共用檔），再做 db concern（部署 `dbhub.example.toml` 範本、提示複製填 `dbhub.local.toml`、寫 `config.toml` 的 `db` 標記區塊、peer-mode 處理 per-peer `dbhub.local.toml`）。無 git repo 時**照樣完成**（見下方）。`tp-db-management` 靠 skill 自身 description 讓 agent 主動觸發（`conventions.md` 機制已退役）。
- **`tp-db-management`** skill — DB 相關開發雜務（SQL 腳本撰寫等），附兩份模板
  （`assets/sql-script-template.sql` 與 `assets/module-script-template.sql`）。
  產出的 SQL 落在 `<sql_root>/<env>/<slug>/`，`<slug>` **有 git 就是當前 branch 名**（行為與
  先前相同、不會問你）；**沒有 git 才問**，而且是列出既有資料夾讓你選，不是給一個空白輸入框——
  手打會讓同一件事散進兩個名字相近的資料夾，而沒有任何東西會提醒。
- **可覆寫物件走固定檔名** — stored procedure / view / function / trigger 不落在 `<slug>/`，改落在
  `<sql_root>/<env>/_modules/<db>/{Procedures,Views,Functions,Triggers}/<schema>.<物件名>.sql`。
  用 branch 當分組鍵對「加欄位」「補資料」這種**累加型**動作是對的，但對「一改就是整個物件被取代」
  的東西會靜默出事：兩條分支各改同一支 SP，會是兩個**不同路徑**的新增檔——git 合併零衝突、兩支腳本
  都執行成功（`ALTER PROCEDURE` 覆寫既有 SP 完全合法）、沒有任何錯誤訊息，而**先跑的那份改動就沒了**。
  固定檔名讓它變成同一路徑的兩份內容，**git 必然衝突**，把資料庫層的靜默問題搬到 git 層變成吵鬧的問題。
  連帶：回滾腳本不用再寫（`git show <tag>:<path>` 就是前一版全文），「這次要跑哪幾支」也有了可靠來源
  （`git diff --name-only <tag>..HEAD`）。細節（判準、按需納管、基線必須來自目標環境）見 SKILL。
  只保證 SQL Server（靠 `CREATE OR ALTER`，2016 SP1+）。
- **SQL 落點的根目錄可自訂** — `.turbo-plugin/config.toml` 的 `[db] sql_root`。專案本來就有自己的
  慣例（`db/scripts`、`sql`、`database/migrations` …）時設它，就不必為了 turbo-plugin 多開一個
  `.turbo-plugin/sql/`。**沒設就是原本的 `.turbo-plugin/sql`，逐字元相同**，既有專案不受影響。
  底下的 `<slug>/` 那層不變。相對路徑的基準是**工作區根**（`config.toml` 那一層），
  **不接受絕對路徑**——那會讓一個進版控的檔案帶上機器路徑。換了落點時 skill 會先跑 `git check-ignore`
  確認新位置沒有被專案既有的 ignore 規則擋掉；被擋掉的話產出的 SQL 永遠不會出現在 `git status`，
  而那個失敗是完全靜默的。
- **環境名稱、數量與權限都可自訂** — `.turbo-plugin/config.toml` 的 `[db] environments`。可以是一個字串陣列
  （舊寫法，意思不變），也可以每個環境一張 `[[db.environments]]` 表，分別設定 agent 能不能查、能不能直接寫入、
  寫入前要不要確認、哪個是 production。見下方「環境的權限」。字串就是 `<sql_root>` 底下那一層的資料夾名
  （原樣使用，不會再幫你加後綴），數量**不限於三個**，順序是過版路線（從開發端排到正式端）。

  **`dev-db` 取代了 `local-db`。** 新專案跑 `tp-setup` 會寫入 `["dev-db", "test-db", "main-db"]`。
  改這個字是因為在多數 .NET / SQL Server 團隊裡，這個環境指的是**內網的開發資料庫**，不是開發者
  本機——而本機那個概念是真的另外存在的（本機 IIS Express 站台、本機 worktree、本機設定覆蓋層），
  兩者撞在同一個詞上，每次講到 local 都要先確認是哪一個。

  **既有專案不會被動到，判準是「磁碟上有沒有既有的樹」**——不是「跑沒跑過新版 setup」。沒設這個 key
  時，`<sql_root>` 底下已經有 `local-db/` 之類的舊名目錄就沿用舊的那一組（不然舊的整棵樹會變孤兒），
  一個環境目錄都沒有才用 `["dev-db", "test-db", "main-db"]`。`tp-setup` 寫入這個 key 時用的是同一個
  判準，所以**跑不跑 setup 都會得到一樣的落點**。要改名的話有腳本代勞，它連 `.sql` 檔頭裡的環境名
  一起改（那些檔頭是判斷「這份基線來自哪個環境」的唯一線索，只改目錄名等於讓每個檔都在宣稱一件錯的事）:

  ```
  scripts/rename-db-environment.sh local-db dev-db        # Linux / macOS / Git Bash
  scripts/Rename-DbEnvironment.ps1 local-db dev-db        # Windows
  ```

  **預設是 dry run**，只印出會改什麼；確認無誤再加 `--apply` / `-Apply`。目標名稱已經存在時會停下來
  拒絕合併兩個環境。
- **`tp-dbhub`** MCP server（`.mcp.json`）— 經 [DBHub](https://github.com/bytebase/dbhub) 連 SQL Server，讓 agent 能查詢資料庫，
  在設定為可寫的環境也能直接執行寫入。啟動前會檢查「不該寫的資料庫有沒有被設成可寫」，有就不啟動（見「環境的權限」）。
  設定檔的位置由 `scripts/start-dbhub.js` 解析：**工作區根**的 `.turbo-plugin/dbhub.local.toml` 優先；沒有的話往下掃**直屬子資料夾**，剛好一個就用它；
  好幾個就停下來把它們列出來，請你在工作區根放一份指明要用哪個。找不到時**乾淨結束並說明原因**（exit 0，不會讓 MCP server 看起來像掛掉）。
  這一層存在的理由：`${CLAUDE_PROJECT_DIR}` 是 session 開啟的那一層，在「並排放著多個專案」的工作區永遠不會是任何一個專案。
- **SessionStart advisory hook** — 兩種情況出聲：本機沒有 Node.js（`tp-dbhub` 必然起不來），或在 peer worktree 缺 `dbhub.local.toml`。
  advisory（不 block session），專案未使用 db 時 no-op。

## 環境的權限

每個環境一張表，寫在 `.turbo-plugin/config.toml` 的 `db` 標記區塊裡（取代 `environments = [...]` 那一行，兩種不要並存）：

```toml
[[db.environments]]
name = "dev-db"
access = "write"
sources = ["AppDb_dev"]
confirm = true

[[db.environments]]
name = "test-db"

[[db.environments]]
name = "main-db"
access = "read"
sources = ["AppDb_main"]
production = true
```

| 欄位 | 意思 | 沒寫時 |
|---|---|---|
| `name` | `<sql_root>` 底下的資料夾名 | 必填 |
| `access` | `none`：連不到，agent 會請你在該環境代跑查詢；`read`：agent 可以用 `tp-dbhub` 查，改資料一律產出 `.sql` 由你執行；`write`：agent 可以用 `tp-dbhub` 直接執行寫入 | `none` |
| `sources` | 這個環境在 `dbhub.local.toml` 的 `[[sources]]` id，可多個。`access` 不是 `none` 時必填 | 空 |
| `production` | `true` 表示 production，套用最嚴的守門，而且不能是 `write` | `false` |
| `confirm` | `write` 環境執行前要不要先列出 SQL 等你確認 | `true` |

- **預設最保守**：沒寫 `access` 就是連不到；沒寫 `confirm` 就是每次先問。
- **`confirm` 是 agent 照 skill 遵守的規則，啟動器擋不了**（它只檢查值是不是 `true` / `false`）。真正擋住寫入的是 `access` 與下面的 `readonly`；不希望 agent 有機會直接寫，就不要設 `write`。
- **哪個是 production 要明寫。** 新格式裡沒有任何環境標 `production = true` 時，`tp-db-management` 會停下來請你標，
  不會從名字或位置猜。字串陣列的舊寫法維持原本的規則：第一個可查、最後一個是 production、哪裡都不直接寫。
- **寫入要兩把鑰匙**：這裡 `access = "write"`，而且 `dbhub.local.toml` 裡該 source 的 `execute_sql` 設成
  `readonly = false`。反過來，**不屬於 `write` 環境的 source，`execute_sql` 一定要有 `readonly = true`**
  （dbhub 對沒寫 `readonly` 的 `execute_sql` 預設是可寫），其他工具也要唯讀，否則 `tp-dbhub` 直接不啟動，
  並在 `/mcp` 的記錄裡列出要改哪裡。這個檢查只讀這兩個檔，與 agent 怎麼想無關。
- **改了 `dbhub.local.toml` 要重連 `tp-dbhub`**（`/mcp`）才生效。啟動器把檢查過的設定複製到 plugin 自己的資料夾
  （`${CLAUDE_PLUGIN_DATA}/configs/`）再交給 dbhub，因為 dbhub 會在設定檔變動時自動重新載入——不這樣做的話，
  執行中改檔就能繞過檢查。
  - 這份複本裡有連線字串與密碼，和原檔一樣要當機密看待。Linux / macOS 上只有你能讀（0600）；Windows 上沿用
    資料夾本身的權限（預設在你的使用者資料夾底下）。設定每改一次會多一份複本，舊的不會自動刪，不放心可以直接
    刪掉 `configs/` 整個資料夾，下次連線會重建。
  - 設定裡若寫了相對路徑（例如 SQLite 檔案或 SSH 金鑰），請改成絕對路徑：複本不在原本的資料夾，相對路徑會對不到。
- **看不懂的設定就不啟動。** 同一個 source 同時列在 `write` 環境與其他環境、`write` 環境列了 `dbhub.local.toml`
  沒有的 source id、source 沒有 `id`、整份檔案找不到 `[[sources]]`、或出現啟動器讀不懂的寫法（加引號的 key、
  多行字串等），都會停下來並說明是哪一行。

## 前置需求

**只需要 Node.js（含 npm）。** `tp-dbhub` 以 `node scripts/start-dbhub.js` 啟動，它解析出設定檔位置後
跑釘死版本的 `@bytebase/dbhub`——**不需要 Docker，也不掛載任何路徑**。

**dbhub 裝在 plugin 自己的資料夾，不走 npx。** 每個版本第一次啟動時，啟動器用 npm 把它裝進
`${CLAUDE_PLUGIN_DATA}/dbhub/<版本>-mssql-<mssql 版本>/`，之後直接 `node` 執行，不再經過 npm。

**只裝 SQL Server 的驅動**（issue #207）。dbhub 把它支援的每一種資料庫驅動都列成可選相依，照預設會
全部裝進來，而且啟動時每一個都要載入；本 plugin 只連 SQL Server，所以安裝時排除可選相依、只補回釘死
版本的 `mssql`。啟動時要讀的檔案約少四分之一（`mssql` 本身就帶著體積最大的 `@azure/identity`，
所以不是全部）。之前裝過完整版的機器，或 `mssql` 的釘選版本變了，都會在下次啟動時重裝一次，舊的那份會被刪掉。

> **為什麼不用 npx**（issue #200）：新版本第一次啟動要下載安裝，實測將近一分鐘，比 Claude Code 等 MCP
> server 回應的時間還長，安裝因此被中斷。npx 被打斷時會在 npm 快取留下只有 `node_modules/`、沒有
> `package.json` 的目錄，之後每次啟動都讀那個 `package.json` 失敗，**永遠**是 `CONNECTION_CLOSED`，
> 直到有人手動刪掉它；而那個目錄名稱是 npm 內部算的，啟動器沒辦法替你修。
>
> 現在的做法：
> - 安裝在**背景**進行，啟動器被 Claude Code 結束也不會中斷，所以第一次連線就算逾時，裝完之後在
>   `/mcp` 重連一次就好。
> - 先裝到暫存資料夾，**確定裝完**才整個改名成正式位置，所以不會有「裝一半卻被當成裝好」的狀態。
>   裝失敗就什麼都不留，重連會重新裝。
> - 兩個 session 同時啟動只會下載一次，另一個等它裝完；等到一半負責安裝的那個 session 被關掉，
>   等待的這個會接手自己裝。
> - 新版本裝好後，同一個資料夾裡**其他版本**的 dbhub 會被刪掉（每版約兩百多個套件，不清會越積越多）。
> - 沒有 `CLAUDE_PLUGIN_DATA` 時（Codex、Grok Build，或手動跑啟動器），改裝在使用者資料夾底下的快取位置
>   `turbo-plugin-multi-environment-db-<使用者名稱>/`（Windows：`%LOCALAPPDATA%`；其他平台：`$XDG_CACHE_HOME`
>   或 `~/.cache`）。不用系統暫存資料夾，是因為 agent 與終端機看到的暫存位置可能不同，從終端機預先裝好的
>   那份 agent 會找不到。在 Linux / macOS 上這個資料夾必須是自己的、
>   而且別的使用者不能寫入，否則啟動器拒絕使用（避免共用主機上別人先放好一份假的 dbhub 讓你執行）。
> - 安裝記錄在 `${CLAUDE_PLUGIN_DATA}/dbhub/<版本>-mssql-<mssql 版本>.install.log`；安裝失敗時，啟動器會把最後幾行印到
>   stderr（手動跑 `node <plugin>/scripts/start-dbhub.js <工作區> < /dev/null` 就看得到）。
>
> 升到這版之前被 npx 弄壞的那個 `_npx` 快取目錄已經用不到，可以不管它。

> **為什麼是 node，而且為什麼只有這一支腳本是 `.js`**
>
> plugin 的 `.mcp.json` 只吃字面的 `command`，**沒有平台條件式**；而且 Claude Code 是**直接 spawn**
> 它，不像 hook 那樣走 Claude Code 自己的 shell。差別在 Windows 上是致命的：
>
> | PATH 上的名字 | 實際是什麼 |
> |---|---|
> | `bash` | `C:\WINDOWS\system32\bash.exe` = **WSL 轉接器**，沒裝 distro 就 `execvpe(/bin/bash) failed` |
> | `sh` | **不存在** |
> | `git` | `C:\Program Files\Git\cmd\git.exe`；Git 的 `bash.exe` 在 `bin\`，**不在 PATH 上** |
>
> 所以 `"command": "bash"` 在標準 Git for Windows 機器上一定起不來——即使你天天在用 Git Bash。
> （曾經就這麼出貨過，因為本 plugin 的 hook 用 `bash` 一直是好的；但 hook 和 MCP 的前提不一樣。）
> `node` 是三個平台**同名都在 PATH 上**的唯一選擇。因此這裡是一支 `.js` 而不是慣例的 `.ps1` + `.sh`
> 成對——那條規則的目的是「兩個平台不會漂移」，單一實作更直接達成它，而且兩套測試（Pester + shUnit2）
> 都驅動這同一支腳本，對稱性仍然有人守。
>
> **沒有 Node.js 時會怎樣**：MCP server 在我們的程式碼跑起來之前就死了，`/mcp` 只有一個紅叉，
> 原因埋在 debug log。所以 `tp-setup` 會在設定當下 probe `node --version`，SessionStart hook 也會
> 在「這個專案有用到資料庫但沒有 node」時補講一次。

### dbhub 版本是釘死的

`scripts/start-dbhub.js` 的 `DBHUB_SPEC` 釘死到 patch 版。**故意的**：浮動版本是拿「可能過期」去換
「某天早上無預警壞掉、而且查不出原因」，而只有前者能靠提醒補救。
`.github/workflows/dbhub-version-check.yml` 每月比對 npm registry，落後就開 issue 通知。

**升級步驟**：改 `DBHUB_SPEC`（`DRIVER_SPECS` 裡的 `mssql` 也一併對照新版 dbhub 宣告的版本範圍）→ 跑本 plugin 的測試 → **手動對真實資料庫起一次確認**
（測試斷言的是「會下什麼指令」，不驗 dbhub 自己的行為）。升版後每台機器第一次連線都要重新下載，
可能逾時一次，裝完重連即可（見上面「為什麼不用 npx」）。這只是**升版**那一次的額外逾時；
裝好之後每天開機後第一次啟動也可能逾時，那是另一個原因，見下方「疑難排解」。

## 設定

1. 跑 `/tp-setup`：自動部署 `.turbo-plugin/dbhub.example.toml`（committed 範本）並提示你複製成 `.turbo-plugin/dbhub.local.toml`（gitignored）填入實際連線字串（credentials **永不**自動建立）。

> **範本原本叫 `dbhub.example.local.toml`。** 那個名字違反了「進版控的範本不用 `.local.` 命名」
> 這條規約，也害它被 `.turbo-plugin/**/*.local.*` 擋住、得靠一條 `!*.example.local.*` 放行才活得下來。
> **既有專案不必動**：SessionStart hook 兩個檔名都認，舊名照常運作；`tp-setup` 也**不會**自作主張
> 改名或多塞一份新檔名的範本（那只會讓「該複製哪一份」變成一個沒有答案的問題）。想跟上就自己
> `git mv .turbo-plugin/dbhub.example.local.toml .turbo-plugin/dbhub.example.toml`。
2. 填好之後**重開 session**，`tp-dbhub` 才會連上。

> `.turbo-plugin/` 為四個 turbo-plugin 共用的專案根設定目錄；本 plugin 的 `tp-setup` 先跑共用 base 段建立 concern-neutral 共用檔（用標記區塊),再只寫自己的 db 相關檔,不覆蓋其它 plugin 的區塊。**無 git repo 時照樣完成 setup**:它寫的東西**沒有一樣需要 git**。dbhub 本身跟版控沒有關係(不讀 branch、
不寫 repo,產出本來就 gitignored),而 `tp-db-management` 在這裡**兩半都能用**——唯讀查詢只需要 dbhub
MCP server(正是 setup 設定好的東西),產出 SQL 也照常,只是落點
`<sql_root>/<env>/<slug>/` 的 `<slug>` 會**問你**要用哪個,而不是像在 repo 裡直接拿當前
branch 名。

所以在非 repo 目錄——**多專案工作區的根正是這種形狀,而且正是最需要那份設定的地方**——setup 照常部署
範本、寫 `.gitignore` 與 `CLAUDE.md` 的 `base` 區塊、提示填 `dbhub.local.toml`、跑 node probe。
**唯一跳過的是一項驗證**:範本部署後的 `git check-ignore`(沒有 git 可問)。它**仍然不會** `git init`
(建 git/SVN 環境屬 `turbo-plugin-git-svn`)。

`.gitignore` 與 `CLAUDE.md` 的 `base` 區塊**在非 repo 目錄也會寫**,理由是同一個:兩者都是為了「哪天有人
在這裡 `git init`」(例如合併成 mono repo)而存在——那一刻不一定會來,但來的時候不會先重跑 setup。
`.gitignore` 在那一刻是**唯一**能擋住含 credentials 的 `dbhub.local.toml` 進版控的東西,而且必須已經
就位;`CLAUDE.md` 那句「不得提交僅限本機之物」管的則**不是這個資料夾**,是你在這裡工作時的行為——
非 repo 的資料夾底下照樣可能放著 repo,你在那裡一樣會對它們 commit。

這件事由本 plugin 自己做:建立 credentials 檔的人負責保護它。

## 疑難排解

### 開機後第一次（或防毒更新後）`/mcp` 顯示 `tp-dbhub` 逾時，重連就好

**原因是冷啟動，不是連線或安裝出錯。** dbhub 啟動時要先載入它的模組才會回應 Claude Code；開機後
第一次（以及防毒引擎或病毒碼更新後），這些檔案要從磁碟讀、而且會被即時防護逐一掃描，在 Windows 上
實測可以超過一分鐘。之後同一天再啟動只要幾秒。Claude Code 的 MCP 連線上限預設 **30 秒**，所以超過
就判逾時。

這個失敗是**沉默的**：Claude Code 對被逾時結束的 server 不記 stderr，記錄裡只有
`connection timed out after 30000ms`；而且不重連的話，它會快取這次失敗、過一段時間才自動重試。

處置（由輕到重）：

1. **拉高 Claude Code 的 MCP 連線上限。** 在**使用者層**的 `~/.claude/settings.json` 加：

   ```json
   { "env": { "MCP_TIMEOUT": "120000" } }
   ```

   這是你自己的設定，plugin 不會替你改。改完重開 Claude Code，記錄裡出現
   `Starting connection with timeout of 120000ms` 就是生效了（`settings.json` 的 `env` 就夠，不必設
   OS 環境變數）。**120000 只是起點**：冷啟動時間跟硬碟、防毒設定強相關，請看記錄裡那次連線**實際花了
   多久**，再留一些餘裕決定數字。
2. **多個 source 時設 `lazy = true`。** 不然 dbhub 要在回應前依序連完每一個庫，冷啟動時間再加上
   每個庫的登入時間。說明與代價見 `dbhub.example.toml` 的註解。
3. **能加防毒排除的話**，排除 dbhub 的安裝目錄 `${CLAUDE_PLUGIN_DATA}/dbhub/`。公司管理的機器通常
   不能自己加，那就靠前兩項。

## 安裝

```
/plugin marketplace add <owner>/turbo-plugins-claude
/plugin install turbo-plugin-multi-environment-db@turbo-plugins-claude
```

Codex 與 Grok Build 見下方「在 Codex 與 Grok Build 上使用」。

## 升級

### 從 `turbo-plugin-three-environment-db`（0.7.4 以前的名字）

**專案裡的設定都不用動**：`.turbo-plugin/config.toml`、`dbhub.local.toml`、SQL 目錄、`[db] environments` 字串陣列
照舊可用，意思也跟以前一樣（只查第一個環境、最後一個是 production、哪裡都不直接寫）。只有 plugin 本身要換：

1. 移除舊的：`/plugin uninstall turbo-plugin-three-environment-db@<marketplace>`
2. 安裝新的：`/plugin install turbo-plugin-multi-environment-db@<marketplace>`
3. 專案的 `.claude/settings.json` 若在 `enabledPlugins` 寫了舊名，改成新名。
4. 第一次啟動會重新下載一次 dbhub（plugin 的資料夾換了），可能逾時一次，在 `/mcp` 重連即可。

**唯一可能要改的地方**：`dbhub.local.toml` 裡若有 source 的 `execute_sql` 是 `readonly = false`，或根本沒寫
`execute_sql` 那一段，新版的 `tp-dbhub` 會拒絕啟動。改成 `readonly = true`（範本本來就是這樣），或改用新格式、
把那個環境明寫成 `access = "write"`。

想讓 agent 查更多環境或直接寫入開發庫，再照「環境的權限」改成新格式；不改也完全沒問題。

## 與其它 turbo-plugin 的關係

與 `turbo-plugin-git-svn`、`turbo-plugin-dotnet-framework`、`turbo-plugin-code-comment` 三者正交、各自獨立安裝。只需要哪塊就裝哪塊。

**相依 `turbo-plugin-feedback`**（安裝時自動一起裝上，不必自己裝）：它只有一個 skill `/tp-report-issue`，
用途是把你遇到的 turbo-plugin bug 或沉默失敗整理成 issue 送出，含**送進 public repo 前的消毒規則**。
相依宣告不帶版本約束，理由見 `turbo-plugin-feedback/README.md`。

## 在 Codex 與 Grok Build 上使用

本 plugin 也能裝在 Codex（CLI 與桌面 App）與 Grok Build（原 Cursor）上，包含 `tp-dbhub` MCP server。安裝方式見
repo 根 README 的「用 Codex 安裝」與「用 Grok Build（Cursor）安裝」。skill 的差異寫在
[`assets/agent-compat.md`](assets/agent-compat.md)（與其他 plugin 共用、逐字相同的一份）：

- **呼叫 skill**：Codex 用 `$tp-db-management`（或 `/skills`），Grok Build 與 Claude Code 一樣用 `/`。
- **`tp-dbhub` 怎麼找到專案**：這兩個 agent 都不提供 `${CLAUDE_PROJECT_DIR}`，啟動器改用 MCP server 的工作目錄。
  - **Codex** 不展開 MCP 設定裡的任何 `${…}` 變數，不設工作目錄時會在專案資料夾啟動 server（2026-12-30 Windows
    CLI 與桌面 App 實測）。所以 `mcp/codex.json` 用一小段 `node -e` 程式，到 Codex 的 plugin 快取
    （`$CODEX_HOME/plugins/cache/`，預設 `~/.codex`）找本 plugin 最新版本的 `scripts/start-dbhub.js` 來跑。
    桌面 App 一開啟時另外會在 `~/.codex` 啟動 server 一兩次，那幾次找不到資料庫設定，會安靜結束。
  - **Grok Build** 會展開 `${CLAUDE_PLUGIN_ROOT}`，`mcp/cursor.json` 直接指到啟動器，專案同樣取工作目錄。**待實測。**
- **第一次使用前，先在終端機把 dbhub 裝好**：這兩個 agent 等 MCP server 啟動的時間有限（Codex 桌面 App
  實測 60 秒就放棄），而第一次下載 dbhub 可能更久，在 agent 裡等不到它裝完。在終端機執行一次
  `node <本 plugin>/scripts/start-dbhub.js --install-dbhub`，看到 `tp-dbhub: installed …` 再開 agent。
  Codex 的 `<本 plugin>` 在 `~/.codex/plugins/cache/<市集>/turbo-plugin-multi-environment-db/<版本>/`。
  升級 dbhub 版本後要再做一次。
- **dbhub 裝在使用者資料夾底下的快取位置**：這兩個 agent 不提供 `CLAUDE_PLUGIN_DATA`，所以 dbhub 裝在
  `turbo-plugin-multi-environment-db-<使用者名稱>/`（Windows 在 `%LOCALAPPDATA%` 底下）。之前版本裝在系統暫存資料夾的那份
  不會再用到，可以直接刪掉，不刪也沒關係。
- **沒有 SessionStart 提醒**：缺 Node.js 或 peer worktree 缺 `dbhub.local.toml` 時不會在開對話時提醒，由 `tp-setup` 檢查。
- **寫入確認一律用一般訊息問**，只認你明確選了確認那一項（見 `tp-db-management` 的「寫入」）。
- **`turbo-plugin-feedback` 要另外裝**：這兩個 agent 沒有 plugin 相依機制。
- 兩份 manifest 的版本由 release-please 的 `extra-files` 一起更新；MCP 宣告由 `tests/unit/agent-mcp.test.sh` 守住。

## 測試

自動化測試套件（慣例佈局，CI 自動探索，新增此 plugin 零改 workflow）：

- `tests/Invoke-ScriptTests.ps1`（Windows PowerShell 5.1）/ `tests/invoke-script-tests.sh`（bash）。
- SessionStart hook 行為測試：`tests/unit/scripts/hooks/`（non-git / dbhub 警示 / no-marker 靜默 / 未用 db 的 gate no-op 各情境）。
- 啟動器安裝 dbhub 的測試：`tests/unit/scripts/{Start-DbhubInstall.test.ps1,start-dbhub-install.test.sh}`
  （用 `assets/fake-npm-cli.js` 代替 npm，不下載：首次安裝後啟動 / 第二次不碰 npm / 裝一半的會重裝 /
  失敗時說明原因且不留東西 / 啟動器被砍掉安裝仍會完成 / 死掉的鎖會被接手 / 兩個同時啟動只裝一次 /
  等待中安裝者死掉會接手 / 舊版本會被清掉 / 快取資料夾退路別人可寫就拒絕）。
- 寫入權限檢查與專案路徑退路：`tests/unit/scripts/{Start-Dbhub.test.ps1,start-dbhub.test.sh}`。
- Codex / Grok Build 的 MCP 宣告：`tests/unit/agent-mcp.test.sh`（用假的 Codex plugin 快取跑 `mcp/codex.json` 裡那段啟動程式）。
- 環境改名腳本測試：`tests/unit/scripts/{Rename-DbEnvironment.test.ps1,rename-db-environment.test.sh}`
  （dry run 不動任何東西 / 目錄與檔頭都改到 / 拒絕合併既有目標 / **詞邊界**——把 `test` 改名成
  `test-db` 不會把既有的 `test-db` 變成 `test-db-db`）。

## License

MIT — 見 [LICENSE](LICENSE)。
