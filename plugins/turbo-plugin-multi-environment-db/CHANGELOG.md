# Changelog

本檔記錄 turbo-plugin-multi-environment-db（0.7.4 以前名為 turbo-plugin-three-environment-db）的版本變更,格式遵循 [Keep a Changelog](https://keepachangelog.com/zh-TW/1.1.0/)。

## [0.8.0](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-multi-environment-db--v0.7.4...turbo-plugin-multi-environment-db--v0.8.0) (2026-12-31)


### Added

* **db:** plugin 改名為 turbo-plugin-multi-environment-db ([f18d7e2](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/f18d7e2c05414a3d04afad7a19448cc5d7bfb78a))
* **db:** tp-dbhub 啟動前檢查哪些資料庫允許寫入 ([0b32378](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/0b323782be9eaa00a470da4335250ace83729e3f))
* **db:** 支援 Codex 與 Grok Build，含 tp-dbhub MCP server ([614d972](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/614d97249c5e002dba5c20e80eeeb8cfd9f08b40))
* **db:** 每個資料庫環境可自訂能否查詢、能否寫入與是否為 production ([d4f2ff4](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/d4f2ff486bd7cffb359932b85a0b4e8724d3dcc0))


### Fixed

* **db:** dbhub 升到 2.9.0、SQL Server 驅動 mssql 升到 12.7.0 ([0278b2d](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/0278b2d98df43015c99c6a286f4c73e4e9ee0a35)), refs [#218](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/218) [#222](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/222)
* **db:** 寫入前問確認的那則回覆要列出完整 SQL、環境與 source ([b42d798](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/b42d79810e5d3da3b04369f9ba4655bc65b7661a))
* **db:** 沒有 CLAUDE_PLUGIN_DATA 時 dbhub 改裝在使用者資料夾，並可從終端機預先安裝 ([deb67dd](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/deb67dd724334d09ab7f28f2e6f4787079f4b711))


### Documentation

* **db:** README 說明 confirm 是 skill 規則、啟動器不強制 ([a8a38fd](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/a8a38fdfa1cfa946c4354087f478f4c37cfd428e))

## [0.7.4](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.7.3...turbo-plugin-three-environment-db--v0.7.4) (2026-11-05)


### Fixed

* Read-Git 讀 git 輸出一律以 UTF-8 解碼，呼叫端切換主控台編碼時 CJK 路徑不再變亂碼 ([6174347](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/6174347f680cfb44013bb84445c51d338b00f389)), closes [#213](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/213)
* **three-environment-db:** dbhub 只安裝 SQL Server 驅動，減少冷啟動要載入的檔案 ([7a7b60a](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/7a7b60a7cb045e76a2b11b932ff5b0376a8213a7)), closes [#207](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/207)
* **three-environment-db:** dbhub 範本加上 connection_timeout 與 lazy 的說明 ([095af14](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/095af14acfb5d094bdcb18e350562a1202a54ed8)), closes [#208](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/208)
* **three-environment-db:** README 補上開機後冷啟動逾時與 MCP_TIMEOUT 的處置 ([b65247d](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/b65247d9a6e948d0ddba72280221a5902a7c88ee)), closes [#209](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/209)

## [0.7.3](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.7.2...turbo-plugin-three-environment-db--v0.7.3) (2026-10-14)


### Documentation

* **three-environment-db:** 拿掉已移除的 turbo-plugin-multi-repo-workspace 引用,改寫成 mono repo 的情境 ([cabffb1](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/cabffb14260188f81e5a3c21f203a2597d941af8))

## [0.7.2](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.7.1...turbo-plugin-three-environment-db--v0.7.2) (2026-10-02)


### Fixed

* **db:** dbhub 第一次安裝被打斷後不會再永遠連不上 ([4d31a87](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/4d31a87e60d0cfe6dbbb46a9b4ea5391b771dae8)), closes [#200](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/200)

## [0.7.1](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.7.0...turbo-plugin-three-environment-db--v0.7.1) (2026-10-02)


### Fixed

* **db:** dbhub 釘住的版本從 1.2.3 升到 1.4.0 ([eab357a](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/eab357a5c583f3440490f0668436e60dbbea01f2)), closes [#195](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/195)

## [0.7.0](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.6.0...turbo-plugin-three-environment-db--v0.7.0) (2026-09-03)


### Added

* **db:** 新增資料庫環境改名腳本,連 .sql 檔頭裡的環境名一起改 ([9aa0cc0](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/9aa0cc0cb9fd89d4aa466735e0292c0fbaa89031))
* **db:** 環境名稱與數量改由 config.toml 決定,新專案預設 dev-db 取代 local-db ([8b32876](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/8b32876c74766fe25d4eaa04ad5eed33dc7bc19e)), closes [#156](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/156)


### Fixed

* **db:** dbhub 釘住的版本從 1.2.0 升到 1.2.3 ([2d57665](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/2d57665dcb6b0021590e38eaceb8e31e69bb21e9))
* **db:** 改名腳本不再把整份檔案的 CRLF 換成 LF,兩支的行尾行為改成一致 ([1867d32](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/1867d3290bb074b91798e9c3faba2a0388ed1cd1))
* **db:** 改名腳本的 config 那一行也跑兩次替換,補上 .sh 與 .ps1 的行為分歧 ([d9da89c](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/d9da89c33182226834638bb210d756ebb34f7940))
* **db:** 沒設 environments 時改看磁碟現況決定,別讓還沒有 SQL 樹的專案被推去建 local-db ([7348246](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/7348246d6fb9aa9a02602714b47afaaeb38d9249))
* **db:** 結尾換行改成「不要多產生」而不是事後砍掉,移除一個 GNU-only 的相依 ([d8e80a8](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/d8e80a80d2f29183dac6f7c88f7be5a68904fde9))


### Documentation

* **db:** 拿掉 config.toml 註解裡重複兩次的「改名有腳本代勞」 ([11a703b](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/11a703bf6b9b1008c10d1bdcc31b761fad48e7fb))

## [0.6.0](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.5.0...turbo-plugin-three-environment-db--v0.6.0) (2026-09-01)


### Added

* **three-environment-db:** SP / view / function / trigger 改走 _modules/ 固定檔名,擋掉跨分支的靜默覆蓋 ([84515b8](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/84515b894038cc14b113f699c44b062dc1b075c1))


### Fixed

* **three-environment-db:** 首次納管先分「既有物件 / 全新物件」,全新物件不必抓基線 ([0c57acf](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/0c57acf57812a4d5f040530e4347ab1c15b87c85))
* **three-environment-db:** _modules 模板不預填兩行 SET,底線孤兒目錄不再無聲消失 ([603a13e](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/603a13e3f2861d7390325b828fc8417026664391))

## [0.5.0](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.4.1...turbo-plugin-three-environment-db--v0.5.0) (2026-09-01)


### Added

* **three-environment-db:** SQL 落點的根目錄可由 [db] sql_root 自訂 ([3001067](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/300106730bfca9bca8a1e1ec2ceabdcec63cb65b)), closes [#124](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/124)
* 共用 base 段承認 db 也會寫 config.toml,並要求標記區塊保住使用者填的值 ([3705c8f](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/3705c8f7bdec6cdf0b62fcafcd13e0e8cfd37cbe))


### Fixed

* **three-environment-db:** sql_root 只讀 config.toml,不吃 config.local.toml 的覆寫 ([2e216ba](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/2e216baef287bd3ee18dcbf883d54afe50fd6727))


### Documentation

* base 段不再宣稱 config.toml 的殼一定帶 git-svn / dotnet 兩組空區塊 ([8847fb5](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/8847fb56f968da04f54dcc5dd43128c295b9bf91))
* Core.ps1 的 Read-Git 說明補上「復原路徑是允許的例外」 ([89871b3](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/89871b319d28f547b6c1c20ac6a36d8aa600e4be))

## [0.4.1](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.4.0...turbo-plugin-three-environment-db--v0.4.1) (2026-08-27)


### Fixed

* git 對 stderr 出警告時不再把健康的 repo 誤判成「不是 git repo」 ([60fabcf](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/60fabcf63a2008b5735db429c12722ce375f8227)), closes [#123](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/123)


### Changed

* Core.ps1 的設定查找鏈抽成 Get-TurboPluginConfig,成為單一來源 ([a8fa467](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/a8fa46720ba7bbe45226f587109ad766953de307))

## [0.4.0](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.3.0...turbo-plugin-three-environment-db--v0.4.0) (2026-08-25)


### Added

* **three-environment-db:** SQL 落點改用 &lt;slug&gt;,沒有 git 時問使用者 ([2bef75f](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/2bef75f1a7e36d699161da91fb5bc135efd707ce))


### Fixed

* **three-environment-db:** case (a) 照樣寫 CLAUDE.md base,且不再把 tp-db-management 說成不可用 ([6f085c9](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/6f085c935337addc33830f0246c22012b89276e5))
* **three-environment-db:** case (a) 自己供給白話,並把完成報告的四項都納入檢查 ([470d5e5](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/470d5e5a8a5e5f2b417994e3c70ae4d8726ed56e))
* **three-environment-db:** dbhub 範本改名成 dbhub.example.toml,標記同時認舊檔名 ([12de519](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/12de51983fb04ac34f7e2f0133ee3aaab2d96f16))
* **three-environment-db:** slug 候選要掃三個環境的聯集,並補上 Windows 檔名地雷 ([d3c0445](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/d3c04457c512b4555e0c4bb4631e2de5a31abfd7))
* **three-environment-db:** 對齊 tp-setup 裡幾處互相不一致的說法 ([9f258db](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/9f258db67c6d873f834b5e9a0fadc77133845e2b))
* **three-environment-db:** 找不到設定時的提示也要提改名前的範本檔名 ([54e16ca](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/54e16cafa9464ba2ab465d345e7faa1c07737917))
* **three-environment-db:** 文件改用新範本名,並定死舊檔名不改也不重複部署 ([a9f1e3f](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/a9f1e3f20d3efebf17a334c07320b0e57e47f653))
* **three-environment-db:** 更正 case (a) 對 CLAUDE.md marker 機制的說明 ([eb0605f](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/eb0605ff1388f6223cd42495d6fae58c1759a521))
* **three-environment-db:** 更正 tp-setup 說 SQL 產出需要 git 的過時說法 ([97f0d6f](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/97f0d6f03797b9703ae9c8e41fb31cd807a3347d))
* **three-environment-db:** 非 git repo 時只跳過需要 git 的段,不整個擋掉 ([b36e779](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/b36e779f4a6612f44d71be71db5524c526ddd3d5))
* 共用 setup base 的 ignore 說明改用新的 dbhub 範本檔名 ([a5f9816](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/a5f9816ccce9b5cd7457a8bcd3ba1ef94d396ad9))


### Documentation

* **three-environment-db:** Phase 2 概述句補上 case (a) 的例外 ([3b5f016](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/3b5f0169c9fd581c776ed51c6317e52998c6fd60))
* **three-environment-db:** 分段表格改成三列,`.gitignore` 不再被歸進「需要 git 的段」 ([d2d5a51](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/d2d5a51ce6024ad7d0470aadfaf96dd878a9d076))
* **tp-setup base:** case (a) 的白話只描述情境,動作交給各 concern 自己接 ([82ae1cf](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/82ae1cfcea768bc30c236ef56e70802ab163c734))

## [0.3.0](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.2.0...turbo-plugin-three-environment-db--v0.3.0) (2026-08-19)


### Added

* 把「這件事該寫在哪」與 TODO.md 移出 tp-setup ([1ecfa13](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/1ecfa13292dea7733e743d4c014144af3c93c07b))

## [0.2.0](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.1.1...turbo-plugin-three-environment-db--v0.2.0) (2026-08-17)


### Added

* **core:** linked worktree 繼承主 worktree 的機器層設定與 pack-content 核准 ([5a8ffc0](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/5a8ffc01774e018bd58d5b8c04d63e176bc51007)), closes [#61](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/61)
* **setup:** 注入內容能自我說明、能調和,並補上 TODO.md 這一格落點 ([3a6ae4d](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/3a6ae4dea61bcaf3827819273747a2ea370fe437))


### Fixed

* **core:** 設定檔的行內註解不再吃掉整個 section 或整個值 ([7b0a34e](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/7b0a34e0cb84d88435c0d1f2da1e357c2b1ae253)), closes [#60](https://github.com/Bryant-Tang/turbo-plugins-claude/issues/60)


### Changed

* **core:** 主 worktree 直接短路,不為了繼承設定多 fork 一次 git ([7d98b3b](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/7d98b3b0cabea5d3513e5968d81d6ba2644f9ea3))
* **core:** 移除永遠不會生效的 bash 快取,並把成本寫清楚 ([50ccf70](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/50ccf70d07fb0e19dc8e7c19d8a9e728da44a9da))


### Documentation

* **setup:** 把 TODO.md 的追蹤判斷提到寫 ignore 區塊之前,並釐清舊區塊清理範圍 ([7f340d9](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/7f340d9649652dfb9a10c6a20acb5af1cd14c8ad))
* README 寫上 turbo-plugin-feedback 相依 _(文字經修正;原始標題以 SHA 為準)_ ([d9a3728](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/d9a3728be8e0270c9170039bcc7b774489ae0e8a))

## [0.1.1](https://github.com/Bryant-Tang/turbo-plugins-claude/compare/turbo-plugin-three-environment-db--v0.1.0...turbo-plugin-three-environment-db--v0.1.1) (2026-08-13)


### Fixed

* **core:** config 改用 UTF-8 讀取,非 ASCII 註解不再讓後面整段設定消失 ([c65b4a5](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/c65b4a50807b71fe8f0cf0c4e1a310d856473fd1))
* tp-setup 注入的 base ignore 加上 .claude/worktrees/ _(文字經修正;原始標題以 SHA 為準)_ ([bfc3264](https://github.com/Bryant-Tang/turbo-plugins-claude/commit/bfc32649ba0fac901a4a63b656a181bd0c779688))

## [Unreleased]

## [0.1.0] - 2026-06-20

### Added

- 初版:三環境 DB 開發輔助的獨立可安裝 plugin。
- `tp-db-management` skill(含 `assets/sql-script-template.sql`)。
- `tp-setup` skill(standalone:共用 `assets/setup-base.md` concern-neutral 骨架 + db concern〔`dbhub.example.local.toml` 範本、提示填 `dbhub.local.toml`、peer-mode 處理 per-peer `dbhub.local.toml`〕;無 git repo 時 fail-loud,不自行 git init)。
- `tp-db-management` 的 `description` 強化為**主動觸發**式(「做任何資料庫 / SQL 工作時主動使用、不要繞過直接手寫 SQL」),改靠 description 讓 agent 自動採用;`conventions.md`「先讀慣例」機制已整套退役,db setup 不再寫它。
- `tp-dbhub` MCP server 宣告(`.mcp.json`,經 DBHub 容器連 SQL Server,讀 `${CLAUDE_PROJECT_DIR}/.turbo-plugin/dbhub.local.toml`)。
- SessionStart advisory hook:當專案使用 db(`.turbo-plugin/dbhub.example.local.toml` 存在)、於 peer worktree 啟動且缺 `dbhub.local.toml` 時,提示 tp-dbhub MCP 將無法啟動。advisory(不 block session);專案未用 db 時 no-op(concern-marker gate)。
- `default-files/.turbo-plugin/dbhub.example.local.toml` 連線設定範本。
- 兩層測試套件入口 + SessionStart hook 行為測試(PS + bash:non-git / dbhub 警示 / no-marker 靜默 / gate no-op)。
- `scripts/lib/Core.{ps1,sh}`:universal core helper 複本(供 hook 用),與其它 plugin 逐位元組一致(由 repo 層 CI job 把關)。
