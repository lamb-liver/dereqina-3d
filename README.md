<div align="center">

<img src="docs/實測/wave-3.png" width="104" alt="德蕾琪娜向你揮手">

# 桌寵

**Desktop Pet**

[![最新正式版](https://img.shields.io/github/v/release/lamb-liver/desktop-pet?label=Release&color=41644a)](https://github.com/lamb-liver/desktop-pet/releases/latest)
[![支援 macOS、Windows 和 Linux](https://img.shields.io/badge/macOS%20%C2%B7%20Windows%20%C2%B7%20Linux-364152)](#install)
[![累計下載次數](https://img.shields.io/github/downloads/lamb-liver/desktop-pet/total?label=Downloads)](https://github.com/lamb-liver/desktop-pet/releases)
[![CI 狀態](https://github.com/lamb-liver/desktop-pet/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/lamb-liver/desktop-pet/actions/workflows/ci.yml)

</div>

把《絕區零》的德蕾琪娜・挽晝（Dracaene Sunbringer）拖到視窗上緣，等導引線出現再放手，她就會坐在窗沿陪你。點點她的貝雷帽，或讓她在遊戲電量回滿時提醒你。

**[下載與安裝](#install)** · [最近更新](#updates) · [開發進度](#development) · [效能實測](#performance) · [自訂台詞](#dialogue) · [角色包](#pack) · [HoYoLAB 與隱私](#privacy) · [常見問題](#help)

> 本專案是免費、非商業的《絕區零》同人創作，與官方無關。<br>
> [MIT 授權](LICENSE)僅涵蓋本專案有權授權的原創程式碼，角色及美術素材除外。[完整權利聲明與聯絡方式](#rights)

<div align="center">

<img src="docs/desktop-macos.gif" width="520" alt="依序點左右靴、拖起德蕾琪娜左右晃動、放手落地，再拖到導引線上坐穩">

*v0.9.9 動作預覽 · 約 18 秒。以 macOS AppKit 測試視窗模擬點擊和拖曳，錄下桌寵實際播放的畫面。*

</div>

## 第一次見面，試試這三個動作

| 試試看 | 她會怎麼回應 | 氣泡台詞範例 |
| --- | --- | --- |
| 拖到視窗上緣，看到導引線再放手 | 她會坐穩。頭頂空間不夠時，會改坐在視窗內側 | 「你慢慢忙，我在這兒陪你。」 |
| 輕點貝雷帽 | 稍等一下，她可能會聊起自己的帽子 | 「你是在看我的帽子嗎？」 |
| 點一下左靴，再試試右靴 | 左右腳各有自己的反應，也有共用台詞 | 「要往左邊走嗎？」 |

雙擊同一部位，她會伸個懶腰。她偶爾也會主動和你打招呼。

<details>
<summary>什麼時候會說話？連點、拖曳和早安問候怎麼觸發？</summary>

- 兩句對話至少間隔 **6 秒**，並避開最近三句。氣泡不會擋住滑鼠。
- 開啟安靜陪伴或穿透時、角色正在避讓或身旁空間不足時，互動台詞會略過，提醒照常顯示。
- 3 秒內單擊同一部位，從第三次起，可能出現不同的回應。雙擊仍會伸懶腰。
- 抓起、掙扎、抓久了和放下各有台詞。一次拖曳只說一句，已經說過就不補播。拖到窗沿時，若還沒說話，會優先使用坐穩的台詞。
- 早上 06:00–10:59 第一次見面會打招呼，同一天重開不重播。離開後回來若碰上提醒，會先顯示提醒。
- 選句依事件、時段與部位決定，與互動次數及相處天數無關。

</details>

## 在桌面上陪你

跟著上方動圖試試這次更新的六段動作。

| 動圖時間 | 操作 | 觀察重點 |
| --- | --- | --- |
| 0–6 秒 | 先點一隻靴子，等她站穩再點另一隻 | 看她分別抬起左右腳 |
| 6–10 秒 | 抓起來停一下，再快速左右拖曳 | 她先扭動身體，拖快時頭髮和衣襬會跟著飄動 |
| 10–12 秒 | 在空中放手 | 看她從懸空轉為下落，再站穩 |
| 12–18 秒 | 拖到視窗上緣，等導引線亮起再放手 | 她會調整姿勢，在窗沿坐穩 |

- **動作與對話**　她會散步、歪頭、繞側髮，偶爾伸個懶腰。內建 29 個動作，含方向與姿勢變體。摸摸她的頭，或離開一陣子再回來，都可能看到不同的問候。
- **《絕區零》電量提醒**　輸入目前電量就能離線估算回滿時間，也可選用 [HoYoLAB 連動](#privacy)。休息和喝水提醒都不需要帳號。
- **工作與遊戲**　滑鼠靠近約 0.3 秒就會顯示工具列。開啟穿透後，可以直接點她身後的視窗。玩遊戲或進入全螢幕時，她也能自動避讓。
- **個人化**　可以改寫[對話台詞](#dialogue)、[切換角色包](#pack)，或指定全域快捷鍵。快捷鍵預設留空，註冊成功後才會顯示在選單上。

<a id="install"></a>
## 下載與安裝

下表提供 **v0.9.9 正式版**。此版本仍顯示舊名稱「德蕾琪娜 3D」。更新前先結束舊版桌寵，再解壓完整的新版資料夾。

| 系統需求與平台指南 | 下載檔案 | 解壓後啟動 |
| --- | --- | --- |
| [macOS 13 以上](macos/README.md) · Apple Silicon | [Dereqina3D-macOS-arm64-0.9.9.zip](https://github.com/lamb-liver/desktop-pet/releases/download/v0.9.9/Dereqina3D-macOS-arm64-0.9.9.zip) | 將 `德蕾琪娜3D.app` 移到「應用程式」後開啟 |
| [Windows 10 1703 以上或 11](windows/README.md) · x64 | [DereqinaPet-windows-0.9.9.zip](https://github.com/lamb-liver/desktop-pet/releases/download/v0.9.9/DereqinaPet-windows-0.9.9.zip) | 解壓整個資料夾，保留同層的 `pack`、`Extras` 與 `fonts`，執行 `DereqinaPet.exe` |
| [Linux](linux/README.md) · X11 | [dereqina-pet-linux-0.9.9.tar.gz](https://github.com/lamb-liver/desktop-pet/releases/download/v0.9.9/dereqina-pet-linux-0.9.9.tar.gz) | 保留同層資源，在解壓目錄執行 `./dereqina-pet` |

macOS 版採臨時簽章，未經 Apple 公證。Windows 和 Linux 版未簽章，Windows SmartScreen 可能顯示警告。Linux 需要 X11，Wayland 工作階段需提供 XWayland。

<a id="macos"></a>
<details>
<summary>如何核對下載檔？macOS 無法驗證開發者時怎麼辦？</summary>

解壓前可用 macOS 的 `shasum -a 256 "檔名"`、Linux 的 `sha256sum "檔名"` 或 PowerShell 的 `Get-FileHash "檔名" -Algorithm SHA256`，對照[發行頁](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.9)該檔案的 SHA-256。若不符請停止。雜湊只能確認檔案一致，仍須確認下載來源。

若 macOS 無法驗證開發者，請先核對來源與建置內容。只有在確定信任這份 App 時，才依 [Apple 開啟 App 的說明](https://support.apple.com/zh-tw/102445) 操作。

1. 在 Finder 嘗試打開 App，若被擋下，關閉提示。
2. 前往「系統設定 → 隱私權與安全性」，找到該 App 的「強制打開」（部分版本顯示「仍要打開」），核對名稱後依系統提示確認。

若系統指出檔案已損毀、含惡意軟體或會傷害電腦，請停止開啟。請保留下載隔離保護。

</details>

<a id="updates"></a>
<details>
<summary><strong>v0.9.9 動作預覽與 v0.9.8 正式版</strong></summary>

**v0.9.9 預覽**　更新左靴、右靴、抓起扭動、吹風、空中放手與窗沿坐下的銜接動作，沿用原本的操作方式。[查看動作變更](https://github.com/lamb-liver/desktop-pet/pull/23)

**v0.9.8 正式版**

- 更新揮手、扭動和吹風動作。對話氣泡使用內海字體，有台詞時只顯示文字，沒有台詞的反應仍保留符號。
- Windows 支援中文路徑，修正雙螢幕桌面誤觸全螢幕避讓，以及滑鼠移到懸浮工具列時按不到「⋯」的問題。
- 減少待機影格的記憶體用量和縮放運算。Windows 收起角色後暫停動畫，保留提醒和自動恢復。

[本版完整變更](https://github.com/lamb-liver/desktop-pet/compare/v0.9.7...v0.9.8) · [發行紀錄](https://github.com/lamb-liver/desktop-pet/releases) · [Windows 效能實測](#performance)

</details>

<a id="development"></a>
## 開發進度

以下改動正在審查。想直接使用桌寵，請選上方的[正式版下載](#install)。

| 版本 | 可以試什麼 |
| --- | --- |
| [v0.9.9](https://github.com/lamb-liver/desktop-pet/pull/23) | 點左右靴、拖起德蕾琪娜再放手，觀察六段動作的銜接。 |
| [v0.10.0](https://github.com/lamb-liver/desktop-pet/pull/24) | 在背景檢查角色包。切換失敗會提示原因，原本的角色繼續留在桌面。 |
| [v0.10.1](https://github.com/lamb-liver/desktop-pet/pull/25) | 外部角色以抓點為中心晃動。抓久了仍維持原動畫速度。[菲歐妮試作紀錄](docs/0.10/results/B/README.md)收錄製作工具與接地檢查，模型及角色包未隨附。 |
| [v0.10.2](https://github.com/lamb-liver/desktop-pet/pull/26) | 三平台顯示名稱統一為「桌寵」。加入 Windows 窗沿、折返與縮放測試工具，正式程式仍沿用既有定位方式。 |

從 v0.10.2 候選版開始，macOS 開啟 `桌寵.app`，Windows 執行 `DesktopPet.exe`，Linux 執行 `./desktop-pet`。內建角色仍是德蕾琪娜。原有設定位置、台詞及帳號連動都保留。蕾米埃爾的泳裝造型排在 v0.11 驗證。

<details>
<summary>參與試用與驗收</summary>

Windows 測試請看[分版實機交接](docs/0.10/windows-handoff.md)，依 PR 取得對應成品。開發者可以查閱[幾何與接地測試](docs/0.10/results/C/FIO-01.md)、[切換角色時的記憶體量測](docs/0.10/results/D/memory.md)與[四線規劃](docs/0.10/README.md)。

</details>

<a id="performance"></a>
## Windows 效能實測

| 使用情境 | 量測結果 | 測試條件 |
| --- | --- | --- |
| 駐足待機 | 私有記憶體約 **96 MiB** | [第一階段](docs/windows-0.9.8.md)兩次量測，每次約 6 秒 |
| 駐足待機 | 程序每秒平均使用 **12.49 毫秒 CPU 時間**，約占全機 **0.062%** | [第二階段](docs/windows-0.9.8-phase2.md)三組測試，每組 15 秒 |
| 收起角色 | 動畫計時與畫面更新均為 **0 次**，背景活動檢查 **8 次** | [第二階段](docs/windows-0.9.8-phase2.md)每組觀察 8 秒 |

以上為 v0.9.8 開發期間的分階段短測。第二階段使用 Windows 11、20 個邏輯處理器、平衡電源模式、125% 顯示縮放和 180 × 195 畫布。行走時的用量與長時間耗電尚未量測。

<a id="dialogue"></a>
## 自訂台詞與角色包

### 改寫台詞

右鍵點角色，選「對話台詞」→「開啟台詞檔…」。第一次為德蕾琪娜開啟台詞檔時，程式會建立一份含內建台詞的純文字檔。每行一句，直接改寫或新增，行首加 `#` 可停用。儲存後選「重新載入台詞」。

```text
head|*|嗯？怎麼了？
general|night|夜深了，早點休息吧。
#pat|day|陪我坐一會兒吧。
```

自訂檔會整份取代內建清單。想切回預設時，選「恢復內建台詞」，原檔仍會保留。

<details>
<summary>查看事件名稱、時段、格式限制與台詞檔位置</summary>

每行依序填入 `事件|時段|台詞`，使用 UTF-8 純文字和半形直線。

- 部位與動作可填 `beret`、`head`、`shoulder`、`coat`、`leftShoe`、`rightShoe`、`shoe`、`pat`、`lift`、`struggle`、`hold`、`drop`、`perch`、`repeat`。問候與提醒可填 `morning`、`return`、`rest`、`water`、`zzzBattery`、`full`。左右靴共用的備用句填 `shoe`，一般備用句填 `general`。`repeat` 只在同區 3 秒內第三次單擊起使用。`struggle` 只在抓起那句沒說出、而且還沒抓滿 6 秒時使用。`hold` 只在抓住滿 6 秒後使用。`return` 用在離開後回來。
- 時段可填 `*`（不限）、`morning`（06:00–10:59）、`day`（11:00–17:59）、`evening`（18:00–22:59）、`night`（23:00–05:59）。台詞不能含半形直線或控制字元，每句最多 96 位元組，約 32 個中文字，整份檔案最多 64 KiB。
- 自訂檔整份取代內建清單。建議保留多句一般台詞，若符合條件的句子都在最近三句內，該次不顯示。缺檔、格式錯誤或沒有啟用的句子時，會回到該角色的預設台詞，原檔保留。
- 選「恢復內建台詞」後，重開仍使用內建句。要再使用自訂檔，選「重新載入台詞」。台詞僅存本機，更新或回退版本都保留原檔。舊的自訂檔若沒有 `beret`、`repeat`、`struggle`、`hold` 或 `return`，對應情況會改用一般句。

德蕾琪娜的檔案位置為 macOS 的 `~/Library/Application Support/Dereqina3D/dialogue.txt`、Windows 的 `%APPDATA%\DereqinaPet\dialogue.txt` 或 Linux 的 `~/.config/dereqina-pet/dialogue.txt`（依 `XDG_CONFIG_HOME` 調整）。

</details>

<a id="pack"></a>
### 切換角色包

右鍵選「角色包 → 打開角色包資料夾」，放入解壓後的資料夾。確認裡面直接看得到 `manifest.json`，再回到「角色包」選擇角色。一次顯示一位，隨時可以切回德蕾琪娜。[查看各平台路徑與格式](docs/character-pack.md)

外部角色包各自保存自訂台詞。沒有可用台詞時，該角色會保持安靜。

<a id="privacy"></a>
## HoYoLAB 與隱私

**不連動也能使用桌寵、提醒和手動電量估算。** 這是非官方工具，第三方存取可能涉及服務條款與帳號風險。請勿輸入密碼，或在截圖、Issues、私訊中提供 UID、Cookie 或 Token。

驗證及同步透過 HTTPS 將角色 UID、伺服器及 Cookie 欄位 `ltuid_v2`、`ltoken_v2` 送至 `sg-act-public-api.hoyolab.com`。可選亞服、台港澳、美服及歐服。詳細操作見 [macOS 連動說明](macos/README.md#keychain)。

Windows 可從系統匣開啟「提醒與電量」，Linux 可從「設定 → 提醒」進入。詳見 [Windows 指南](windows/README.md) 和 [Linux 指南](linux/README.md)。

<details>
<summary>桌寵會讀取哪些資料？憑證存在哪裡？</summary>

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

</details>

<a id="help"></a>
<a id="看不到角色點不到影格包失敗"></a>
## 常見問題

**看不到角色**<br>
先看選單列或系統匣。若角色被收起或正在避讓，再啟動一次程式，選「顯示角色」。遊戲或全螢幕避讓結束前，手動顯示不會強制叫回。

**無法點選**<br>
多半是滑鼠穿透仍生效。再啟動一次程式選「恢復互動」，或從選單列／系統匣關閉穿透。規則造成的穿透，需先改規則或離開該 App。

**外部角色包載入失敗**<br>
載入失敗時會保留目前角色。請先檢查[角色包資料夾](#pack)，再重新選取。[查看影格包規格](docs/render-spec.md#影格包)。

<details>
<summary>自備影格包的必要動作與載入條件</summary>

自備影格包須符合 `dereqina-3d-pack-v1`，並包含 `idle`、`walk`、`start`、`stop`、`sit`、`perch`、`rise`、`greeting`、`tuck`、`drowsy`、`look`、`stretch`。只有與內建 `macos/pack/manifest.json` 完全相同的包，才會再載入 `macos/Extras`。

</details>

## 文件與版本

| 想做什麼 | 從這裡開始 |
| --- | --- |
| 安裝、設定、解除連動或移除桌寵 | [macOS](macos/README.md) · [Windows](windows/README.md) · [Linux](linux/README.md) |
| 查看更新或下載舊版 | [發行紀錄](https://github.com/lamb-liver/desktop-pet/releases) · [版本變更與回退](docs/release.md) |
| 自行建置與測試 | [macOS 建置](macos/README.md#建置與啟動) · [Windows 交叉編譯](windows/README.md#從原始碼重建) · [Linux 建置](linux/README.md#建置) · [CI](.github/workflows/ci.yml) |
| 了解程式與動作設計 | [專案架構](docs/architecture.md) · [渲染規格](docs/render-spec.md) · [角色筆記](docs/character-notes.md) · [動作檢查](docs/audit-motion.md) |
| 追蹤開發計畫 | [0.10 四線並行規劃](docs/0.10/README.md) · [路線圖](docs/roadmap.md) · [0.9 互動計畫](docs/plan-0.9.md) · [歷史計畫與審查](docs/) |

<a id="rights"></a>
## 授權與素材權利

**本專案為個人同人創作，免費分享，未獲官方授權或背書。**

- **原作與素材**　© All rights reserved by miHoYo。《絕區零》、德蕾琪娜、角色設計、商標、模型及相關素材的權利歸 miHoYo／HoYoverse 及各原權利人。模型編輯署名為杏子酱Kyouko。其餘作品與智慧財產權歸各自權利人。作者不主張擁有這些權利。倉庫中的 `macos/pack`、`macos/Extras`、圖示、截圖與歷史版本均不因公開而另獲授權。先前路徑 `assets/` 裡的舊 2D 素材已從目前樹移除，歷史副本仍不另獲授權。請參閱[官方二次創作指引](https://www.hoyolab.com/article/30075725?lang=en-us)，另行確認各項素材與地區適用條件。
- **原創程式碼**　專案有權授權的原創程式碼、建置腳本與測試程式採用 [MIT License](LICENSE)。可依條款使用、修改、散布及商用，複製或散布全部或實質部分時須保留著作權及許可聲明。免費、非商業描述本同人專案的發行方式，不限制 MIT 所授予的程式碼權利。
- **排除範圍**　MIT 不涵蓋美術、角色、模型、材質、動作資料、預渲染影格、精靈圖、遮罩、圖示、截圖、商標及其他素材，包含 `macos/pack/`、`macos/Extras/` 的全部內容，以及歷史版本中曾放在 `assets/` 的舊素材。素材即使嵌入程式、存在歷史版本或隨執行檔附送，仍受各自的權利條件約束。詳見 [NOTICE 開頭的授權範圍](macos/NOTICE.txt)。
- **第三方元件**　各自沿用原授權與署名。`shared/stb_image.h` 使用其原有的 MIT 或公有領域雙授權，詳見 [NOTICE](macos/NOTICE.txt)。

### 權利人聯絡與下架承諾

若任何原權利人不同意本專案使用或公開其內容，請在 [GitHub Issues](https://github.com/lamb-liver/desktop-pet/issues/new) 指出受影響的檔案、作品及權利歸屬。請勿在公開留言貼出證件或私人資料。收到權利人反對通知後，作者會立即下架所管理的相關內容，必要時停止公開整個專案。作者無法代為刪除其他人已建立的副本。

三個平台均支援自備影格包。請只載入有權使用的素材。
