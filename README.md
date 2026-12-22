# 德蕾琪娜桌寵

**免費、非商業的《絕區零》同人桌寵，與官方無關。** 所有原作及第三方內容的權利歸各自權利人。權利人如不同意公開，我們會下架相關內容。[權利聲明與聯絡方式](#rights)

**[MIT 授權](LICENSE)只涵蓋本專案有權授權的原創程式碼。[美術、角色、預渲染影格等素材明確排除](macos/NOTICE.txt)。** 倉庫公開範圍含原始碼、素材、測試附件與歷史版本，尚未正式發行安裝包。 macOS 是首階段驗收平台，Windows 實機測試另行安排，Linux 為附帶維護。自動建置產物僅供開發驗證。可先離線使用，無須提供帳號憑證。[Build 35 驗證紀錄](docs/build35/README.md)

德蕾琪娜 3D **0.6.0**（macOS Build 35）是可坐在窗沿、在桌面活動的陪伴角色。macOS、Linux、Windows 共用 `macos/pack` 與 `macos/Extras` 的預渲染影格；內建包合計 26 個不同的動作 ID（含方向及姿勢變體）。

核心陪伴、窗沿坐下、提醒與手動電量估算都可離線使用，不需帳號。HoYoLAB 絕區零電量同步是選用功能，macOS、Linux 與 Windows 都可連動、選擇伺服器（含歐服 `prod_gf_eu`）與解除連動。

## 0.6.0 平台一覽

| | macOS | Linux | Windows |
| --- | --- | --- | --- |
| 版本 | 0.6.0（35） | 0.6.0 | 0.6.0 |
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
- 點帽子、衣袖、身體或靴子有不同反應；雙擊伸懶腰。
- 滑鼠停在角色附近約 0.3 秒會出現懸停工具列。穿透生效時，角色、工具列與提示都不會攔截滑鼠。
- **全域快捷鍵預設未指定**，不會占用 `⌥⌘D`／`⌥⌘H`。可在設定或選單自行指定或清除。只有已指定且註冊成功的快捷鍵會出現在選單上。
- 角色被收起、穿透，或工具列與快捷鍵都不可用時，**再啟動一次程式**會叫出恢復控制。macOS 與 Linux 提供「顯示角色／恢復互動／查看生效規則／結束」。Windows 的再次啟動提示提供「顯示角色／恢復互動」；「查看生效規則」與「結束」在系統匣選單。

## HoYoLAB 與隱私

**連動是選用的。** 登入 Cookie 中的憑證屬於敏感資料。若無法確認程式來源、連動方式或使用條款，請使用離線功能與手動電量估算。請勿在 Issues、截圖、測試紀錄或私訊中提供 Cookie、Token 或密碼。

macOS Build 20 會區分鑰匙圈授權與 HoYoLAB 驗證失敗。儲存的憑證缺失或損壞時，請直接重新連動。升級後，舊連動需先到「設定 → 提醒」主動授權。取消不會觸發背景重試。也可選擇僅本次連動。[處理方式與測試](macos/README.md#keychain)


HoYoLAB 絕區零電量同步完全可選。未連動時，桌面陪伴、窗沿、提醒與手動輸入目前電量都可離線使用。

連動時，程式只向 `https://sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/note` 讀取便箋資料。可選伺服器為亞服 `prod_gf_jp`、台港澳 `prod_gf_sg`、美服 `prod_gf_us`、歐服 `prod_gf_eu`。UID 前綴只在尚未手動改選伺服器時作為建議，儲存一律採用下拉選單的最終選擇。憑證分別存在 macOS 鑰匙圈、Linux Secret Service 與 Windows 認證管理員，不寫入偏好檔。

| 資料 | 用途 | 存放位置 | 是否外傳 |
| --- | --- | --- | --- |
| 游標位置 | 靠近、注視、拖曳、工具列 | 只在記憶體 | 否 |
| 前景 App、行程路徑、視窗幾何 | 窗沿坐下、全螢幕／遊戲避讓、App 規則 | 只在記憶體 | 否 |
| 視窗標題 | Linux／Windows 用來辨識部分遊戲視窗 | 只在記憶體 | 否 |
| 偏好、位置、熟悉度、提醒 | 重開後還原 | 見上方各平台偏好路徑 | 否 |
| HoYoLAB UID、伺服器、電量快照 | 選用連動的狀態顯示 | 偏好檔 | 快照本身不外傳 |
| HoYoLAB `ltuid_v2`／`ltoken_v2` | 選用連動 | macOS 鑰匙圈服務 `local.dereqina3d.hoyolab`；Linux Secret Service 標籤 `Dereqina HoYoLAB`；Windows 認證管理員目標 `local.dereqina3d.hoyolab/ltuid_v2` 與 `…/ltoken_v2` | 僅在已連動時隨請求送給 HoYoLAB |
| 螢幕截圖、遙測、分析、崩潰回報 | 無此功能 | 不蒐集 | 否 |

程式不會把視窗標題、截圖或使用紀錄上傳到任何伺服器。開發用驗證腳本若在本機產生測試圖，與正式執行無關。

刪除方式見各平台說明的「解除連動與完整移除」。

## 看不到角色、點不到、影格包失敗

**看不到角色**  
先看選單列或系統匣。若角色被收起或正在避讓，再啟動一次程式，選「顯示角色」。遊戲或全螢幕避讓結束前，手動顯示不會強制叫回。

**無法點選**  
多半是滑鼠穿透仍生效。再啟動一次程式選「恢復互動」，或從選單列／系統匣關閉穿透。規則或安靜模式造成的穿透，需先改規則或離開該 App。

**外部影格包載入失敗**  
程式會保留目前角色，並提供「回到內建素材」（macOS 設定裡的按鈕文字是「還原內建影格包」）。自備影格包須符合 `dereqina-3d-pack-v1`，並包含 `idle`、`walk`、`start`、`stop`、`sit`、`perch`、`rise`、`greeting`、`tuck`、`drowsy`、`look`、`stretch`。只有與內建 `macos/pack/manifest.json` 完全相同的包，才會再載入 `macos/Extras` 的互動姿勢。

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

[CI 工作流程](.github/workflows/ci.yml) 會建置 macOS、Linux、Windows 的 0.6.0 產物。Linux 建置會跑主機測試與 `--self-test`；Windows 交叉編譯前會跑主機測試。

- [macOS 說明](macos/README.md)
- [Linux 說明](linux/README.md)
- [Windows 說明](windows/README.md)
- [第三方元件](macos/NOTICE.txt)
