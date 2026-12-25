# 架構地圖（0.9.4 內部重構）

這份只寫內部模組邊界。外部行為、偏好鍵、台詞檔、影格包與 CLI 維持 0.9.4。版號不升。回退點是 [`v0.9.4`](https://github.com/lamb-liver/dereqina-3d/releases/tag/v0.9.4)（`86f21f2`）。

macOS 仍是獨立 Swift，不編譯 `shared/`。Linux 與 Windows 繼續共用 `shared/`。

## 分層

| 層 | 職責 | 不該碰的東西 |
| --- | --- | --- |
| 純規則 | 時段、連點、抓放選句、冷卻、最近三句、氣泡位置 | 視窗、偏好檔、系統時鐘以外的 OS API |
| 資源與持久 | 影格包、`character.json`、`dialogue.txt`、`pet.*` 偏好 | 繪製與事件迴圈 |
| 表現 | 影格、氣泡、懸停列、選單文案 | 遊戲偵測與熱鍵註冊 |
| 平台殼 | AppKit / GTK+X11 / Win32 事件、托盤、密鑰、HTTP | 改寫陪伴規則 |

時鐘與亂數仍由既有測試縫注入：macOS 走 `PetRuntime`，Linux／Windows 走 `Host` 與 `Companion.fakeClock`。

## 重構前

| 檔案 | 大約行數 | 混在一起的職責 |
| --- | ---: | --- |
| `macos/src/pet-main.swift` | 3164 | 狀態機、tick、抓放、氣泡、提醒、HoYoLAB、選單、避讓 |
| `shared/companion.cpp` | 1553 | 讀包、偏好、移動、tick、繪製、連動、自測 |
| `linux/src/main.cpp` | 1429 | Host、繪製、選單、設定、HoYoLAB、熱鍵、主迴圈 |
| `windows/src/main_win.cpp` | 1468 | 同上，Win32 版 |
| `macos/src/PetChrome.swift` | 756 | 向量圖示與懸停／氣泡視圖 |
| `macos/src/Pet3DView.swift` | 484 | 繪製與滑鼠鍵盤 |

0.8.6 已拆點擊、待機、選單。0.9.3 已把選句收成 `rules.hpp`／`Rules.swift`。這次繼續拆上帝檔，不重寫規則。

## 重構後

### 共用 C++（Linux／Windows）

| 檔案 | 職責 |
| --- | --- |
| `shared/rules.hpp` | 純規則 |
| `shared/dialogue_file.hpp` | 自訂台詞檔 |
| `shared/pack.cpp`、`draw.cpp` | 影格包與軟體繪製 |
| `shared/companion.hpp` | `Host` 與 `Companion` 狀態 |
| `shared/companion_pack.cpp` | 讀包、外掛包、回到內建包 |
| `shared/companion_prefs.cpp` | 偏好讀寫 |
| `shared/companion.cpp` | 進入狀態、啟動、查詢 |
| `shared/companion_motion.cpp` | 走路、窗沿、下落、跳躍 |
| `shared/companion_input.cpp` | 點擊、抓取、放下 |
| `shared/companion_life.cpp` | 台詞、早安、提醒 |
| `shared/companion_tick.cpp` | 主迴圈與狀態推進 |
| `shared/companion_activity.cpp` | 遊戲避讓 |
| `shared/companion_render.cpp` | 命中與繪製 |
| `shared/companion_hoyolab.cpp` | HoYoLAB 連動 |
| `shared/companion_shell.cpp` | 選單命令 |
| `shared/companion_recovery.cpp` | 自測、恢復、快捷鍵狀態 |

### macOS Swift

| 檔案 | 職責 |
| --- | --- |
| `macos/src/Rules.swift` | 與 `rules.hpp` 對齊的純規則 |
| `macos/src/pet-main.swift` | `Companion3D` 儲存狀態、啟動與偏好 |
| `macos/src/CompanionSimulation.swift` | tick、播放、狀態機 |
| `macos/src/CompanionGrab.swift` | 抓放、摸頭、步態 |
| `macos/src/CompanionChrome.swift` | 懸停列、氣泡、狀態列圖示 |
| `macos/src/CompanionReminders.swift` | 本機提醒 |
| `macos/src/CompanionEnergyLink.swift` | HoYoLAB 排程 |
| `macos/src/CompanionCommands.swift` | 選單命令、計時器、寬度 |
| `macos/src/CompanionActivity.swift` | 前景規則與避讓 |
| `macos/src/PetPack.swift`、`FrameStore.swift` | 影格包 |
| `macos/src/PetIcons.swift` | 向量圖示 |
| `macos/src/PetChrome.swift` | 懸停列與提示膠囊 |
| `macos/src/Pet3DView.swift` | 角色繪製 |
| `macos/src/Pet3DViewInput.swift` | 滑鼠、鍵盤、輔助使用 |

### 平台殼

| 檔案 | 職責 |
| --- | --- |
| `linux/src/linux_app.hpp` | `LinuxApp`／`LinuxHost` |
| `linux/src/linux_chrome.cpp` | 繪製與指標事件 |
| `linux/src/linux_menu.cpp` | 系統匣選單 |
| `linux/src/linux_settings.cpp` | 設定視窗 |
| `linux/src/linux_hoyolab.cpp` | 連動表單 |
| `linux/src/linux_hotkey.cpp` | 熱鍵與第二實例恢復 |
| `linux/src/main.cpp` | 啟動與主迴圈 |
| `windows/src/win_app.hpp` | `WinApp`／`WinHost` |
| `windows/src/win_host.cpp` | Host、分層視窗、繪製 |
| `windows/src/win_dialog.cpp` | 提示與 HoYoLAB 表單 |
| `windows/src/win_menu.cpp` | 系統匣選單 |
| `windows/src/win_input.cpp` | 視窗程序與熱鍵 |
| `windows/src/main_win.cpp` | 啟動與訊息迴圈 |

## 拆分理由

依單一職責與可測試邊界搬檔，方法本體不改。規則層本來就能在沒有 GTK／Win32／AppKit 主迴圈的情況下測。這次把 tick、移動、偏好、平台選單從上帝檔拿出來，之後改規則或改殼時比較不容易互相踩到。

沒有為了拆而加空殼轉接。macOS 跨檔仍用模組內 `internal`；驗證腳本本來就讀這些成員。

## 不變的外部契約

- 互動與台詞規則維持 0.9.4
- `pet.*`、`dialogue.txt`、`character.json`、`manifest.json`
- `--self-test`、`--version`
- 不減格、不新增外部依賴
