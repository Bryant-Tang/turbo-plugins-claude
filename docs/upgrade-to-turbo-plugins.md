# 從 turbo-plugins-claude 升級到 turbo-plugins

repo 從 `Bryant-Tang/turbo-plugins-claude` 改名為 `Bryant-Tang/turbo-plugins`，marketplace 名稱也從
`turbo-plugins-claude` 改成 `turbo-plugins`。同一批改動裡，`turbo-plugin-three-environment-db` 改名為
`turbo-plugin-multi-environment-db`，所有 plugin 也在這一版一起升到 1.0.0。

**舊的安裝不會自己變成新的**：Claude Code 與 Codex 都用 marketplace 名稱識別安裝，名稱一改，舊名稱底下的
安裝就收不到更新了。每個人照自己用的 agent 做一次下面的步驟即可，之後照常更新。

專案裡的 `.turbo-plugin/` 設定與各 plugin 產生的檔案都不用動。資料庫 plugin 唯一的例外：`dbhub.local.toml`
裡 `execute_sql` 寫了 `readonly = false` 或沒寫 `readonly` 的 source，新版會拒絕啟動，要先改好。細節見
[multi-environment-db README 的「升級」段落](../plugins/turbo-plugin-multi-environment-db/README.md#升級)。

## Claude Code

1. 移除舊的 marketplace（會一併解除安裝從它裝的 plugin）：
   ```
   /plugin marketplace remove turbo-plugins-claude
   ```
2. 加入新的：
   ```
   /plugin marketplace add Bryant-Tang/turbo-plugins
   ```
3. 把需要的 plugin 裝回來（只裝原本有用的那幾個；`turbo-plugin-feedback` 會自動帶上）：
   ```
   /plugin install turbo-plugin-git-svn@turbo-plugins
   /plugin install turbo-plugin-dotnet-framework@turbo-plugins
   /plugin install turbo-plugin-multi-environment-db@turbo-plugins
   /plugin install turbo-plugin-code-comment@turbo-plugins
   /plugin install turbo-plugin-knowledge-placement@turbo-plugins
   ```
4. 專案的 `.claude/settings.json` 若有寫 `extraKnownMarketplaces` 或 `enabledPlugins`，一起改：
   - `extraKnownMarketplaces` 的鍵 `turbo-plugins-claude` 改成 `turbo-plugins`，`url` 改成
     `https://github.com/Bryant-Tang/turbo-plugins.git`。
   - `enabledPlugins` 每一條的 `@turbo-plugins-claude` 改成 `@turbo-plugins`；
     `turbo-plugin-three-environment-db` 改成 `turbo-plugin-multi-environment-db`。
5. 重開 Claude Code session，或執行 `/reload-plugins`。

## Codex

1. 移除舊的 plugin 與舊的 marketplace。下面列出全部，沒裝過的那幾行會報錯，略過即可：
   ```
   codex plugin remove turbo-plugin-git-svn@turbo-plugins-claude
   codex plugin remove turbo-plugin-dotnet-framework@turbo-plugins-claude
   codex plugin remove turbo-plugin-three-environment-db@turbo-plugins-claude
   codex plugin remove turbo-plugin-code-comment@turbo-plugins-claude
   codex plugin remove turbo-plugin-knowledge-placement@turbo-plugins-claude
   codex plugin remove turbo-plugin-feedback@turbo-plugins-claude
   codex plugin marketplace remove turbo-plugins-claude
   ```
2. 加入新的 marketplace，把需要的 plugin 裝回來，只裝要用的那幾行（`turbo-plugin-feedback` 要自己裝）：
   ```
   codex plugin marketplace add Bryant-Tang/turbo-plugins
   codex plugin add turbo-plugin-git-svn@turbo-plugins
   codex plugin add turbo-plugin-dotnet-framework@turbo-plugins
   codex plugin add turbo-plugin-multi-environment-db@turbo-plugins
   codex plugin add turbo-plugin-code-comment@turbo-plugins
   codex plugin add turbo-plugin-knowledge-placement@turbo-plugins
   codex plugin add turbo-plugin-feedback@turbo-plugins
   ```
3. 開一個新的 session。`turbo-plugin-git-svn` 的 hook 會再要求審核一次：CLI 打 `/hooks`
   （桌面 App 是 Settings > Hooks）信任後，**再開一個新的 session**。

## Grok Build（Cursor）

**用「匯入 GitHub 儲存庫」裝的**：在「自訂 → 市集」移除舊的匯入，再匯入
`https://github.com/Bryant-Tang/turbo-plugins`。Grok Build 裡的市集名稱是 `turbo-plugins-grok`，刻意不跟
Claude Code 的 `turbo-plugins` 同名：電腦上同時裝了 Claude Code 版時，同名的匯入會被併掉、不會另外出現。

**用本機資料夾（`~/.cursor/plugins/local/`）裝的**：重新 clone 新網址，刪掉 `~/.cursor/plugins/local/` 裡的
舊資料夾再複製一次。`turbo-plugin-three-environment-db` 的資料夾要刪掉，改複製
`turbo-plugin-multi-environment-db`。Windows（PowerShell）：

```
git clone https://github.com/Bryant-Tang/turbo-plugins "$env:USERPROFILE\turbo-plugins"
Remove-Item -Recurse "$env:USERPROFILE\.cursor\plugins\local\turbo-plugin-git-svn"
Copy-Item -Recurse "$env:USERPROFILE\turbo-plugins\plugins\turbo-plugin-git-svn" "$env:USERPROFILE\.cursor\plugins\local\"
```

macOS / Linux：

```
git clone https://github.com/Bryant-Tang/turbo-plugins ~/turbo-plugins
rm -rf ~/.cursor/plugins/local/turbo-plugin-git-svn
cp -R ~/turbo-plugins/plugins/turbo-plugin-git-svn ~/.cursor/plugins/local/
```

其他 plugin 把資料夾名稱換掉照做，最後執行 **Developer: Reload Window** 或重開 Grok Build。
舊的 `turbo-plugins-claude` clone 用不到了，可以刪掉。
