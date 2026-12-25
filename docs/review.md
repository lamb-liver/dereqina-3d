# 德蕾琪娜 3D 0.7.6 實測與挑剔評析

日期：2026-12-25  
環境：Ubuntu 24.04.5 x86_64，4 核，這台不是 Mac，也不是 Windows 實機。  
驗收清單：見 [acceptance.md](acceptance.md)。原清單的 R01 已依擁有者決定整項拿掉，本文不把它當失敗。

先講結論：Linux 能編、能跑、冒煙測試過了。Windows 能在 Linux 交叉編譯，Wine 能跑自測和短程視窗。macOS 這台完全編不起來。這是個人同人專案。還值得先處理的是 Cookie 憑證不要回填到表單、記憶體偏高，以及換版時要能退回。臨時簽章、隱私清單、商店頁、完整矩陣不再當成同人發行門檻。Cookie 連動本身依擁有者決定保留。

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

R01 整項刪除。Q02 依擁有者決定維持現況。其餘企業級門檻也從驗收清單拿掉，完整名單見 [acceptance.md](acceptance.md)。

## 3. 還很難看的地方

### 3.1 自建可以，但版號不要說謊

同人自建用臨時簽章可以接受，README 也寫了。先前 CI 產物、Windows 資源檔、Linux 桌面說明還停在 0.7.1，這次已對齊 0.7.6。之後每次更新仍要升版並寫回退，見 [release.md](release.md)。

### 3.2 Cookie 連動要留，但不能這樣攤在畫面上（R02）

擁有者需要保留 `ltuid_v2`／`ltoken_v2` 連動。這不再是「公開版拿掉」的項目，而是加固項。

`macos/src/HoYoLAB.swift`、Linux `linux/src/main.cpp` 與 Windows `windows/src/main_win.cpp` 都會把這兩個欄位送到 HoYoLAB。macOS 表單有風險說明，而且不預填鑰匙圈。Linux 第 822–823 行、Windows 第 821–822 行卻會把已存憑證填回輸入框。螢幕分享時這就是把 token 攤開。Linux 提示也比 macOS 短，沒把「會送出什麼、可改手動估算」講完。

儲存位置本身方向是對的：macOS 鑰匙圈、Linux Secret Service、Windows 認證管理員。解除連動入口也在。缺的是三平台同一套同意文字、表單不回填、解除失敗可重試且畫面保持空白。

`shared/energy.cpp` 的 `hoyolabDS` 用沒有播種的 `std::rand()`。這可以留到後續，不擋「保留連動」這個決定。

### 3.3 隱私

README 已有資料表與移除步驟。對這個同人專案，這樣就夠用。

### 3.4 常駐成本：Linux 這 10 秒就不便宜（P02、P03）

單次樣本：啟動後 RSS 從約 158 MiB 爬到約 203 MiB，CPU 單核 4.5%。角色才 144×156，素材卻是 288×312 的 1400 張 PNG。Linux 自測寫 `cached=4/4`，代表啟動後很快把常用片段解出來。這可以理解，但 200 MiB 對一隻桌寵仍然難看。舊 macOS 紀錄 RSS 中位 250 MiB，同一量級。

沒有 8 小時曲線，所以我不會喊洩漏。我也絕不會喊省電。

Windows 在 Wine 裡 tick 大約 33 ms，也就是 30 Hz 量級。素材 15 fps，排程卻更勤。這不一定錯，但 CPU 帳要算在這裡，不要只看角色換格。

### 3.5 動畫是預渲染影格，不是即時 3D（A 系列）

README 寫「3D」，執行時播的是 PNG。可以，但不要讓人以為有即時骨架、布料碰撞。macOS 說明自己也寫了「沒有即時布料碰撞」。

這次沒有 macOS 畫面。角色怎麼動、接不接得順、看起來可不可愛，仍是主方向，只是用同人級的實看，不做成企業矩陣。

Wine 截圖裡角色看得到，Linux XFCE 也看得到。這只證明透明視窗能畫出來。

### 3.6 選單比舊清單乾淨，但仍是工程師選單（M06、M10、M11）

狀態列第一層已經有「立即收起」和「滑鼠穿透」，右鍵坐姿也有「留在這個窗沿」。這比舊清單描述的「暫時收起只有 10／30／60 分鐘」好。

VoiceOver 全套不列入同人門檻。工具列若蓋住臉，仍算動作與畫面問題。

升級路徑仍會把舊安裝寫回 `⌥⌘D`／`⌥⌘H`（`CompanionHotkeys.swift` 第 37–40 行）。測試證明它們會被標成衝突且不顯示在選單。新安裝沒這問題，舊使用者第一次升級仍可能看到衝突說明。這不是 M01 的新安裝失敗，但是升級噪音。

### 3.7 程式結構：拆過，主檔還是太大（P07）

`pet-main.swift` 仍 3103 行。能跑就先不要為了拆檔而拆檔。

### 3.8 建置與倉庫衛生

- `macos/NOTICE.txt` 先前還寫 0.7.1。法律聲明可以不跟版號綁死，但寫錯過一次就會再錯。
- 舊 `assets/Resources` 已刪。授權文字改為涵蓋歷史副本，避免刪檔後聲明出現空洞。
- `windows/res/DereqinaPet.rc` 與 `linux/dereqina-pet.desktop` 先前還寫 0.7.1，這次先對齊 0.7.6。
- Linux 產物未 strip，568 KiB，還好。真正肥的是素材。
- `stb_image.h` 在 `-Wall -Wextra` 下噴 unused-value。第三方標頭可以關警告，不要讓每次建置都像沒編過。
- CI 已能建置三平台。同人專案不要求把所有桌面測試都塞進 CI。
- `docs/build35/README.md`、`docs/修復摘要.md`、`docs/實機與需求.md` 是舊實驗筆記。可以留在 docs，不要再塞回 README。

### 3.9 安全細節

- macOS 網路層拒絕轉址、不用 Cookie 儲存，這點合格。
- Linux libcurl 沒看到 `CURLOPT_FOLLOWLOCATION`，預設不跟隨，尚可。
- 影格包有路徑與容量上限，失敗會留舊包。這是少數做對的地方。
- 單一實例：macOS 用檔案鎖，Linux 用 `flock`，Windows 用 mutex。換版後仍應只有一個角色。

### 3.10 這次沒能驗證的事

- macOS 桌面操作。
- Windows 實機。
- Wine 缺字不能拿來說 Windows 中文壞掉。

## 4. 優先修復

### P0

1. **加固 Cookie 連動，不要拿掉。** Linux／Windows 表單停止回填已存憑證；同意文字講清楚會送出什麼；解除失敗可重試。對應 R02。
2. **之後每次更新都升版並附回退方法。** 見 [release.md](release.md)。
3. **確認開關、重開、解除安裝不會留下兩個角色或清不掉的憑證。** 對應 R05。

### P1

1. 查 Linux 這次看到的記憶體上升，以及閒置 CPU。對應 P02、P03。
2. 壞掉的外部影格包不要讓程式當掉。對應 P06。
3. 0.7.7 只做升版、回退與連動加固。見 [plan-0.7.7.md](plan-0.7.7.md)。

### P2

1. 升級時不要再寫入 `⌥⌘D`／`⌥⌘H`。
2. 第三方標頭的編譯警告關掉。
3. `hoyolabDS` 不要再用未播種的 `std::rand()`。

## 5. 這次改了什麼

主要交付是文件，不是重寫桌寵。

- 精簡根目錄與三平台 README，拿掉逐版沿革與重複行銷，保留安裝、操作、隱私、授權與下架方式。
- 新增本評析與修訂後的驗收清單。
- 刪除未使用的 `assets/Resources` 舊 2D 素材。
- 小修正：`macos/NOTICE.txt`、CI、`build_p0.sh`、Windows 資源檔與 Linux 桌面說明的版號對齊 0.7.6。
- 寫入發行／回退規則，以及 0.7.7 計畫。R02 改為保留連動並加固。
- 驗收清單改成同人專案的輕量標準，拿掉企業級門檻。

沒有改角色行為、連動協定或簽章程式。那些留給 0.7.7 或更後面。
