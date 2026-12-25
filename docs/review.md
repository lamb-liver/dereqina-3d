# 德蕾琪娜 3D 0.7.6 實測與挑剔評析

日期：2026-12-25  
環境：Ubuntu 24.04.5 x86_64，4 核，這台不是 Mac，也不是 Windows 實機。  
驗收清單：見 [acceptance.md](acceptance.md)。原清單的 R01 已依擁有者決定整項拿掉，本文不把它當失敗。

先講結論：Linux 能編、能跑、冒煙測試過了。Windows 能在 Linux 交叉編譯，Wine 能跑自測和短程視窗。macOS 這台完全編不起來。真正擋出貨的是連動加固不足、臨時簽章、隱私清單、正式包，以及一堆還沒在真桌面跑過的 P0。Cookie 連動本身依擁有者決定保留。程式不是玩具，但發行衛生還停在「開發機產物」。

## 1. 這次實際跑了什麼

| 項目 | 結果 |
| --- | --- |
| Linux `sh linux/build.sh` | 通過。約 28.6 秒。`host_tests` 與 `--self-test` 皆 PASS，26 個動作，版本 0.7.6 |
| Linux `--version` / `--check-masks` | 通過 |
| Linux X11 冒煙 `tests/smoke_x11.sh` | 通過。透明角穿透、身體命中、假遊戲視窗、行程結束碼 0 |
| Linux XFCE 桌面 `:1` 短跑 8 秒 | 視窗出現，角色可見，結束碼 0 |
| Linux 啟動到視窗出現 | 單次 0.321 秒 |
| Linux 自由活動約 10 秒 | RSS 約 158 → 203 MiB；單核 CPU 約 4.5% |
| Windows `sh windows/build_win.sh` | 通過。約 32.4 秒。主機測試 PASS，PE 只匯入系統 DLL，exe 1.4 MiB |
| Wine `--version` / `--self-test` | 通過 |
| Wine `--quit-after 6` | 行程結束碼 0。tick p50 32.9 ms。畫面上看得到角色，但中文是缺字方框 |
| macOS `build.sh` / `verify.sh` / Swift 測試 | **跳過**。沒有 `swiftc`、`codesign`、AppKit |
| `macos/verification/pack-check.py` | **跳過**。找不到 `德蕾琪娜3D.app` |
| cppcheck | 無錯誤級問題。有 style／performance 雜訊，以及 `stb_image.h` 的 `-Wunused-value` |
| 主線 CI `2a601de` | GitHub 上 macOS／Linux／Windows 作業成功。Release 作業因不是 tag 而跳過 |

素材體積：`macos/pack` 27 MiB（636 張 288×312 PNG），`macos/Extras` 34 MiB（764 張）。Windows `dist/` 含素材共 61 MiB。先前 `assets/Resources` 有 7.9 MiB 舊 2D 圖；這次已刪，因為三平台建置、CI 與打包都不讀它們。

歷史 macOS 數字只能當舊紀錄，不能當這次量測：`docs/實測/啟動.csv` 可操作中位大約 484 ms；`docs/build35/README.md` 三分鐘樣本 RSS 中位約 250 MiB。

## 2. 驗收清單怎麼改

原文件不在倉庫裡，已把修訂版寫成 [acceptance.md](acceptance.md)。

拿掉且視為已滿足的項目：M01、M03、M04、M05、M07、M08、M09、N01、N03、N04、N06、A12。理由寫在驗收清單，不在這裡重複長篇。

R01 整項刪除，不列剩餘工作。

## 3. 還很難看的地方

### 3.1 發行根本還沒開始（R03、Q01、Q02）

`macos/src/Info-pet.plist` 的 Bundle ID 仍是 `local.dereqina.pet3d.companion`。`macos/build.sh` 第 29 行仍是 `codesign --force --sign -`。這不是「測試版簽一下」，這是 Gatekeeper 會擋、升級路徑會漂、鑰匙圈 ACL 會跟著簽章身分跑掉的組合。

CI 更誇張：原始碼已經 0.7.6，`.github/workflows/ci.yml` 和 `macos/build_p0.sh` 的產物名稱卻還叫 `0.7.1`。下載的人若只看檔名，會以為拿到舊版。這次 PR 把檔名改到 0.7.6，但正式包、公證、另一台 Mac 仍然沒有。

Windows 沒簽 Authenticode。Linux 沒簽。README 有寫，這點誠實，但「誠實的未發行」還是不能當發行。

### 3.2 Cookie 連動要留，但不能這樣攤在畫面上（R02）

擁有者需要保留 `ltuid_v2`／`ltoken_v2` 連動。這不再是「公開版拿掉」的項目，而是加固項。

`macos/src/HoYoLAB.swift`、Linux `linux/src/main.cpp` 與 Windows `windows/src/main_win.cpp` 都會把這兩個欄位送到 HoYoLAB。macOS 表單有風險說明，而且不預填鑰匙圈。Linux 第 822–823 行、Windows 第 821–822 行卻會把已存憑證填回輸入框。螢幕分享時這就是把 token 攤開。Linux 提示也比 macOS 短，沒把「會送出什麼、可改手動估算」講完。

儲存位置本身方向是對的：macOS 鑰匙圈、Linux Secret Service、Windows 認證管理員。解除連動入口也在。缺的是三平台同一套同意文字、表單不回填、解除失敗可重試且畫面保持空白。

`shared/energy.cpp` 的 `hoyolabDS` 用沒有播種的 `std::rand()`。這可以留到後續，不擋「保留連動」這個決定。

### 3.3 隱私說明有了，系統要的清單沒有（R04）

README 的資料表比很多桌寵完整。可是整個倉庫搜不到 `PrivacyInfo.xcprivacy`。UserDefaults 用了一堆，必要理由 API 沒盤點。支援頁 `SettingsWindow.swift` 第 376–387 行只講版本、移除前提、恢復控制，沒有刪除入口總表，也沒有回報預覽。R06 因此還在。

### 3.4 常駐成本：Linux 這 10 秒就不便宜（P02、P03）

單次樣本：啟動後 RSS 從約 158 MiB 爬到約 203 MiB，CPU 單核 4.5%。角色才 144×156，素材卻是 288×312 的 1400 張 PNG。Linux 自測寫 `cached=4/4`，代表啟動後很快把常用片段解出來。這可以理解，但 200 MiB 對一隻桌寵仍然難看。舊 macOS 紀錄 RSS 中位 250 MiB，同一量級。

沒有 8 小時曲線，所以我不會喊洩漏。我也絕不會喊省電。

Windows 在 Wine 裡 tick 大約 33 ms，也就是 30 Hz 量級。素材 15 fps，排程卻更勤。這不一定錯，但 CPU 帳要算在這裡，不要只看角色換格。

### 3.5 動畫是預渲染影格，不是即時 3D（A 系列）

README 寫「3D」，執行時播的是 PNG。可以，但不要讓人以為有即時骨架、布料碰撞。macOS 說明自己也寫了「沒有即時布料碰撞」。

這次沒有 macOS 畫面，所以 A01–A11、A13、A14 全部維持未測。舊文件裡坐姿銜接 11% 輪廓差、左右靴狀態都叫「看看靴子」，那些是複查順序，不是這次的新證據。

Wine 截圖裡角色看得到，Linux XFCE 也看得到。這只證明透明視窗能畫出來。

### 3.6 選單比舊清單乾淨，但仍是工程師選單（M06、M10、M11）

狀態列第一層已經有「立即收起」和「滑鼠穿透」，右鍵坐姿也有「留在這個窗沿」。這比舊清單描述的「暫時收起只有 10／30／60 分鐘」好。

剩下的是手感：工具列 0.3 秒才出現，對，但 144×32 的自繪列在 144 pt 角色頭上很容易擋臉。輔助使用有 toolbar 角色與按鈕名稱，沒有 VoiceOver 實測就不要寫「可無障礙使用」。

升級路徑仍會把舊安裝寫回 `⌥⌘D`／`⌥⌘H`（`CompanionHotkeys.swift` 第 37–40 行）。測試證明它們會被標成衝突且不顯示在選單。新安裝沒這問題，舊使用者第一次升級仍可能看到衝突說明。這不是 M01 的新安裝失敗，但是升級噪音。

### 3.7 程式結構：拆過，主檔還是太大（P07）

macOS 已拆出選單、熱鍵、影格包、排程，但 `pet-main.swift` 仍 3103 行。Linux 單檔 1369 行，Windows 單檔 1422 行，共用行為 1910 行。能跑，不代表好改。沒有量測依據就重寫引擎是浪費；繼續把狀態列、命中、提醒塞回主檔也是浪費。

### 3.8 建置與倉庫衛生

- `macos/NOTICE.txt` 先前還寫 0.7.1。法律聲明可以不跟版號綁死，但寫錯過一次就會再錯。
- 舊 `assets/Resources` 已刪。授權文字改為涵蓋歷史副本，避免刪檔後聲明出現空洞。
- `windows/res/DereqinaPet.rc` 與 `linux/dereqina-pet.desktop` 先前還寫 0.7.1，這次先對齊 0.7.6。
- Linux 產物未 strip，568 KiB，還好。真正肥的是素材。
- `stb_image.h` 在 `-Wall -Wextra` 下噴 unused-value。第三方標頭可以關警告，不要讓每次建置都像沒編過。
- CI 的 macOS 作業沒跑 `--startup`、`--dialog`、`--desktop`、`--recovery`。控制器回歸有跑，桌面命中沒跑。Q03 因此只能算部分做到。
- `docs/build35/README.md`、`docs/修復摘要.md`、`docs/實機與需求.md` 是舊實驗筆記。可以留在 docs，不要再塞回 README。

### 3.9 安全細節

- macOS 網路層拒絕轉址、不用 Cookie 儲存，這點合格。
- Linux libcurl 沒看到 `CURLOPT_FOLLOWLOCATION`，預設不跟隨，尚可。
- 影格包有路徑與容量上限，失敗會留舊包。這是少數做對的地方。
- 單一實例：macOS 用檔案鎖，Linux 用 `flock`，Windows 用 mutex。方向對，跨路徑舊版仍要實測（R05）。

### 3.10 這次沒能驗證、所以不准寫進宣傳的事

- macOS 13 真機、Intel、雙螢幕、120 Hz、VoiceOver、觸控板。
- 穿透 30 次計數、遊戲誤點、簡報曝光。
- 8 小時記憶體、電池。
- Windows DPI、系統匣重啟、認證管理員。
- Wine 缺字不能拿來說 Windows 中文壞掉。

## 4. 優先修復

### P0

1. **加固 Cookie 連動，不要拿掉。** Linux／Windows 表單停止回填已存憑證；三平台同意文字講清楚會送出什麼；解除要好找、失敗可重試。對應 R02。
2. **選定正式 Bundle ID 與簽署。** 停止用 `local.*` + ad-hoc 當發行方案。對應 R03、Q01。
3. **補隱私清單與支援頁。** 加上 `PrivacyInfo.xcprivacy`，App 內提供隱私、卸載、解除連動。對應 R04、R06。
4. **在真 macOS 跑隱藏自救、穿透、焦點、全螢幕、窗沿。** 對應 M02、I01–I04、R05。沒跑完就不要說桌寵不擋工作。
5. **Q08：把未測項跑完再談出貨。** CI 綠燈只代表編得過。
6. **之後每次更新都升版並附回退方法。** 見 [release.md](release.md)。

### P1

1. 量 Linux／macOS 啟動後 10 分鐘的 RSS 與 CPU，先查 200 MiB 從哪裡來。對應 P02、P03。
2. 把 `--desktop`、`--startup`、`--dialog` 放進 macOS CI，或至少在發行前固定跑。對應 Q03。
3. 實看工具列是否擋臉、VoiceOver 能否完成收起／穿透／退出。對應 M06、M10。
4. 重跑錯過提醒與滿電誤報的組合。對應 N02、N05。
5. 外部包在磁碟消失、權限撤銷時的回復。對應 P06。
6. 0.7.7 範圍見 [plan-0.7.7.md](plan-0.7.7.md)。

### P2

1. 升級時不要再寫入 `⌥⌘D`／`⌥⌘H`，直接清掉並提示重設。
2. 第三方標頭的編譯警告關掉。
3. `hoyolabDS` 不要再用未播種的 `std::rand()`。
4. 主檔繼續按問題拆，先加量測，不先換引擎。對應 P07。
5. 新手五人測試、日夜觀察、符號與陰影實看。對應 M12、A15、A16。

## 5. 這次改了什麼

主要交付是文件，不是重寫桌寵。

- 精簡根目錄與三平台 README，拿掉逐版沿革與重複行銷，保留安裝、操作、隱私、授權與下架方式。
- 新增本評析與修訂後的驗收清單。
- 刪除未使用的 `assets/Resources` 舊 2D 素材。
- 小修正：`macos/NOTICE.txt`、CI、`build_p0.sh`、Windows 資源檔與 Linux 桌面說明的版號對齊 0.7.6。
- 寫入發行／回退規則，以及 0.7.7 計畫。R02 改為保留連動並加固。

沒有改角色行為、連動協定或簽章程式。那些留給 0.7.7 或更後面。
