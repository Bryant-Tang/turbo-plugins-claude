# turbo-plugin-dotnet-framework

.NET Framework Web 本機開發雜務 plugin（IIS Express + MSBuild）。turbo-plugins-claude marketplace 的獨立 plugin。

env-free 設計，集中設定於專案根的 `.turbo-plugin/`（與其它 turbo-plugin 共用）。

## Skills

> **沒有 setup 指令**——需要什麼就在用到的時候才建,跟 Visual Studio 一樣(VS 的 `applicationhost.config`
> 也是第一次執行專案時才出現,不是裝好 VS 就有)。`applicationhost.config` 由第一次 `/tp-run` 依 csproj 產生;
> 設定檔與其中的區塊由「要寫它的那一方」自己建。詳見〈設定〉。

- **`tp-build-dotnet-framework`** — 用 MSBuild 建置 .NET Framework Web 專案(csproj 或整個 `.sln`)。
- **`tp-run-dotnet-framework`** — 以 IIS Express 啟動某個 csproj 的站台。
- **`tp-stop-dotnet-framework`** — 停止某個 csproj 對應的 IIS Express 站台。
- **`tp-publish-dotnet-framework-web`** — 發佈某個 csproj,並以固定模板輸出終端可點擊的路徑。
- **`tp-cleanup-orphan-iis`** — 清理孤兒 IIS Express 程序 / 站台。

### 行為模型:給 agent 用的 VS 2022

build / run / stop / publish 設計成「給 agent 用的 VS 2022」:**由 agent 判斷**要操作哪個 csproj / `.sln`
與 configuration / platform / pubxml(看 context、查記憶、不確定就問),把明確參數傳給變薄的執行器。執行器
**對齊 VS**——agent 沒指定的 configuration / platform 一律省略,交 MSBuild / `.sln` / `Directory.Build.props`
/ pubxml 自行解析(不再硬帶 Debug / Release)。每次執行用固定模板回報 **agent 傳入值 + 執行器解析後的實際
target**(糾錯閘:讓你確認操作的是不是對的專案);選擇若與記憶不同,會問你要不要存回專案記憶。

- **目標**:build 預設整個 `.sln`(大改)或單一 csproj(小改、agent 判斷);run / stop / publish 只接受 csproj。
- **記憶(VS `.suo` 類比)**:走既有兩層設定查找,每個操作各自的 key——`[build].project`(可為 `.sln`)、
  `[run].project`(無值時 fallback `[build].project`)、`[publish].project` / `[publish].default_pubxml`。
  執行後若與記憶不同,`AskUserQuestion` 問存 committed(`config.toml`)/ 存 local(`config.local.toml`)/
  撤回省略 / 不存。stop 只回報、不存回。

## 設定

- 需 Windows + IIS Express + MSBuild。MSBuild 來自 **Visual Studio 2017/2019/2022/2026 任一版本,或只裝
  「Build Tools for Visual Studio」**(沒有 IDE 也可以,CI 機器就是這樣)。
  - 自動探測先問 Visual Studio 自己的查詢工具 `vswhere`,所以新版 VS 換了安裝資料夾也找得到(VS 2026 的
    資料夾叫 `18`、不叫 `2026`)。同一台機器有多個 MSBuild 時,優先選帶有 Web 專案建置檔
    (`Microsoft.WebApplication.targets`)的那一個——像 SSMS 自帶的 MSBuild 沒有它,建 web 專案會在
    `MSB4019` 失敗。沒有 `vswhere` 的機器改查固定的安裝路徑清單。
- **不需要先跑任何設定指令。** 各項設定都是用到才建、且都能自我修復:
  - `.turbo-plugin/applicationhost.config` — 第一次 `/tp-run` 時,**以 IIS Express 自帶的
    `AppServer\applicationhost.config` 為底**、加上依 csproj 的 `<IISUrl>` / `<IISExpressSSLPort>` /
    `<IISExpressUseClassicPipelineMode>` 合成的站台產生(站台名 = 專案名、physicalPath 是佔位符,
    所以這個檔可以進版控、跨同事跨 worktree 共用)。同一份檔案可以放多個 web 專案的站台。
    - 它會有一千行左右——那是 IIS Express 真正需要的內容(`<configSections>` 宣告 +
      `<system.webServer>` 的模組表),少了就直接拒絕載入。Visual Studio 的
      `.vs/<sln>/config/applicationhost.config` 也是同樣的量級。裡面沒有機器專屬絕對路徑,
      只有 `%IIS_BIN%` 這類由 IIS Express 自行展開的變數。
    - 如果既有的那份是舊版產生的、IIS Express 載不進去,下次執行會自動重建並保留站台設定。
  - `.turbo-plugin/config.toml` 的 dotnet 區塊 — 由記憶存回在寫入時自己建立(含標記區塊與 section)。
    `[iis] enabled` 未設定即視為啟用;要停用 IIS 相關 skill 才需要手動寫 `enabled = false`。
  - MSBuild / IIS Express 路徑寫在 `.turbo-plugin/config.local.toml` 的 `[tools]`(gitignored、機器專屬),
    **只在自動探測失敗時才需要**;skill 會自己探測(見上),找不到才 throw 並引導你手動填。
- **不強制 git repo**:專案識別(IIS Express 站台名的後綴)優先用 `git --git-common-dir` 算——那是 repo
  裡所有 worktree 共用的根,所以同一個專案在不同 worktree 下拿到同一個身分。**不在 git work tree 內時
  改用專案資料夾自己的絕對路徑**,一樣穩定,只是失去跨 worktree 共用(沒有 worktree 的資料夾本來也用不到)。
  所以沒有版控的專案 build / run / stop / publish 都能用。
  要建 git + SVN 環境請裝 `turbo-plugin-git-svn` 跑它的 `/tp-setup`(那些動作會碰外部伺服器,不能 lazy)。
- **前端打包**(可選):在 `.turbo-plugin/config.toml` 的 `[frontend]` 設 `dir` / `install_command` /
  `build_command`(可選 `node_version`),build 與 publish 成功後會在該目錄跑安裝與打包。**沒設定也不會
  默默跳過**——skill 偵測到專案裡有 `package.json` 就會主動問要不要設定,而結果模板一律回報
  `Frontend: 已執行 (<dir>)` 或 `Frontend: 未設定`。確定不需要前端打包就寫 `enabled = false`,
  之後不再詢問。首次執行(或指令改過)會要求確認實際要跑的指令,核准記在**主 worktree** 的
  `.turbo-plugin/pack-content-trust.local.toml`——被 hash 的指令都來自進版控的 `config.toml`,
  同一個 repo 的每個 worktree 一定算出同一個值,所以新開 worktree 不會再問你一次同樣的指令。
- **一個 repo 裡有多個 Web 專案時,`[frontend]` 以專案路徑分組**:

  ```toml
  [frontend."src/proj-1/Proj1.Web"]     # 只有目標是 proj-1 時才套用
  dir = "src/proj-1/Proj1.Web/frontend"
  install_command = "yarn install --frozen-lockfile"
  build_command = "yarn build"
  node_version = ">=16.0.0"

  [frontend."src/proj-2/Proj2.Web"]
  enabled = false                        # 這個專案不需要前端打包
  ```

  鍵可以寫專案目錄或 `.csproj` 本身。**只要出現任何一組帶鍵的,不帶鍵的 `[frontend]` 就不再是萬用組**
  ——沒有對應分組的專案不打包,而且結果模板會說「有分組但沒有一組對應這個專案」(那跟「這個 repo
  沒有前端」是兩回事)。信任核准也**每組各一份**:核准 proj-1 的指令不會順帶授權 proj-2 的。

  仍然只有一組不帶鍵的 `[frontend]` 時行為完全不變,但如果它的 `dir` 不在這次目標專案底下,模板會
  明講並建議改成分組——那一格原本是完全沉默的:打包指令在**別的**專案目錄下跑,兩個指令都成功,
  模板照樣寫「已執行」。
- **`[build]` 與 `[publish]` 用同一套分組語法**(各子專案的建置 / 發佈參數本來就不同):

  ```toml
  [build]
  configuration = "Release"              # 整個 repo 共用,只寫一次

  [build."proj-1"]
  platform = "x64"                       # 只有 proj-1 需要(相依 x64-only 的原生組件)

  [publish]
  configuration = "Release"

  [publish."proj-1/src/Web"]
  default_pubxml = "proj-1/src/Web/Properties/PublishProfiles/Prod.pubxml"

  [publish."proj-2/src/Web"]
  default_pubxml = "proj-2/src/Web/Properties/PublishProfiles/Prod.pubxml"
  ```

  三個區塊的分組規則一致,只有三條要記:

  1. **鍵可以寫專案目錄或專案檔本身,但只算剛好那一層**。`[build."proj-1"]` 套用到
     `proj-1/App.sln` 與 `proj-1/App.csproj`,**不套用**到 `proj-1/src/Web/Web.csproj`——那個要另外
     寫 `[build."proj-1/src/Web"]`。兩組同時指向同一個專案會直接報錯,不會替你挑一組。
  2. **`[build]` / `[publish]` 是逐項覆蓋**:不帶鍵的那組是共用底層,分組裡只寫要改的項目,沒寫的
     沿用共用值(所以上面的 `configuration` 寫一次就好)。
     ⚠️ **`[frontend]` 不是這樣**——它的 `dir` 只從對應到的那一組讀,不會沿用共用組,否則就會拿別的
     專案的前端目錄來打包。
  3. **只要出現任何一組帶鍵的,就沒有預設目標了**:`/tp-build`、`/tp-publish` 必須明講是哪個子專案,
     否則會停下來把有哪幾組列給你。這時不帶鍵的 `[build] project` / `[publish] project` **不會**被
     當成預設值(那等於把「忘了講」變成「安靜地動了主專案」)。

  結果模板多一行 `設定分組:`,說明這次用了哪一組、或「有分組但沒有一組對應這個專案」(後者仍然會用
  共用設定建置成功,所以不講的話看不出來)。沒有任何分組的 repo 不會多這一行,行為也完全不變。

  **分組鍵以專案根解析,所以 build / publish 會拒絕「目標在另一個 git worktree」的組合**:當下目錄是
  主 worktree、`--project` 卻指到 `.claude/worktrees/<name>/` 底下(或反過來)時,分組永遠對不到、
  讀到的還是另一條分支的 `config.toml`,以前會靜默落回共用值。現在直接報錯並寫出該用的 worktree 根,
  請用 `--repo-root` 指它(明確傳了 `--repo-root` 也一樣拒跑,不會被目標路徑改寫)。目標不在任何
  git worktree 裡、或專案根只是 repo 的子資料夾時不拒跑,但目標在專案根之外而設定有分組時,
  `設定分組:` 那行會升級成警告。run / stop 不受影響(它們本來就跨 worktree 運作)。判準見
  `assets/repo-target.md`。

  **`platform` 的 `Any CPU` / `AnyCPU` 不必分兩組寫**:MSBuild 對 `.sln` 只收 `Any CPU`(有空格)、對
  csproj 只收 `AnyCPU`(無空格),所以同一個值以前必然讓其中一種 target 失敗。build / publish 組
  `/p:Platform` 前會**只針對這一對**依 target 類型換成對的寫法(pubxml `<LastUsedPlatform>` 讀到的
  `Any CPU` 也一樣),有轉換時 stdout 與 build 結果模板會印出「platform 'Any CPU' 已依 .csproj 轉為
  'AnyCPU'」;`x64`、`x86`、`Mixed Platforms` 等其它名稱一律原樣傳。

  **`[run]` 目前不支援分組**,只有 `[frontend]` / `[build]` / `[publish]` 三個區塊有。寫成
  `[run."proj-1"]` 的話,底下的 `configuration` / `arguments` / `working_directory` **不會**生效
  (仍然讀不帶鍵的 `[run]`);而因為 run 在沒設定 `[run] project` 時會退回讀 `[build] project`,
  一旦 `[build]` 有分組,run 也一樣會要求你明講是哪個子專案。
- **哪些檔案不該進版控**(`bin/` / `obj/` / `.vs/` / 本機設定 …)由 `turbo-plugin-git-svn` 的
  `/tp-suggest-ignore` 判斷,本 plugin 不寫死清單。唯一的例外是 `*.local.*`:記憶存回在寫
  `config.local.toml` 之前會先確保 `.gitignore` 擋住它(誰寫這種檔誰負責)。

## 安裝

```
/plugin marketplace add <owner>/turbo-plugins-claude
/plugin install turbo-plugin-dotnet-framework@turbo-plugins-claude
```

## 與其它 turbo-plugin 的關係

與 `turbo-plugin-git-svn`、`turbo-plugin-multi-environment-db`、`turbo-plugin-code-comment` 三者正交、各自獨立安裝。只需要哪塊就裝哪塊。

**相依 `turbo-plugin-feedback`**（安裝時自動一起裝上，不必自己裝）：它只有一個 skill `/tp-report-issue`，
用途是把你遇到的 turbo-plugin bug 或沉默失敗整理成 issue 送出，含**送進 public repo 前的消毒規則**。
相依宣告不帶版本約束，理由見 `turbo-plugin-feedback/README.md`。

## 在 Codex 與 Grok Build 上使用

本 plugin 也能裝在 Codex（CLI 與桌面 App）與 Grok Build（原 Cursor，個人本機安裝）上。安裝方式見 repo 根 README 的「用 Codex 安裝」與「用 Grok Build（Cursor）安裝」。
腳本與行為相同，差別只在 agent 這一層，細節寫在 [`assets/agent-compat.md`](assets/agent-compat.md)（與 feedback、knowledge-placement 共用、逐字相同的一份）：

- **呼叫 skill**：Codex 用 `$tp-build-dotnet-framework`（或 `/skills`），Grok Build 與 Claude Code 一樣用 `/`。
- **安裝路徑從 SKILL.md 的路徑推出**：`${CLAUDE_PLUGIN_ROOT}` 在這兩個 agent 上不會被替換。沒有 hook。
- **Windows 一律用 PowerShell 跑 `.ps1`**：本 plugin 的 `.sh` 本來就只是轉呼叫 `.ps1`，而 Codex 的 Windows sandbox
  讓 Git Bash 起不來。
- **所有腳本都要在 sandbox 外執行**：build / publish 要連網還原套件、寫使用者資料夾的套件快取與專案外的發佈目錄，
  run / stop / cleanup 要啟動或停掉 IIS Express 與主控台程式。各 SKILL 的「執行路由」寫了是哪些動作。
  權限核准不取代 SKILL 的確認（TRUST_REQUIRED、要清掉哪些 IIS 程序、要不要 commit `applicationhost.config`）。
- **`turbo-plugin-feedback` 要另外裝**：這兩個 agent 沒有 plugin 相依機制。
- **待實測**：IIS Express 是常駐程式；Codex / Grok Build 在指令結束後會不會連它一起收掉，還沒在真機上確認過。
- 這兩份 manifest 的版本由 release-please 的 `extra-files` 一起更新；接線由 `tools/tests/unit/agent-marketplaces.test.sh`
  與 `tools/verify-core-identical.sh` 守住。

## 測試

自動化測試套件（慣例佈局，CI 自動探索，新增此 plugin 零改 workflow）：

- `tests/Invoke-ScriptTests.ps1`（Windows PowerShell 5.1）/ `tests/invoke-script-tests.sh`（bash）。
- 各腳本與 `lib` helper（IisHelpers / ApplicationHostHelpers / Common 的 dotnet concern）的行為測試；缺 MSBuild / IIS 的 runner 上對應測試自我 SKIP（CI 視為綠）。

## License

MIT — 見 [LICENSE](LICENSE)。
