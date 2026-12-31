# Turbo Plugins for Claude

Some Claude plugins that handle a .NET Framework Web + git↔SVN bridged dev process.

turbo-plugins-claude 收納三個正交、各自獨立安裝的 plugin。只裝你需要的那塊：
（第四個 `turbo-plugin-feedback` 是共用件，下面每一個都相依它，會自動一起裝上。）

| Plugin | 用途 | 需要 setup? |
|---|---|---|
| **`turbo-plugin-git-svn`** | git↔SVN bridge + 設定入口（setup / pull / push / checkout-svn-branch / svn-log / merge / request-merge / suggest-ignore / commit-msg） | 是（`/tp-setup`） |
| **`turbo-plugin-dotnet-framework`** | .NET Framework Web 本機開發（build / run / stop / publish / cleanup-orphan-iis，IIS Express + MSBuild） | 否（設定用到才建，可自我修復） |
| **`turbo-plugin-multi-environment-db`** | 多環境 DB 輔助（`tp-db-management` skill + `tp-dbhub` MCP server） | 複製 `dbhub.example.toml` → `dbhub.local.toml` 填值 |
| `turbo-plugin-feedback` | 把 turbo-plugin 的問題回報成 issue（`tp-report-issue`，含 public repo 消毒規則）。**不必自己裝**——上面每一個都相依它 | 否（純 skill） |

### 怎麼選

- 只要 git↔SVN 橋接工作流 → 裝 **`turbo-plugin-git-svn`**。
- 還要在本機跑 .NET Framework Web（IIS Express）→ 加裝 **`turbo-plugin-dotnet-framework`**。
- 要用 DBHub 唯讀檢視多環境 DB + SQL 標準化 → 加裝 **`turbo-plugin-multi-environment-db`**。
- **好幾個專案要讓 agent 一起處理** → 把它們**合併成一個 mono repo**（`repo/proj-1` + `repo/proj-2` + …），再照上面挑 plugin 即可。見下方「多個專案：請用 mono repo」。
- **遇到 plugin 本身的問題** → 不必做任何事：每個 plugin 都相依 `turbo-plugin-feedback`，它的 `tp-report-issue` 會主動把問題整理成 issue（送出前會先讓你過目）。

> `.turbo-plugin/` 設定目錄由各 plugin 共用。`turbo-plugin-git-svn` 的 `/tp-setup` 會建立它；只裝 dotnet plugin 時不必先做任何事——需要寫設定的一方會自己把目錄、檔案與自己的區塊建起來。

### 多個專案：請用 mono repo

好幾個專案要讓 agent 同時處理時，**建議把它們合併成一個 mono repo**，而不是在一個資料夾底下並排放多個獨立 repo。
合併之後就是一般的單一 repo：上面每個 plugin 照常使用（git↔SVN 橋接走 `turbo-plugin-git-svn`），隔離工作副本
（worktree）、分支與基準點也都回到 Claude Code 內建、一般 git 的語意，不需要任何自訂 hook。

這個 marketplace 曾經提供 `turbo-plugin-multi-repo-workspace` 支撐「並排多個 repo」的形狀，現已移除。
原因是 Claude Code 的隔離工作副本要靠自訂 `WorktreeCreate` hook 才能涵蓋多個 repo，而那個介面沒有留下需要的
入口：無法指定這次只動哪幾個專案、無法指定新分支的基準點，而且一旦宣告就會接管**所有** repo 的副本建立
（完整理由見 issue #120）。實際使用 mono repo 結構則運作正常。

> 已經裝了 `turbo-plugin-multi-repo-workspace` 的話，用 `/plugin` → `Installed` 把它解除安裝；
> 往後不會再有更新。工作區根那份由它注入的 `CLAUDE.md` 區塊可以直接刪掉。

### 已停用：`turbo-plugin-code-comment` 與 `turbo-plugin-knowledge-placement`

這兩個 plugin 已經停用並從 marketplace 移除，往後不會再有更新（issue #235、#236）。註解寫法、規則與文件該放哪裡
這類**非功能性的慣例**，跟各專案自己的習慣綁得很緊，交給各專案用自己的 skill、`CLAUDE.md`／`AGENTS.md` 或其他
機制處理，這個 marketplace 不再提供。

**已經裝了的話，照自己用的 agent 移除：**

- **Claude Code**：`/plugin` → `Installed`，把兩個 plugin 解除安裝。專案 `.claude/settings.json` 的
  `enabledPlugins` 若有 `turbo-plugin-code-comment@…`、`turbo-plugin-knowledge-placement@…`，一起刪掉。
- **Codex**：
  ```
  codex plugin remove turbo-plugin-code-comment@turbo-plugins-claude
  codex plugin remove turbo-plugin-knowledge-placement@turbo-plugins-claude
  ```
- **Grok Build（Cursor）**：用「匯入 GitHub 儲存庫」裝的，在「自訂 → 市集」的 Turbo Plugins 區塊把兩個 plugin
  斷開；用本機資料夾裝的，刪掉 `~/.cursor/plugins/local/` 底下的 `turbo-plugin-code-comment` 與
  `turbo-plugin-knowledge-placement` 資料夾，再執行 **Developer: Reload Window**。

**清掉 knowledge-placement 寫進專案的區塊**：跑過 `/tp-knowledge-placement-setup` 的專案，`CLAUDE.md`（在 Codex
或 Grok Build 上跑過的話還有 `AGENTS.md`）裡會有一段從 `<!-- turbo-plugin:begin knowledge-placement -->`
到 `<!-- turbo-plugin:end knowledge-placement -->` 的區塊。移除 plugin 不會動到它，留著也不會出錯，只是內容不會
再更新。不想要的話，連同這兩行標記整段刪掉即可，標記外你自己寫的內容不受影響。其他 plugin 的標記區塊
（例如 `tp-setup` 的 base 區塊）名稱不同，不要一起刪。code-comment 沒有寫入任何專案檔案，不用清理。

**還想繼續用**：把最後一版的 skill 資料夾複製到自己的專案，當成專案自己的 skill 維護。
最後一版在 tag `turbo-plugin-code-comment--v0.1.1`（`plugins/turbo-plugin-code-comment/skills/` 底下的
`tp-csharp-comment`、`tp-js-comment`）與 `turbo-plugin-knowledge-placement--v0.2.1`
（`plugins/turbo-plugin-knowledge-placement/skills/` 底下的 `tp-knowledge-placement-setup`、`tp-export-handover`）。
例如：

```
git clone --branch turbo-plugin-code-comment--v0.1.1 --depth 1 https://github.com/Bryant-Tang/turbo-plugins-claude turbo-plugins-last-code-comment
```

再把需要的 skill 資料夾整個複製到專案的 skill 目錄：Claude Code 是 `.claude/skills/`，Codex 是 `.agents/skills/`，
Grok Build 是 `.cursor/skills/`。這兩版是照 Claude Code 寫的：在 Codex 或 Grok Build 上用
`tp-knowledge-placement-setup` 時，要自己把寫入的目標從 `CLAUDE.md` 改成 `AGENTS.md`。

### 這個 marketplace 不做什麼

這裡收的都是「**被綁在特定環境裡**」才會遇到的具體問題：只能用 SVN、只能用 .NET Framework。這些東西換個團隊就未必用得上，但在用得上的地方，細節（PowerShell 5.1 相容、CP950 中文檔名、IIS Express 的設定檔）沒人幫你處理。

**通用的開發流程不在範圍內**，例如：

- 需求討論、逐條轉成 spec、蒐集佐證
- 規劃與實作的流程編排（plan / implement 類的 skill）
- 程式碼審查、commit 訊息以外的一般性工作流
- 註解寫法、規則與文件放哪裡這類非功能性的慣例（各專案自己決定，見上方「已停用」）

理由是這些跟技術棧無關，而且已經有成熟的開源 plugin 在做。**在這裡重做一份，只會做出一個比較差的版本，還要自己維護。** 需要的話另外裝一個就好——各 plugin 之間不會互相干擾。

> 這條界線先前只存在於口頭，結果同樣的提案被重新提出過兩次（issue #22、#23，均以 `not planned` 關閉）。寫在這裡是為了讓期待一開始就對齊。

## 安裝

1. 加入 marketplace
    - 在 Claude Code 聊天視窗使用 `/plugin`
      1. 選擇 `Marketplaces` → `+ Add Marketplace`
      1. 輸入 `https://github.com/Bryant-Tang/turbo-plugins-claude.git`
    - 或手動編輯 `.claude/settings.json`
      ```json
      "extraKnownMarketplaces": {
        "turbo-plugins-claude": {
          "source": {
            "source": "git",
            "url": "https://github.com/Bryant-Tang/turbo-plugins-claude.git"
          }
        }
      }
      ```
2. 安裝需要的 plugin（在 `/plugin` 內搜尋下列名稱，選擇 scope 後安裝；或在 `enabledPlugins` 加對應條目）
      ```json
      "enabledPlugins": {
        "turbo-plugin-git-svn@turbo-plugins-claude": true,
        "turbo-plugin-dotnet-framework@turbo-plugins-claude": true,
        "turbo-plugin-multi-environment-db@turbo-plugins-claude": true
      }
      ```
      `turbo-plugin-feedback` **不用列**——上面每一個都相依它，安裝時會自動帶上並一起啟用。
3. 若裝了 `turbo-plugin-git-svn`，在專案目錄啟動 Claude session 後執行 `/tp-setup` 完成 bootstrap。

### 用 Codex 安裝

所有 plugin 都支援 Codex（CLI 與桌面 App；Codex 的 VS Code 擴充套件不支援 plugin），`turbo-plugin-multi-environment-db` 的 `tp-dbhub` MCP server 也包含在內。

```
codex plugin marketplace add Bryant-Tang/turbo-plugins-claude
codex plugin add turbo-plugin-git-svn@turbo-plugins-claude
codex plugin add turbo-plugin-dotnet-framework@turbo-plugins-claude
codex plugin add turbo-plugin-multi-environment-db@turbo-plugins-claude
codex plugin add turbo-plugin-feedback@turbo-plugins-claude
```

只裝需要的那幾行即可。**`turbo-plugin-feedback` 要自己裝**：Codex 沒有 plugin 相依機制，不會像 Claude Code 那樣自動帶上。

### 用 Grok Build（Cursor）安裝

支援的 plugin 同 Codex。**`turbo-plugin-feedback` 要自己裝**：Grok Build 沒有 plugin 相依機制。

**從 GitHub 匯入（建議，免費方案可用）**：左側「自訂」→「新增市集」→「匯入 GitHub 儲存庫」，貼上
`https://github.com/Bryant-Tang/turbo-plugins-claude`，在出現的「Turbo Plugins」區塊裡連接要用的 plugin。
匯入只讀 `main`，貼分支網址也一樣；清單來自 repo 根的 `.cursor-plugin/marketplace.json`，只列有支援 Grok Build 的 plugin。

**個人本機安裝**：不需要團隊方案，把要用的 plugin 資料夾放進 `~/.cursor/plugins/local/`，再執行
**Developer: Reload Window** 或重開 Grok Build。下面以 `turbo-plugin-git-svn` 為例，其他 plugin 把資料夾名稱換掉即可。Windows（PowerShell）：

```
git clone https://github.com/Bryant-Tang/turbo-plugins-claude "$env:USERPROFILE\turbo-plugins-claude"
New-Item -ItemType Directory "$env:USERPROFILE\.cursor\plugins\local" -Force | Out-Null
Copy-Item -Recurse "$env:USERPROFILE\turbo-plugins-claude\plugins\turbo-plugin-git-svn" "$env:USERPROFILE\.cursor\plugins\local\"
```

macOS / Linux：

```
git clone https://github.com/Bryant-Tang/turbo-plugins-claude ~/turbo-plugins-claude
mkdir -p ~/.cursor/plugins/local
cp -R ~/turbo-plugins-claude/plugins/turbo-plugin-git-svn ~/.cursor/plugins/local/
```

更新時在 clone 下來的資料夾 `git pull`，刪掉 `~/.cursor/plugins/local/<plugin 資料夾>` 再複製一次。
與 Claude Code 的差異見各 plugin README 的「在 Codex 與 Grok Build 上使用」（git-svn 是「在 Cursor 上使用」）。

## 更新

1. 在 Claude Code 聊天視窗使用 `/plugin`
1. 選擇 `Marketplaces` → `turbo-plugins-claude` → `Update marketplace`
1. 選擇 `Installed`，對要更新的 plugin 選 `Update now`

> plugin 更新依**版本號**（非 git commit）。每個 plugin 各自獨立版本化。

## 發版（維護者）

版本由 [release-please](https://github.com/googleapis/release-please) 依 conventional commit 自動管理，**不要手改 `plugin.json` 的 `version`，也不要手寫 CHANGELOG 的發版區段**。

- merge 進 `main` 後，所有「有可發版變更」的 plugin 會被收進**一個** Release PR（各 plugin 版本仍獨立計算，只是共用一條 release 分支——分開開的話 `.release-please-manifest.json` 那幾行相鄰的版本號會讓任兩個 PR 互相衝突）
- 因此 **merge 進 `main` 就等於打算發版**；想壓著某個變更先不發，就先不要 merge 它的 feature PR
- merge 那個 Release PR 才發版：自動打 tag（`<plugin>--v<version>`，**兩個減號**）並建立 GitHub Release
- **merge 功能 PR 時不要 squash**：CHANGELOG 的每一條來自個別 commit 的標題，squash 會把它們壓成一條

> **PR 標題不要用 `fix:` / `feat:` 前綴**，用 `chore:` 或不加。GitHub 會把 PR 標題放進 merge commit 的
> body，release-please 讀到後會多生一條沒有 scope 的假條目，且**每個該次 merge 動到的 plugin 都會收到
> 一份**。這件事沒有設定層的解（GitHub 的三種 merge commit 組合都會被解析到，release-please 也沒有排除
> merge commit 的選項）——原委與已查證過的死路寫在 `CLAUDE.md` 的 Versioning Rules。
