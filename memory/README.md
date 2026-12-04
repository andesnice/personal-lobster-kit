# 可選記憶庫：先本機，再選擇私人 GitHub

這個模組不影響 Gateway，不裝外掛／服務／排程，不複製原作者的筆記。Obsidian 是 Markdown 介面，不是另一個資料庫或語意搜尋引擎。

## Windows 最快用法

1. 在本機完整解壓分享包，安裝自己的 Obsidian。
2. 雙擊根目錄 `6-MEMORY.bat`：建立 `%LOCALAPPDATA%\PersonalLobsterMemory\local-vault` 並開啟網頁。
3. 網頁可以搜尋、分類、閱讀；筆記按「在 Obsidian 開啟」。也可在 Obsidian 選「開啟資料夾作為筆記庫」，選上述 local-vault。
4. 本機模式可在 Obsidian 編輯，網頁每 10 秒刷新；沒有連 GitHub 時不用「立即更新」。關閉命令視窗會關網頁伺服器，不刪筆記。
5. 日後直接執行 `memory/DASHBOARD.bat`。啟動器要留在完整解壓位置，不在 ZIP 內執行。

只有自己的本機可連入（127.0.0.1 隨機埠）；不是公開網站。不需要傳送 Gateway token。瀏覽器連結含每次啟動的短期本機存取碼，不要對外分享。

## 選配：從自己的私人 GitHub 下載

先在自己的 GitHub 建立**私人**倉庫，預設分支 main，內容需有 vault/。可以自己維護乾淨 Markdown，或使用下方快照匯出工具。先設定忽略 vault/.obsidian/、vault/.trash/；不要將登入資料放進去。

本機先安裝 Git、GitHub CLI，自己在終端執行 `gh auth login`；無需交出 token。gh 的本人授權可能能存取其他倉庫，但本模組只向設定的單一倉庫 fetch，不 push、不改全域 Git helper。

- `memory/CONNECT.bat`：輸入自己的 owner/repository；先檢查 private/main，下載到獨立 repository/vault；原 local-vault 留存，不合併、不上傳。連接後重新開啟網頁。
- `memory/UPDATE.bat` 或網頁「立即更新」：拉已發布版，ff-only；未連線、離線、dirty、untracked、分歧、錯 remote/branch 就停止。沒有自動排程，也沒有伺服器端自動發布。
- `memory/STATUS.bat`：看最後檢查／成功時間；失敗不更新成功時間。
- `memory/OPEN.bat`：開目前使用的 vault。
- `memory/BACKUP.bat`：逐檔 SHA256 驗證備份至 vault 外新目錄，保留原檔。**不自動還原、reset、clean 或 stash。**

連接 GitHub 後是單向展示副本：私人編輯放另一個 vault，原文件改好後由發布端發布。若同步被本機修改擋住，先關 Obsidian、用 BACKUP，再由本人比較差異；診斷 `git -c core.quotepath=true -C "%LOCALAPPDATA%\PersonalLobsterMemory\repository" status --short`。不要直接丟棄修改，也不把備份拷回同步目錄。中文路徑保留 Git ASCII 跳脫表示，避免舊 PowerShell 解碼誤判；本模組沒有針對特定筆記的自動修復白名單。

## 選配：明列來源快照（發布端）

需要 Node.js（可由自己的工程師在原生環境或已掛載適當唯讀來源的容器執行）；不是為讀取筆記額外安裝的必要條件。複製 `export.example.json` 到自己的私有設定位置，逐檔指定 source、target 相對 Markdown 路徑。不要直接把整個 workspace 提交 Git。

```text
node memory/export.mjs SOURCE_ROOT ALLOWLIST.json NEW_OUTPUT
node memory/export.mjs SOURCE_ROOT ALLOWLIST.json NEW_OUTPUT --write
```

第一次不加 --write 只預覽；輸出必須在來源工作區外。工具產生 vault/首頁、vault/文件/快照、來源 SHA256 manifest 與 .gitignore；拒穿越、符號連結、大小寫衝突、USER/MEMORY/STATUS／原始日誌、明顯憑證特徵，隱去信箱。整批驗證後才寫入；既有不同輸出拒絕覆寫，完全相同重跑零改動。

請本人再審核內容：機器掃描不能判斷每段商業內容是否可分享。確認 repo private，將**明列的快照檔案**複製到自己的發布 checkout，比對 diff 後自行 commit/push；工具不持有發布金鑰、不自動建倉庫或 push。來源、GitHub 發布、電腦下載、網頁顯示四層分開驗收。

## Mac／Linux

可直接用 Obsidian 打開自己的 Markdown 資料夾；發布端匯出工具支援 Node.js。這版的 BAT、互動連接與即時網頁入口是 Windows 選配，沒有提供 Mac/Linux 一鍵入口；勿把 Windows 支援寫成三平台 UI 已實測。原龍蝦三平台安裝照舊。
