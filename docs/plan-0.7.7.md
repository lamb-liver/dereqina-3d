# 0.7.7 計畫

這是個人同人專案的下一版，不是企業出貨。範圍只做：升版與回退、Cookie 憑證加固、以及這次已經看得到的衛生問題。R01、Q02 與其他過高門檻項目不列入。

## 範圍

| 編號 | 要做的事 |
| --- | --- |
| V1 | 升到 0.7.7，並寫回退到 0.7.6 的方法 |
| R02 | 保留 `ltuid_v2`／`ltoken_v2` 連動；Linux／Windows 表單不再回填已存憑證；同意文字講清楚會送出什麼；解除後可再試 |
| H1 | 三平台版號字串一起升到 0.7.7 |

## 不做進 0.7.7

- 拿掉 Cookie 連動
- 正式簽章、公證、商店、隱私清單、客服預演、顯示矩陣、動畫逐格驗收、八小時長測、VoiceOver 全套
- 主檔重寫

## 做法

### V1　升版與回退

把 `shared/version.hpp`、`macos/src/Info-pet.plist`、`macos/build.sh`、`macos/build_p0.sh`、`.github/workflows/ci.yml`、`windows/res/DereqinaPet.rc`、`linux/dereqina-pet.desktop`、README、NOTICE、建置腳本註解改成 0.7.7。

驗證：Linux `--version`、Windows 檔案版本、macOS 支援頁都顯示 0.7.7。

回退：

1. 結束 0.7.7。
2. 用 0.7.6 重建並覆蓋。
3. 偏好應仍在。0.7.7 不改鑰匙圈服務名、Linux schema、Windows 認證目標。
4. 若使用者在 0.7.7 解除過連動，回退後維持未連動。
5. 確認只有一個角色。

風險：漏改 `macos/build.sh` 的版本核對，會讓本機蓋不掉舊 App。

### R02　加固連動

1. 刪掉 `linux/src/main.cpp` 與 `windows/src/main_win.cpp` 把 Secret Service／認證管理員內容填回表單的程式。macOS 已不預填。
2. 三平台表單都寫：非官方、會送出 UID 與兩個 Cookie、可改手動估算、不要輸入密碼。
3. 憑證繼續只放系統密鑰庫，不寫進設定檔。
4. 解除入口維持現有位置；失敗時看得到錯誤，並能再按一次。

驗證：已連動後再開表單，Cookie 欄是空的。解除後本機不再自動同步。既有主機測試仍過。macOS 若有機器，跑 `--dialog`。

風險：換帳時要重新貼上 token。這是預期行為。

## 之後再說

真的遇到再修：穿透擋滑鼠、搶焦點、全螢幕沒避開、坐窗沿吃掉標題列、閒置 CPU、記憶體一直漲、壞影格包當機。這些留在 [acceptance.md](acceptance.md)，不塞進 0.7.7 必做清單。
