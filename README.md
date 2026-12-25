# 德蕾琪娜桌寵

**免費、非商業的《絕區零》同人桌寵，與官方無關。** 所有原作及第三方內容的權利歸各自權利人。權利人如不同意公開，我們會下架相關內容。[權利聲明與聯絡方式](#rights)

**[MIT 授權](LICENSE)只涵蓋本專案有權授權的原創程式碼。[美術、角色、預渲染影格等素材明確排除](macos/NOTICE.txt)。** 倉庫公開範圍含原始碼、素材、測試附件與歷史版本，尚未正式發行安裝包。 macOS 是首階段驗收平台，Windows 實機測試另行安排，Linux 為附帶維護。自動建置產物僅供開發驗證。[連動與隱私](#hoyolab-與隱私)

德蕾琪娜 3D **0.7.6** 是可坐在窗沿、在桌面活動的陪伴角色。角色由 3D 模型預渲染，以透明影格播放。macOS、Linux、Windows 共用 `macos/pack` 與 `macos/Extras`，內建 26 個動作 ID（含方向及姿勢變體），原始動畫每秒 15 格。版本號三平台都是 0.7.6。0.7.2 的視窗實體像素只在 Windows。0.7.3 讓 Windows 在畫面與系統匣沒有變化時不再重送。0.7.4 讓 Windows 用 DWM 可見外框對齊窗沿，並在既有提示底板上畫出文字。0.7.5 記錄 Windows 短程起停與資源數量。0.7.6 把 Windows 的呈現、提示尺寸與桌面座標收成可測試的純函式，判斷與上一版相同。長測仍未完成，免費測試版還沒有標成可公開。

核心陪伴、窗沿坐下、提醒與手動電量估算都可離線使用，不需帳號。HoYoLAB 絕區零電量同步是選用功能，macOS、Linux 與 Windows 都可連動、選擇伺服器（含歐服 `prod_gf_eu`）與解除連動。

[macOS 0.7.1](macos/README.md) 將常用影格的快取擴展到 108～216 pt。選單會優先顯示角色收起或無法點擊的原因，計時穿透會顯示剩餘分鐘。

## 0.7.6 平台一覽

| | macOS | Linux | Windows |
| --- | --- | --- | --- |
| 版本 | 0.7.6 | 0.7.6 | 0.7.6 |
| 架構與系統 | Apple Silicon，macOS 13 以上 | X11；GTK 3／Cairo／Xlib | Win32 x64；Windows 10 1703 以上或 Windows 11 |
| 建置 | `bash macos/build.sh` | `cd linux && ./build.sh` | 在 Linux 執行 `cd windows && sh build_win.sh` |
| 產物 | 專案根目錄 `德蕾琪娜3D.app` | `linux/dereqina-pet` | `windows/dist/DereqinaPet.exe`（須與 `pack`、`Extras` 同層） |
| 簽章 | 本機臨時簽章（ad-hoc），未公證 | 未簽章 | 未簽章 |
| 偏好 | `~/Library/Preferences/local.dereqina.pet3d.companion.plist` | `~/.config/dereqina-pet/settings.json` | `%APPDATA%\DereqinaPet\settings.json` |
| HoYoLAB 連動介面 | 有 | 有 | 有 |
| 設定介面 | 原生設定視窗 | GTK 設定視窗 | 系統匣選單與簡易設定對話框 |
| 再次啟動 | 叫出恢復控制 | 叫出恢復控制 | 叫出恢復提示 |

Linux 程式強制使用 X11 後端。Wayland 工作階段必須能走 XWayland；沒有 XWayland 時無法啟動。原生 Wayland 不在支援範圍。細節見各平台說明。

## 開始使用

先結束已在執行的舊行程，再依平台建置。

### macOS

需要 Apple Silicon、macOS 13 以上與 Xcode 命令列工具。

```bash
bash macos/build.sh
open ./德蕾琪娜3D.app
```

建置腳本已做免費的本機臨時簽章（ad hoc）。這份簽章無法驗證發行者身分，產物也未經 Apple 公證。

目前沒有正式下載包。日後提供測試版時，會隨下載檔公布 SHA-256。用 `shasum -a 256 "下載的檔案.zip"` 核對原始壓縮檔，請換成實際檔名。若不符就停止安裝。雜湊只能核對檔案是否一致，仍須確認來源。

若 macOS 無法驗證開發者，請先核對來源與建置內容。只有在確定信任這份 App 時，才依 [Apple 開啟 App 的說明](https://support.apple.com/zh-tw/102445) 操作。

1. 在 Finder 嘗試打開 App，若被擋下，關閉提示。
2. 前往「系統設定 → 隱私權與安全性」，找到該 App 的「強制打開」（部分版本顯示「仍要打開」），核對名稱後依系統提示確認。

若系統指出檔案已損毀、含惡意軟體或會傷害電腦，請停止開啟。請保留下載隔離保護。

控制入口：選單列圖示、角色右鍵選單、「設定…」。

完整步驟、測試與解除安裝見 [macos/README.md](macos/README.md)。

### Linux

```sh
sudo apt install g++ pkg-config libgtk-3-dev libx11-dev zlib1g-dev libcurl4-openssl-dev libsecret-1-dev
cd linux
./build.sh
./dereqina-pet
./install.sh
```

執行期需要 GTK 3、libX11、zlib、libcurl、libsecret。`./install.sh --autostart` 會另外寫入使用者自動啟動。

完整步驟見 [linux/README.md](linux/README.md)。

### Windows

在 Linux 交叉編譯：

```sh
sudo apt install g++ g++-mingw-w64-x86-64-posix binutils-mingw-w64-x86-64
cd windows
sh build_win.sh
```

把整個 `windows/dist/` 複製到 Windows。`DereqinaPet.exe` 必須與 `pack`、`Extras` 放在同一層。產物未做 Authenticode 簽章，SmartScreen 可能顯示「Windows 已保護您的電腦」，需自行確認來源後再執行。

完整步驟見 [windows/README.md](windows/README.md)。

## 操作、快捷鍵與恢復

- 拖到窗沿、看到導引線再放手即可坐下。頭頂空間不足時改坐內側。
- 點帽子、衣袖、身體或靴子有不同反應。macOS 上雙擊同一部位會伸懶腰，連點不同部位則分別回應。
- 滑鼠停在角色附近約 0.3 秒會出現懸停工具列。穿透生效時，角色、工具列與提示都不會攔截滑鼠。
- **全域快捷鍵預設未指定**，不會占用 `⌥⌘D`／`⌥⌘H`。可在設定或選單自行指定或清除。只有已指定且註冊成功的快捷鍵會出現在選單上。
- 角色被收起、穿透，或工具列與快捷鍵都不可用時，**再啟動一次程式**會叫出恢復控制。macOS 與 Linux 提供「顯示角色／恢復互動／查看生效規則／結束」。Windows 的再次啟動提示提供「顯示角色／恢復互動」；「查看生效規則」與「結束」在系統匣選單。

## HoYoLAB 與隱私

**不連動也能使用桌寵、提醒和手動電量估算。** 這是非官方工具，第三方存取可能涉及服務條款與帳號風險。請勿輸入密碼，或在截圖、Issues、私訊中提供 UID、Cookie 或 Token。

### macOS 何時會連線

在「設定 → 提醒」或選單列的「絕區零電量」可以控制連線。一次只能連動一個帳號。換帳號或切換保存方式前，請選「解除目前帳號」，核對遮罩 UID，再選「解除並清除」。

| 操作 | 會發生什麼 |
| --- | --- |
| 未連動、打開表單、手動估算 | 不會自動向 HoYoLAB 查詢。若已有連動，原帳號仍按排程同步 |
| 測試連線 | 立即送出一次請求。測試成功也不儲存 |
| 驗證並連動 | 立即送出請求，驗證成功才套用。勾選「僅本次連動」只在記憶體保留資料，退出後即解除 |
| 取消或關閉表單 | 取消正在驗證的請求，忽略晚到的回覆。已送出的資料無法撤回 |
| 已連動 | 通常約每 10 分鐘更新。手動重新整理或電量提醒到期也可能觸發查詢 |
| 完全離線（預設關閉） | 取消進行中的請求，停用驗證、手動及自動同步。保留連動和最後快照，手動估算、本機提醒及解除帳號仍可用 |
| 收起時停止同步（預設開啟） | 手動或定時收起、App 規則隱藏、遊戲避讓時暫停背景查詢。仍可手動重新整理。完全離線優先 |
| 解除永久連動 | 停止同步並清除本機連動資料。若鑰匙圈未清完，請到「設定 → 提醒」重試。這不會撤銷伺服器端憑證 |

驗證及同步透過 HTTPS 將角色 UID、伺服器及兩個 Cookie 欄位 `ltuid_v2`、`ltoken_v2` 送至 HoYoLAB 便箋介面 `sg-act-public-api.hoyolab.com`。可選亞服、台港澳、美服及歐服。詳細操作見 [macOS 連動說明](macos/README.md#keychain)。

### 桌面資料與儲存

macOS 可在 **設定 → 桌面 → 純桌面陪伴模式** 一鍵停止前景 App、行程路徑和其他視窗的偵測。開啟後保留滑鼠互動、跨螢幕移動和提醒，暫停 App 規則、窗沿吸附與遊戲／全螢幕避讓。**角色可能出現在遊戲、簡報或共享畫面中**，需要時請先手動收起。這個開關預設關閉，與「完全離線」分開設定。

| 資料 | 本機用途與保存方式 | 是否送給 HoYoLAB |
| --- | --- | --- |
| 游標位置與滑鼠按鍵狀態 | 命中、靠近、注視與拖曳，僅在記憶體使用 | 否 |
| 前景程式、行程路徑、視窗幾何 | 窗沿、避讓和規則判斷。自訂規則會保存程式識別碼與所選規則 | 否 |
| 視窗標題 | macOS 版不取用。Windows、Linux X11 版會讀取以辨識部分遊戲視窗 | 否 |
| 偏好、位置、熟悉度、提醒 | 存在各平台的本機偏好檔 | 否 |
| 角色 UID、伺服器、電量快照 | 永久連動存於本機偏好，macOS 僅本次連動留在記憶體 | 只送 UID 和伺服器 |
| 兩項 Cookie 憑證 | 永久連動使用 macOS 鑰匙圈、Linux Secret Service 或 Windows 認證管理員 | 主動驗證或同步時送出 |

macOS 版不要求螢幕錄製權限。只關閉全螢幕避讓時，遊戲辨識和窗沿互動仍可使用視窗位置。詳見[讀取時機與開關範圍](macos/README.md#隱私與本機資料)。桌寵沒有遙測或自動上傳截圖的功能。解除與移除方式見各平台說明。

## 看不到角色、點不到、影格包失敗

**看不到角色**  
先看選單列或系統匣。若角色被收起或正在避讓，再啟動一次程式，選「顯示角色」。遊戲或全螢幕避讓結束前，手動顯示不會強制叫回。

**無法點選**  
多半是滑鼠穿透仍生效。再啟動一次程式選「恢復互動」，或從選單列／系統匣關閉穿透。規則或安靜模式造成的穿透，需先改規則或離開該 App。

**外部影格包載入失敗**  
macOS 會先驗證整包，確認使用後才替換角色。若驗證失敗，可保留目前版本、重新選擇，或到「設定 → 支援 → 還原內建影格包」。[查看檔案大小、圖片尺寸與恢復方式](macos/README.md#影格包)

自備影格包須符合 `dereqina-3d-pack-v1`，並包含 `idle`、`walk`、`start`、`stop`、`sit`、`perch`、`rise`、`greeting`、`tuck`、`drowsy`、`look`、`stretch`。只有與內建 `macos/pack/manifest.json` 完全相同的包，才會再載入 `macos/Extras` 的互動姿勢。

<a id="rights"></a>
## 授權與素材權利

**本專案為個人同人創作，免費分享，未獲官方授權或背書。**

- **原作與素材**　© All rights reserved by miHoYo。《絕區零》、德蕾琪娜、角色設計、商標、模型及相關素材的權利歸 miHoYo／HoYoverse 及各原權利人。模型編輯署名為杏子酱Kyouko。其餘作品與智慧財產權歸各自權利人。作者不主張擁有這些權利。倉庫中的 `macos/pack`、`macos/Extras`、`assets/`、圖示、截圖與歷史版本均不因公開而另獲授權。請參閱[官方二次創作指引](https://www.hoyolab.com/article/30075725?lang=en-us)，另行確認各項素材與地區適用條件。
- **原創程式碼**　專案有權授權的原創程式碼、建置腳本與測試程式採用 [MIT License](LICENSE)。可依條款使用、修改、散布及商用，複製或散布全部或實質部分時須保留著作權及許可聲明。免費、非商業描述本同人專案的發行方式，不限制 MIT 所授予的程式碼權利。
- **排除範圍**　MIT 不涵蓋美術、角色、模型、材質、動作資料、預渲染影格、精靈圖、遮罩、圖示、截圖、商標及其他素材，包含 `macos/pack/`、`macos/Extras/`、`assets/` 的全部內容。素材即使嵌入程式、存在歷史版本或隨執行檔附送，仍受各自的權利條件約束。詳見 [NOTICE 開頭的授權範圍](macos/NOTICE.txt)。
- **第三方元件**　各自沿用原授權與署名。`shared/stb_image.h` 使用其原有的 MIT 或公有領域雙授權，詳見 [NOTICE](macos/NOTICE.txt)。

### 權利人聯絡與下架承諾

若任何原權利人不同意本專案使用或公開其內容，請在 [GitHub Issues](https://github.com/lamb-liver/dereqina-3d/issues/new) 指出受影響的檔案、作品及權利歸屬。請勿在公開留言貼出證件或私人資料。收到權利人反對通知後，作者會立即下架所管理的相關內容，必要時停止公開整個專案。作者無法代為刪除其他人已建立的副本。

三個平台均支援自備影格包。請只載入有權使用的素材。

## 持續整合

[CI 工作流程](.github/workflows/ci.yml) 會建置 macOS、Linux、Windows 的 0.7.6 產物。Linux 建置會跑主機測試與 `--self-test`；Windows 交叉編譯前會跑主機測試。

- [macOS 說明](macos/README.md)
- [Linux 說明](linux/README.md)
- [Windows 說明](windows/README.md)
- [第三方元件](macos/NOTICE.txt)
