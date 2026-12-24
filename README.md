# 賈維斯：鬧鐘測試版

這一版只驗證三件事：裝不裝得進手機、鬧鐘響不響、本地 AI 能不能用。

## 1. 放上 GitHub

1. 登入 github.com，按右上角 **+ → New repository**，名稱填 `jarvis`，選 Private，按 **Create repository**。
2. 按頁面上的 **uploading an existing file**。
3. 在 Mac 解壓縮這個專案，打開資料夾，按 **Command + Shift + .** 顯示隱藏檔。
4. 全選資料夾裡的內容（要包含 `.github`），拖進網頁，按 **Commit changes**。

## 2. 編譯

1. 開啟 **Actions** 分頁，等 **Build app** 出現綠色勾勾。
2. 點進去，在最下方 **Artifacts** 下載 `Jarvis`，解壓縮後得到 `Jarvis.ipa`。

出現紅色叉叉時，點進去複製 **Show errors** 那一段的文字，貼給 Claude。

## 3. 裝進 iPhone

1. 在 Mac 從 sideloadly.io 下載並安裝 Sideloadly。
2. 用傳輸線接上 iPhone，在手機按「信任」。
3. 把 `Jarvis.ipa` 拖進 Sideloadly，輸入 Apple ID，按 **Start**。建議用另外申請的 Apple ID。
4. 在 iPhone 開啟 **設定 → 隱私權與安全性 → 開發者模式**，依指示重新開機。
5. 到 **設定 → 一般 → VPN 與裝置管理**，信任你的 Apple ID。

免費 Apple ID 安裝的 app 約 7 天後失效，重做第 3 步即可。

## 4. 測試

- [ ] app 打得開
- [ ] 「手機能力檢查」兩項都是綠色
- [ ] 「讓本地 AI 說一句話」有回應；開飛航模式再試一次
- [ ] 按「測試：1 分鐘後響」，鎖定螢幕，鬧鐘有響
- [ ] 開靜音和專注模式，再測一次
- [ ] 按「聽晨報」並解鎖後，管家會開口
- [ ] 設好每天的鬧鐘，重新開機後仍顯示「系統已登記」

**測試期間，請在內建「時鐘」另設一個晚 5 分鐘的備用鬧鐘。**
