# 德蕾琪娜 3D 發行驗收清單（修訂）

本清單依目前倉庫 `0.7.6` 原始碼、既有測試與 2026-12-25 這次 Linux 環境實測修訂。原清單中的 **R01（逐項確認散布權）已依專案擁有者決定整項移除**，不再列為失敗或待辦。**R02 改為保留 Cookie 連動並加固**，不再要求公開版拿掉此功能。

判定只接受：通過、失敗、跳過、未測、不適用。任何仍適用的 P0 沒有通過，就停止該路線出貨。

macOS 桌面、輔助使用、簽章公證、真機長測無法在這次 Linux 環境執行。下列「未測」不是通過。

## 已從清單移除（目前已滿足）

| 原編號 | 移除理由 |
| --- | --- |
| M01 | 新安裝預設不指派快捷鍵：`macos/src/CompanionHotkeys.swift` 只在舊偏好升級時寫入舊鍵；`macos/verification/startup.swift` 檢查乾淨安裝未指派，且衝突鍵不會出現在選單。設定頁也寫明「快捷鍵預設未指定」。 |
| M03 | `macos/src/SettingsWindow.swift` 已分成一般、外觀、行為、桌面、提醒、支援。`macos/verification/dialog.swift` 有「PASS six settings sections」。 |
| M04 | 選單以 `Product.passAnnotation` 標出重疊穿透原因；設定「行為」以 `Product.lifeAnnotation` 列出暫停原因。`dialog.swift` 有「PASS live behavior reasons, separate power sources, overlapping passes and preference retention」。 |
| M05 | `pet-main.swift` 的狀態列使用 `NSStatusItem.squareLength`，`syncMenu()` 清空標題、只改圖示與 tooltip／輔助說明，不再把狀態長字塞進選單列。 |
| M07 | `Product.canConsumeIntro` 要求角色可見、未避讓、未休眠才消耗教學；`maybeShowIntroHint()` 先判斷再寫入 `pet.seenIntroHint`。`product_tests.swift` 檢查隱藏時不消耗。設定可重播。 |
| M08 | `togglePin()` 會寫入 `DesktopFlag.pinned`；啟動時 `loadPreferences` 讀回。`dialog.swift` 有「PASS controller actions persist through startup preference reader」，涵蓋模式、置頂、穿透、跨桌面。 |
| M09 | `refreshLoginItemStatus` 區分已啟用、未啟用、待批准、失敗，並提供開啟系統登入項目。`dialog.swift` 有模擬登入狀態測試。 |
| N01 | 已有提醒時，`confirmReplaceReminder` 會顯示原提醒與新時間，取消則保留。`dialog.swift` 有「PASS reminder replacement, confirmation and cancellation in AppKit」。 |
| N03 | `ManualEnergyInput` 就地顯示錯誤、輸入時間與預計回滿時刻；`Polish.validateManualEnergy` 處理空白、非整數、負數、超過 240、已滿。`dialog.swift` 有對應通過紀錄。 |
| N04 | `EnergySession.statusLine` 與 `Polish.freshnessText` 區分首次載入、已同步、推算中、過期、離線、登入失效，並顯示上次同步時間。 |
| N06 | `PetKeychain.delete` 回傳 `Safety.SecretDeleteResult`；`EnergySession.unlink` 失敗會留下清理旗標。`session_tests.swift` 覆蓋部分清除後重試。 |
| A12 | `Polish.quietAllowsUserClick` 在安靜模式仍允許明確點擊；`polish_tests.swift` 有「quiet keeps clicks」。說明文字也寫安靜陪伴仍可點擊。 |

## 仍須驗證或施工

### P0

- [ ] **R02　保留 Cookie 連動，但要加固。** 擁有者決定保留 `ltuid_v2`／`ltoken_v2` 連動，本項不再要求從公開版拿掉。仍須做到：表單有清楚同意文字；憑證只放 Keychain／Secret Service／認證管理員；Linux／Windows 表單不得把已存憑證填回輸入框（`linux/src/main.cpp` 第 822–823 行、`windows/src/main_win.cpp` 第 821–822 行目前會填回；macOS 表單不預填）；解除連動要容易找到且失敗可重試。
- [ ] **R03　發行識別與升級。** `macos/build.sh` 仍用臨時簽章；`Info-pet.plist` 仍是 `local.dereqina.pet3d.companion`。尚未選定持久識別碼與簽署身分，也未實測舊版升級後的偏好、登入項目與鑰匙圈。
- [ ] **R04　可核對的隱私說明。** README 已有資料表，但倉庫沒有 `PrivacyInfo.xcprivacy`。尚未用乾淨帳號、未連動、已解除三種情境查核網路與本機檔案。
- [ ] **R05　安裝、重開與結束可預測。** 單一實例鎖與恢復對話框已存在，但 Finder 再開、不同路徑舊版、登入啟動與手動啟動同時發生，這次都沒有在 macOS 實機跑過。
- [ ] **R06　可求助、可卸載。** README 有疑難排解與移除步驟。App 內「設定 → 支援」仍只有版本、相容性、移除提示與恢復入口，沒有完整隱私／支援頁，也沒有可預覽、可取消、預設不含 UID／路徑／截圖的回報流程。
- [ ] **M02　所有隱藏狀態都能自救。** 恢復控制已實作，但「關閉快捷鍵和浮動列、啟用穿透、隱藏選單列，再從 Finder 開啟，10 秒內找到出口」尚未實機計時。
- [ ] **I01　穿透涵蓋每個浮層。** 程式在穿透時會收起工具列並讓提示穿透；`desktop.swift` 有 5×5×30 計數測試。這次 Linux 環境跑不到該測試，淡入淡出瞬間與真滑鼠仍未測。
- [ ] **I02　不搶前景與鍵盤焦點。** `desktop.swift` 有編輯器輸入測試，這次未跑。使用者主動叫出設定後能否回到原工作，也未測。
- [ ] **I03　全螢幕與簡報按螢幕處理。** 避讓邏輯存在，雙螢幕遊戲、簡報者模式、快速切換桌面未在這次環境驗證。
- [ ] **I04　窗沿不能破壞視窗操作。** 標題列保護與 `--desktop` 測試存在，這次未跑。被遮擋案例不能把跳過算通過。
- [ ] **Q01　從正式包安裝。** 目前沒有正式下載包。臨時簽章、未公證、未在另一台 Mac 驗證 Gatekeeper。
- [ ] **Q02　分開平台承諾。** Windows／Linux 是另一套 UI。這次只在 Linux 與 Wine 驗證，不能把 macOS 截圖或 Wine 畫面當成三平台實況。
- [ ] **Q08　發行判定可追溯。** 本清單仍有大量未測項。在補齊環境、步驟、實際結果與證據前，不能判定可出貨。

發行路線附加要求仍全部未測：Developer ID／公證／另一台 Mac，或 Mac App Store 沙盒、持續授權與審查員路徑。

### P1

- [ ] **M06　浮動工具列可預期。** 已改為停留約 0.3 秒才出現，按下後拖出可取消。快速路過、斜線移向按鈕、角落與貼窗是否蓋住臉，仍需實看。
- [ ] **M10　鍵盤與 VoiceOver。** 滑桿與工具列有輔助標籤，但未做完整 VoiceOver 與純鍵盤核心任務。
- [ ] **M11　提示能讀也能處理。** 版本已從包資訊讀取。長螢幕名、跨日時間與錯誤後的下一步，仍需實機校對。
- [ ] **I05　位置記憶語意。** 「留在這個窗沿」與「記住底部位置」已分開命名，拔插螢幕與避讓不覆寫主位置仍待實機。
- [ ] **I06　跨螢幕拖曳抓點。** 1×／2×、負座標、直向螢幕、中途拔除顯示器未在這次環境測。
- [ ] **I07　點擊、雙擊、拖曳分得開。** 使用系統雙擊時間與 3 pt 門檻。快中慢設定與觸控板尚未按清單次數重跑。
- [ ] **I08　摸頭與游標靠近不打擾。** 已有速度與停留門檻，快速路過、拖檔經過、關閉後立即停止仍待實機。
- [ ] **I09　規則優先序。** 可見性、穿透、自主活動已分開計算，倒數到期時仍在簡報、睡眠中到期等組合未重跑。
- [ ] **A01–A11、A13、A14　動作與動畫。** 倉庫有控制器與重播測試，也有舊實機截圖。這次沒有 macOS 畫面，不能判定預備動作、滑腳、穿模、落地、坐姿打斷、低更新率或減少動態效果。
- [ ] **N02　錯過的提醒。** `missedReminderPolicy` 會暫緩、略過逾 30 分鐘的休息／喝水，電量則先更新。跨日、換時區、休眠後只補一次，尚未實機。
- [ ] **N05　避免錯報滿電。** `confirmedFull` 要求快照已滿且新鮮度為已同步或推算中；選單會寫「推算已滿，待同步確認」。239 點後離線、遊戲內消耗、舊快照倒數歸零仍待模擬重跑。
- [ ] **P01　完整啟動。** 舊 macOS 紀錄中位約 484 ms。這次 Linux 從行程啟動到視窗出現約 0.321 秒，樣本 1 次，不能代替 30 次熱啟動。
- [ ] **P02　定位 CPU 花費。** 這次 Linux 自由活動約 10 秒、單核 4.5%。未拆視窗列舉、解碼、重繪，也沒有 30 分鐘三輪。
- [ ] **P03　整天記憶體。** 這次 Linux RSS 從約 158 MiB 升到約 203 MiB／10 秒。沒有 8 小時同狀態對照，不能判定洩漏或達標。
- [ ] **P04　能耗實測。** 未做。
- [ ] **P05　冷素材與更新率。** 未在 120 Hz 或冷快取下量主執行緒停頓。
- [ ] **P06　外部影格包可安全回復。** macOS 有截斷檔測試與還原內建包。磁碟拔除、權限撤銷、連續選兩包，這次未跑。
- [ ] **Q03　持續整合涵蓋控制器。** CI 已跑 macOS 建置、控制器回歸與重播，以及 Linux／Windows 主機測試。`--desktop`、`--real`、`--dialog`、`--startup`、`--recovery` 仍不在 CI。產物檔名先前停在 0.7.1，這次已改成 0.7.6，待這份變更的 CI 再確認。
- [ ] **Q04　顯示與輸入矩陣。** 四尺寸、1×／2×、60／120 Hz、滑鼠／觸控板、單雙螢幕未成對覆蓋。
- [ ] **Q05　真實工作日。** 未做。一次導致遊戲失焦或簡報曝光即回到 P0。
- [ ] **Q06　商店頁一致。** 尚無正式商店頁或下載頁驗收。
- [ ] **Q07　更新與失敗回復。** 未測更新中斷、磁碟不足、損壞偏好、回退後不得自行恢復憑證。

### P2

- [ ] **M12　新手任務。** 未找 5 位未用過的人計時。
- [ ] **A15　性格與時間。** 未做日夜各 30 分鐘觀察。
- [ ] **A16　視覺整合。** 未在淺深桌布、繁忙網頁、1×／2× 實看符號與陰影。
- [ ] **P07　可回歸的維護邊界。** `pet-main.swift` 仍約 3103 行；Linux `main.cpp` 1369 行、Windows `main_win.cpp` 1422 行、`shared/companion.cpp` 1910 行。先維持現有重播，再按問題拆，不先大重寫。

## 這次環境做不到的事

- 沒有 `swiftc`、`codesign`、AppKit，因此 macOS 建置、自測、控制器、`--real`、`--desktop`、`--dialog` 全部跳過。
- 沒有 Windows 實機。Wine 只能證明 `--version`、`--self-test` 與短程 `--quit-after` 能跑，不能代替 DPI、系統匣、認證管理員或 SmartScreen。
- Wine 畫面的中文變成方框，這是此環境缺中文字型，不能推論 Windows 實機會缺字。
