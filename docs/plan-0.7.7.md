# 0.7.7 計畫

目標：在保留 HoYoLAB Cookie 連動（`ltuid_v2`／`ltoken_v2`）的前提下，把公開使用時最容易出事的連動、隱私說明、支援入口與版號衛生做完，並附上回退方法。R01 已依擁有者決定拿掉，不列入本版。

本版不重寫動畫引擎，不做 8 小時長測，也不把臨時簽章一次改成完整公證流程。那些放到後續清單。

## 範圍

| 編號 | 項目 | 為何放進 0.7.7 |
| --- | --- | --- |
| V1 | 升版到 0.7.7，並寫回退說明 | 新規則 |
| R02 | 保留 Cookie 連動，但加固 | 擁有者需要此功能 |
| R04 | 隱私說明與 macOS 隱私清單 | 連動與桌面偵測都要能核對 |
| R06 | 支援頁與解除連動入口 | 使用者要能求助、清除、卸載 |
| Q03 | CI 補上可無人值守的 macOS 對話框／啟動測試 | 避免只靠人工記得跑 |
| H1 | 確認 Windows 資源與 Linux 桌面說明已跟產品版號一致 | PR #1 已先從 0.7.1 改到 0.7.6；0.7.7 再一起升 |

## 不做進 0.7.7

- 移除 Cookie 連動，或改成只留手動估算。
- R03／Q01 的 Developer ID、公證、另一台 Mac Gatekeeper。
- I01–I04、M02 的完整真機矩陣。可在有 Mac 時順手記結果，但不擋 0.7.7 文件與加固出貨候選。
- A 系列逐格動畫驗收、P03 八小時記憶體、P04 能耗、M12 新手測試。
- 主檔大拆分（P07）。

## 逐項做法

### V1　升版與回退

**做法：** 把所有 `0.7.6` 產品字串改成 `0.7.7`。在 `docs/release.md` 與三平台 README 寫回退步驟。

**會動的檔：** `shared/version.hpp`、`macos/src/Info-pet.plist`、`macos/build.sh`、`macos/build_p0.sh`、`.github/workflows/ci.yml`、`windows/res/DereqinaPet.rc`、`linux/dereqina-pet.desktop`、各 README、`macos/NOTICE.txt`、`linux/build.sh`、`windows/build_win.sh`、原始碼檔頭註解。

**驗證：**
- macOS：建置後 `PlistBuddy` 讀到 0.7.7；設定 → 支援顯示 0.7.7。
- Linux：`./dereqina-pet --version` 印出 0.7.7。
- Windows：檔案內容的產品版本為 0.7.7；`--version` 若有提供也要一致。
- CI 產物名稱含 0.7.7。

**合格：** 三平台版號一致，發行說明含回退。

**風險：** 漏改 `macos/build.sh` 的覆寫檢查，會讓本機無法覆蓋舊的 0.7.6 App。

### R02　保留連動，但加固

**做法：**
1. Linux／Windows 連動表單不再把已存的 `ltuid_v2`／`ltoken_v2` 填回輸入框。macOS 已不預填，維持。
2. 三平台表單使用同一段同意文字：非官方、會送出 UID／伺服器／兩個 Cookie、可改手動估算、請勿輸入密碼、取消無法撤回已送出的請求。
3. 憑證繼續只放 Keychain／Secret Service／認證管理員，不寫進偏好或設定 JSON。
4. 解除連動維持一鍵可達，失敗要能重試。Linux／Windows 解除後表單保持空白。
5. 不改 API 位址與欄位名稱，避免弄壞現有使用者的同步。

**會動的檔：** `linux/src/main.cpp`、`windows/src/main_win.cpp`、`macos/src/HoYoLABLinkForm.swift`、必要時 `shared/companion.cpp` 的解除路徑、三平台 README 的連動段。

**驗證：**
- macOS：`python3 macos/verification/test.py macos/pack --dialog`；確認表單空白、取消不儲存、解除後可重試。
- Linux：已連動後再開表單，兩個 Cookie 欄是空的；解除後設定檔沒有 token。
- Windows：同上，並用認證管理員確認解除後項目消失。
- 主機測試：既有憑證解析與解除測試仍過。

**合格：** 功能還在；畫面上看不到已存 Cookie；解除後本機不再帶著舊憑證自動同步。

**風險：** 有人習慣打開表單就能看到舊 token。改完後要重新貼上才能換帳，這是預期行為。

### R04　隱私說明與清單

**做法：** 新增 `macos/PrivacyInfo.xcprivacy`，盤點 UserDefaults 等必要理由。把 README 已有的資料表收成 App 內可讀的短頁，區分未連動、已連動、已解除。

**會動的檔：** 新檔 `macos/PrivacyInfo.xcprivacy`、`macos/build.sh`（複製進 App）、`macos/src/SettingsWindow.swift`、README。

**驗證：**
- macOS：App 包內有隱私清單；`plutil -lint` 通過。
- 未連動時確認沒有對 HoYoLAB 的背景請求。已連動才有週期同步。解除後停止。
- Linux／Windows：設定或說明能看到同一份資料表。這兩平台沒有 Apple 隱私清單格式，標不適用。

**合格：** 使用者不用翻原始碼也能知道讀了什麼、存在哪、怎麼刪。

**風險：** 必要理由寫錯會在之後上架或公證時被打回。先求與現行程式一致，不要寫沒做的事。

### R06　支援與清除

**做法：** 「設定 → 支援」補上版本、隱私摘要、解除連動、關閉登入項目、移除步驟。回報說明寫明預設不要附 UID、Cookie、私人路徑、截圖。先做可複製的文字說明，不做自動上傳。

**會動的檔：** `macos/src/SettingsWindow.swift`、Linux／Windows 設定或選單說明、README 疑難排解。

**驗證：** 三平台都能從 UI 找到版本與解除連動。macOS 用 `--dialog` 看支援頁文字沒被裁切。

**合格：** 看不到角色、點不到、換機後要清資料，這三件事在 App 內找得到下一步。

**風險：** 支援頁文字太長。維持短句，細節連到 README。

### Q03　CI 補測

**做法：** macOS CI 在現有控制器回歸之外，加上 `--startup` 與 `--dialog`。這兩項不需真實桌面操作。`--desktop`、`--real` 仍留實機。

**會動的檔：** `.github/workflows/ci.yml`。

**驗證：** PR 上 macOS 作業跑完這兩項且成功。失敗要讓作業失敗，不能吞掉。

**合格：** 啟動快捷鍵與設定對話框回歸變成每次 PR 都跑。

**風險：** `--dialog` 在無頭 CI 可能不穩。若不穩，先留在發行前手跑，並在清單記跳過原因。

### H1　殘留舊版號

PR #1 已把 `windows/res/DereqinaPet.rc` 與 `linux/dereqina-pet.desktop` 從 0.7.1 改到 0.7.6。0.7.7 再跟著 V1 升上去。

## 0.7.7 回退方法

上一版是 `0.7.6`。

1. 結束 0.7.7 行程。
2. 用 0.7.6 安裝包或提交 `2a601de` 之後、0.7.7 之前的原始碼重建並覆蓋。若 PR #1 已合併，0.7.6 原始碼以合併後的主線為準，不要回到已刪素材之前又誤以為執行檔需要那些圖。
3. 偏好：0.7.7 若沒新增必要鍵，0.7.6 應能讀舊偏好。若 0.7.7 新增了鍵，舊版應忽略不認識的鍵。
4. 連動：0.7.7 不改 Keychain 服務名 `local.dereqina3d.hoyolab`、Linux schema、Windows 認證目標。回退後已存憑證仍在，除非使用者在 0.7.7 解除過。解除過就維持未連動，不要自動填回。
5. macOS 登入項目：Bundle ID 若仍是 `local.dereqina.pet3d.companion`，回退後登入項目可繼續用。若 0.7.7 沒改 Bundle ID，就不要在回退說明裡叫人重加。
6. 再開一次，確認只有一個角色。

## 後續清單

- R03／Q01：正式識別碼、簽署、公證或商店路線。
- M02、I01–I04、R05：真 macOS 桌面 P0 實測。
- Q04、Q05、Q07：顯示矩陣、真實工作日、更新失敗回復。
- P01–P06：啟動、CPU、記憶體、能耗、冷素材、外部包。
- A 系列動畫實看。
- M06、M10、M11：工具列、VoiceOver、提示文字。
- N02、N05：錯過提醒與滿電誤報的組合重跑。
- P07：有量測再拆主檔。
- `hoyolabDS` 改用較穩的亂數來源。
- 升級時不要再寫入 `⌥⌘D`／`⌥⌘H`。
