# 德蕾琪娜桌寵

免費、非商業的《絕區零》同人桌寵，與官方無關。原作及第三方內容的權利歸各自權利人。權利人如不同意公開，會下架相關內容。[權利聲明與聯絡方式](#rights)

**[MIT 授權](LICENSE)只涵蓋本專案有權授權的原創程式碼。[美術、角色、預渲染影格等素材明確排除](macos/NOTICE.txt)。**

德蕾琪娜 3D **0.9.6** 是可坐在窗沿、在桌面活動的陪伴角色。角色是《絕區零》的德蕾琪娜・挽晝（Dracaene Sunbringer）。角色由 3D 模型預渲染，以透明影格播放。三平台共用 `macos/pack` 與 `macos/Extras`，內建 29 個動作 ID（含方向及姿勢變體），原始動畫每秒 15 格。站著時偶爾慢慢歪頭或繞側髮，坐在窗沿時偶爾歪頭。選單「角色包」可切換使用者放入的角色資料夾，規格見 [docs/character-pack.md](docs/character-pack.md)。

核心陪伴、窗沿坐下、提醒與手動電量估算都可離線使用。HoYoLAB 絕區零電量同步是選用功能。

**[下載已發行版本](https://github.com/lamb-liver/dereqina-3d/releases/latest)** · 展開 Assets，選擇符合平台的壓縮檔。檔名中的 `X.Y.Z` 以發行頁為準，可能與本頁原始碼版本不同。更新前請先結束舊行程。

| 平台 | 下載檔名 | 解壓後啟動 | 簽章 |
| --- | --- | --- | --- |
| Apple Silicon Mac | `Dereqina3D-macOS-arm64-X.Y.Z.zip` | 將 `德蕾琪娜3D.app` 移到「應用程式」後開啟 | 臨時簽章，未經 Apple 公證 |
| Linux X11 | `dereqina-pet-linux-X.Y.Z.tar.gz` | 在解壓目錄執行 `./dereqina-pet`，保留同層資源 | 未簽章 |
| Windows x64 | `DereqinaPet-windows-X.Y.Z.zip` | 解壓整個資料夾，執行 `DereqinaPet.exe`，保留同層的 `pack` 和 `Extras` | 未做 Authenticode 簽章 |

解壓前可用 macOS 的 `shasum -a 256 "檔名"`、Linux 的 `sha256sum "檔名"` 或 PowerShell 的 `Get-FileHash "檔名" -Algorithm SHA256`，對照發行頁該檔案的 SHA-256。若不符請停止。雜湊只能確認檔案一致，仍須確認下載來源。

## 平台

| | macOS | Linux | Windows |
| --- | --- | --- | --- |
| 版本 | 0.9.6 | 0.9.6 | 0.9.6 |
| 系統 | Apple Silicon，macOS 13 以上 | X11；GTK 3／Cairo／Xlib | Win32 x64；Windows 10 1703 以上或 Windows 11 |
| 建置 | `bash macos/build.sh` | `cd linux && ./build.sh` | 在 Linux 執行 `cd windows && sh build_win.sh` |
| 產物 | 專案根目錄 `德蕾琪娜3D.app` | `linux/dereqina-pet` | `windows/dist/DereqinaPet.exe`（須與 `pack`、`Extras` 同層） |
| 簽章 | 本機臨時簽章（ad-hoc），未公證 | 未簽章 | 未簽章 |
| 偏好 | `~/Library/Preferences/local.dereqina.pet3d.companion.plist` | `~/.config/dereqina-pet/settings.json` | `%APPDATA%\DereqinaPet\settings.json` |

Linux 只走 X11。Wayland 工作階段必須能走 XWayland。細節見各平台說明。

## 從原始碼建置

已下載平台壓縮檔的使用者可略過編譯步驟。

### macOS

需要 Apple Silicon、macOS 13 以上與 Xcode 命令列工具。

```bash
bash macos/build.sh
open ./德蕾琪娜3D.app
```

建置腳本會做本機臨時簽章。這份簽章無法驗證發行者身分，產物也未經 Apple 公證。

若 macOS 無法驗證開發者，請先核對來源與建置內容。只有在確定信任這份 App 時，才依 [Apple 開啟 App 的說明](https://support.apple.com/zh-tw/102445) 操作。

1. 在 Finder 嘗試打開 App，若被擋下，關閉提示。
2. 前往「系統設定 → 隱私權與安全性」，找到該 App 的「強制打開」（部分版本顯示「仍要打開」），核對名稱後依系統提示確認。

若系統指出檔案已損毀、含惡意軟體或會傷害電腦，請停止開啟。請保留下載隔離保護。

控制入口：選單列圖示、角色右鍵選單、「設定…」。完整步驟、測試與解除安裝見 [macos/README.md](macos/README.md)。

### Linux

```sh
sudo apt install g++ pkg-config libgtk-3-dev libx11-dev zlib1g-dev libcurl4-openssl-dev libsecret-1-dev
cd linux
./build.sh
./dereqina-pet
./install.sh
```

執行期需要 GTK 3、libX11、zlib、libcurl、libsecret。`./install.sh --autostart` 會另外寫入使用者自動啟動。完整步驟見 [linux/README.md](linux/README.md)。

### Windows

在 Linux 交叉編譯：

```sh
sudo apt install g++ g++-mingw-w64-x86-64-posix binutils-mingw-w64-x86-64
cd windows
sh build_win.sh
```

把整個 `windows/dist/` 複製到 Windows。`DereqinaPet.exe` 必須與 `pack`、`Extras` 放在同一層。產物未做 Authenticode 簽章，SmartScreen 可能顯示「Windows 已保護您的電腦」，需自行確認來源後再執行。完整步驟見 [windows/README.md](windows/README.md)。

## 操作

- 拖到窗沿、看到導引線再放手即可坐下。頭頂空間不足時改坐內側。
- 點貝雷帽、頭、衣袖、身體或靴子有不同反應。雙擊同一部位會伸懶腰。同區 3 秒內連點三次起，她可能輕輕應一聲，不會生氣。
- 滑鼠停在角色附近約 0.3 秒會出現懸停工具列。穿透生效時，角色、工具列與提示都不會攔截滑鼠。
- 全域快捷鍵預設未指定。可在設定或選單自行指定或清除。只有已指定且註冊成功的快捷鍵會出現在選單上。
- 角色被收起、穿透，或工具列與快捷鍵都不可用時，再啟動一次程式會叫出恢復控制。

### 對話氣泡

單擊貝雷帽、頭、肩、衣服或靴子，稍等系統的雙擊間隔，角色會在身旁回一句。雙擊仍是伸懶腰，不會先抱怨。同區 3 秒內第三次起的單擊，才可能改用輕微俏皮或裝傻的句子。摸頭、拖起、放下、坐穩、早安、離開後回來、提醒與電量回滿也會觸發短句。抓起、掙扎、抓久了、放下各有短句，但每次只依當下狀態說一句，不會把幾句排著播完。抓起已經說過，就不會再補一句掙扎。拖到窗沿坐下時說坐穩，不說放下。很快放下不會出現「抓太久」的意思。拖起後很快放下，通常只會看到第一句。早上 06:00–10:59 第一次見面會打招呼，同一天重開不重播。回來時若正好遇到提醒，先顯示提醒。

- 台詞依事件、時段與部位挑選。兩句至少間隔 6 秒，避開最近三句。提醒和電量資訊照常顯示。
- 氣泡不攔截滑鼠。角色旁沒有空間、正在避讓、安靜陪伴或啟用穿透時，略過互動台詞，不補播。
- 三平台共用隨版本附上的離線台詞。互動次數沿用本機的 `pet.contacts.v1`，選句不依互動次數或相處天數分級。

### 自訂台詞

右鍵點角色，選「對話台詞」→「開啟台詞檔…」。首次開啟會建立含 86 句的 UTF-8 純文字檔。直接修改或新增一行，行首加 `#` 可停用。儲存後選「重新載入台詞」。每行依序填入事件、時段、台詞，以半形直線分隔。

```text
head|*|嗯？怎麼了？
general|night|夜深了，早點休息吧。
#pat|day|陪我坐一會兒吧。
```

- 部位與動作可填 `beret`、`head`、`shoulder`、`coat`、`leftShoe`、`rightShoe`、`shoe`、`pat`、`lift`、`struggle`、`hold`、`drop`、`perch`、`repeat`。問候與提醒可填 `morning`、`return`、`rest`、`water`、`zzzBattery`、`full`。左右靴共用的備用句填 `shoe`，一般備用句填 `general`。`repeat` 只在同區 3 秒內第三次單擊起使用。`struggle` 只在抓起那句沒說出、而且還沒抓滿 6 秒時使用。`hold` 只在抓住滿 6 秒後使用。`return` 用在離開後回來。
- 時段可填 `*`（不限）、`morning`（06:00–10:59）、`day`（11:00–17:59）、`evening`（18:00–22:59）、`night`（23:00–05:59）。台詞不能含半形直線或控制字元，每句最多 96 位元組，約 32 個中文字，整份檔案最多 64 KiB。
- 自訂檔整份取代內建清單。建議保留多句一般台詞，若符合條件的句子都在最近三句內，該次不顯示。缺檔、格式錯誤或沒有啟用的句子時，整份改用內建台詞，原檔保留。
- 選「恢復內建台詞」後，重開仍使用內建句。要再使用自訂檔，選「重新載入台詞」。台詞僅存本機，更新或換回 0.9.3 都保留原檔。舊的自訂檔若沒有 `beret`、`repeat`、`struggle`、`hold` 或 `return`，對應情況會改用一般句。

檔案位置為 macOS 的 `~/Library/Application Support/Dereqina3D/dialogue.txt`、Windows 的 `%APPDATA%\DereqinaPet\dialogue.txt` 或 Linux 的 `~/.config/dereqina-pet/dialogue.txt`（依 `XDG_CONFIG_HOME` 調整）。

## HoYoLAB 與隱私

**不連動也能使用桌寵、提醒和手動電量估算。** 這是非官方工具，第三方存取可能涉及服務條款與帳號風險。請勿輸入密碼，或在截圖、Issues、私訊中提供 UID、Cookie 或 Token。

驗證及同步透過 HTTPS 將角色 UID、伺服器及 Cookie 欄位 `ltuid_v2`、`ltoken_v2` 送至 `sg-act-public-api.hoyolab.com`。可選亞服、台港澳、美服及歐服。詳細操作見 [macOS 連動說明](macos/README.md#keychain)。

macOS 可在 **設定 → 桌面 → 純桌面陪伴模式** 停止前景 App、行程路徑和其他視窗的偵測。開啟後角色可能出現在遊戲、簡報或共享畫面中。這個開關預設關閉，與「完全離線」分開設定。

| 資料 | 本機用途與保存方式 | 是否送給 HoYoLAB |
| --- | --- | --- |
| 游標位置與滑鼠按鍵狀態 | 命中、靠近、注視與拖曳，僅在記憶體使用 | 否 |
| 前景程式、行程路徑、視窗幾何 | 窗沿、避讓和規則判斷。自訂規則會保存程式識別碼與所選規則 | 否 |
| 視窗標題 | macOS 版不取用。Windows、Linux X11 版會讀取以辨識部分遊戲視窗 | 否 |
| 偏好、位置、互動次數、提醒 | 存在各平台的本機偏好檔 | 否 |
| 角色 UID、伺服器、電量快照 | 永久連動存於本機偏好，macOS 僅本次連動留在記憶體 | 只送 UID 和伺服器 |
| 兩項 Cookie 憑證 | 永久連動使用 macOS 鑰匙圈、Linux Secret Service 或 Windows 認證管理員 | 主動驗證或同步時送出 |

macOS 版不要求螢幕錄製權限。桌寵沒有遙測或自動上傳截圖的功能。

## 看不到角色、點不到、影格包失敗

**看不到角色**  
先看選單列或系統匣。若角色被收起或正在避讓，再啟動一次程式，選「顯示角色」。遊戲或全螢幕避讓結束前，手動顯示不會強制叫回。

**無法點選**  
多半是滑鼠穿透仍生效。再啟動一次程式選「恢復互動」，或從選單列／系統匣關閉穿透。規則造成的穿透，需先改規則或離開該 App。

**外部影格包載入失敗**  
載入失敗時會保留目前角色。可重新選擇，或回到內建素材。自備影格包須符合 `dereqina-3d-pack-v1`，並包含 `idle`、`walk`、`start`、`stop`、`sit`、`perch`、`rise`、`greeting`、`tuck`、`drowsy`、`look`、`stretch`。只有與內建 `macos/pack/manifest.json` 完全相同的包，才會再載入 `macos/Extras`。使用者角色包放在各平台的 `packs/` 目錄，壞包會退回內建德蕾琪娜。

<a id="rights"></a>
## 授權與素材權利

**本專案為個人同人創作，免費分享，未獲官方授權或背書。**

- **原作與素材**　© All rights reserved by miHoYo。《絕區零》、德蕾琪娜、角色設計、商標、模型及相關素材的權利歸 miHoYo／HoYoverse 及各原權利人。模型編輯署名為杏子酱Kyouko。其餘作品與智慧財產權歸各自權利人。作者不主張擁有這些權利。倉庫中的 `macos/pack`、`macos/Extras`、圖示、截圖與歷史版本均不因公開而另獲授權。先前路徑 `assets/` 裡的舊 2D 素材已從目前樹移除，歷史副本仍不另獲授權。請參閱[官方二次創作指引](https://www.hoyolab.com/article/30075725?lang=en-us)，另行確認各項素材與地區適用條件。
- **原創程式碼**　專案有權授權的原創程式碼、建置腳本與測試程式採用 [MIT License](LICENSE)。可依條款使用、修改、散布及商用，複製或散布全部或實質部分時須保留著作權及許可聲明。免費、非商業描述本同人專案的發行方式，不限制 MIT 所授予的程式碼權利。
- **排除範圍**　MIT 不涵蓋美術、角色、模型、材質、動作資料、預渲染影格、精靈圖、遮罩、圖示、截圖、商標及其他素材，包含 `macos/pack/`、`macos/Extras/` 的全部內容，以及歷史版本中曾放在 `assets/` 的舊素材。素材即使嵌入程式、存在歷史版本或隨執行檔附送，仍受各自的權利條件約束。詳見 [NOTICE 開頭的授權範圍](macos/NOTICE.txt)。
- **第三方元件**　各自沿用原授權與署名。`shared/stb_image.h` 使用其原有的 MIT 或公有領域雙授權，詳見 [NOTICE](macos/NOTICE.txt)。

### 權利人聯絡與下架承諾

若任何原權利人不同意本專案使用或公開其內容，請在 [GitHub Issues](https://github.com/lamb-liver/dereqina-3d/issues/new) 指出受影響的檔案、作品及權利歸屬。請勿在公開留言貼出證件或私人資料。收到權利人反對通知後，作者會立即下架所管理的相關內容，必要時停止公開整個專案。作者無法代為刪除其他人已建立的副本。

三個平台均支援自備影格包。請只載入有權使用的素材。

## 其他說明

- [macOS 說明](macos/README.md)
- [Linux 說明](linux/README.md)
- [Windows 說明](windows/README.md)
- [第三方元件](macos/NOTICE.txt)
- [發行與回退規則](docs/release.md)
- [路線圖](docs/roadmap.md)
- [渲染規格](docs/render-spec.md)
- [角色筆記](docs/character-notes.md)
- [動作合理性檢查](docs/audit-motion.md)
- [0.7.7 計畫](docs/plan-0.7.7.md)
- [0.8.0 計畫](docs/plan-0.8.0.md)
- [0.8.1 計畫](docs/plan-0.8.1.md)
- [0.8.2 計畫](docs/plan-0.8.2.md)
- [0.8.4 計畫](docs/plan-0.8.4.md)
- [0.8.5 計畫](docs/plan-0.8.5.md)
- [0.8.6 計畫](docs/plan-0.8.6.md)
- [0.8.7 計畫](docs/plan-0.8.7.md)
- [0.8.8 計畫](docs/plan-0.8.8.md)
- [0.8 線審查](docs/review-0.8.md)
- [0.9 計畫](docs/plan-0.9.md)
- [0.8.3 動作候選](docs/motion-candidates-0.8.3.md)
- 回退到指定版本見 [docs/release.md](docs/release.md)
- [CI](.github/workflows/ci.yml)
