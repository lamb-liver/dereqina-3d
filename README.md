<div align="center">

<img src="docs/images/wave-3.png" width="104" alt="德蕾琪娜向你揮手">

# 桌寵

**《絕區零》德蕾琪娜的桌面日常 · Desktop Pet**

[![最新正式版](https://img.shields.io/github/v/release/lamb-liver/desktop-pet?label=Release&color=41644a)](https://github.com/lamb-liver/desktop-pet/releases/latest)
[![支援 macOS、Windows 和 Linux](https://img.shields.io/badge/macOS%20%C2%B7%20Windows%20%C2%B7%20Linux-364152)](#install)
[![累計下載次數](https://img.shields.io/github/downloads/lamb-liver/desktop-pet/total?label=Downloads)](https://github.com/lamb-liver/desktop-pet/releases)
[![CI 狀態](https://github.com/lamb-liver/desktop-pet/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/lamb-liver/desktop-pet/actions/workflows/ci.yml)

</div>

把《絕區零》的德蕾琪娜・挽晝（Dracaene Sunbringer）拖到視窗上緣，等導引線出現再放手，她就會坐在窗沿陪你。點點她的貝雷帽，或讓她在遊戲電量回滿時提醒你。

**[下載與安裝](#install)** · [自訂台詞](#dialogue) · [菲歐妮角色包](#pack) · [HoYoLAB 與隱私](#privacy) · [常見問題](#help) · [授權](#rights)

<div align="center">

<img src="docs/desktop-macos.gif" width="520" alt="滑鼠靠近時出現工具列，拖起德蕾琪娜放到窗沿，她坐下後說了一句話">

macOS 實錄 · 10 秒 · 使用 AppKit 測試視窗模擬拖曳 · [下載 MP4 逐段看](docs/images/desktop-macos.mp4)

</div>

<a id="install"></a>
## 下載與安裝

**v0.10.2** · [查看最新發行版與檔案校驗碼](https://github.com/lamb-liver/desktop-pet/releases/latest)

| 系統需求 | 下載 | 解壓後啟動 |
| --- | --- | --- |
| macOS 13+ · Apple Silicon（[指南](macos/README.md)） | [ZIP · 87.0 MB][mac-download] | 將 `桌寵.app` 移至「應用程式」後開啟 |
| Windows 10 1703+ 或 11 · x64（[指南](windows/README.md)） | [ZIP · 86.8 MB][win-download] | 完整解壓，保留 `pack`、`Extras`、`fonts` 與 `DesktopPet.exe` 在同一層，再執行程式 |
| Linux · x86_64 · X11（[指南](linux/README.md)） | [tar.gz · 86.3 MB][linux-download] | 在解壓目錄執行 `./desktop-pet` |

<a id="macos"></a>

**macOS 第一次打不開？** 此版採臨時簽章，未經 Apple 公證。若 macOS 無法驗證開發者，請先核對來源與建置內容。只有在確定信任這份 App 時，才依 [Apple 開啟 App 的說明](https://support.apple.com/zh-tw/102445) 操作。

1. 在 Finder 嘗試打開 App，若被擋下，關閉提示。
2. 前往「系統設定 → 隱私權與安全性」，找到該 App 的「強制打開」（部分版本顯示「仍要打開」），核對名稱後依系統提示確認。

若系統指出檔案已損毀、含惡意軟體或會傷害電腦，請停止開啟。請保留下載隔離保護。

**Windows 與 Linux** 版本未簽章，Windows SmartScreen 可能顯示警告。Linux 需要 GTK 3、Cairo、Pango、Fontconfig、libX11、zlib、libcurl 和 libsecret。Wayland 工作階段需有 XWayland。

<details>
<summary>核對 SHA-256、升級與完整移除</summary>

解壓前可用 macOS 的 `shasum -a 256 "檔名"`、Linux 的 `sha256sum "檔名"` 或 PowerShell 的 `Get-FileHash "檔名" -Algorithm SHA256`，對照[發行頁](https://github.com/lamb-liver/desktop-pet/releases/latest)該檔案的 SHA-256。若不符請停止。雜湊只能確認檔案一致，仍須確認下載來源。

升級前先結束舊版，移除舊的 `德蕾琪娜3D.app` 或舊程式檔，保留偏好與使用者資料。

若要完整移除，請先解除連動，再依平台指南清除程式和本機資料。移除前可先備份自訂台詞與角色包。

[macOS 移除步驟](macos/README.md#解除連動與完整移除) · [Windows 移除步驟](windows/README.md#解除連動與完整移除) · [Linux 移除步驟](linux/README.md#解除連動與完整移除)

</details>

<a id="updates"></a>

**最近更新**　三平台都改名為「桌寵」。升級後仍會讀取原有的設定和台詞，無須搬移檔案。[完整發行紀錄](https://github.com/lamb-liver/desktop-pet/releases)

## 第一次見面，試試這三個動作

| 試試看 | 她會怎麼回應 | 氣泡台詞範例 |
| --- | --- | --- |
| 拖到視窗上緣，看到導引線再放手 | 她會坐穩。頭頂空間不夠時，會改坐在視窗內側 | 「你慢慢忙，我在這兒陪你。」 |
| 輕點貝雷帽 | 稍等一下，她可能會聊起自己的帽子 | 「你是在看我的帽子嗎？」 |
| 點一下左靴，再試試右靴 | 左右腳各有自己的反應，也有共用台詞 | 「要往左邊走嗎？」 |

雙擊同一部位，她會伸個懶腰。她偶爾也會主動和你打招呼。

[<img src="docs/images/hover.png" width="320" alt="懸停工具列與早安問候">](docs/images/hover.png) [<img src="docs/images/window-dialogue.png" width="320" alt="坐在桌寵設定視窗上說「你慢慢忙，我在這兒陪你。」">](docs/images/window-dialogue.png)

- **《絕區零》電量提醒**　輸入目前電量就能離線估算回滿時間，也可選用 [HoYoLAB 連動](#privacy)。休息和喝水提醒都不需要帳號。
- **工作與遊戲**　滑鼠靠近約 0.3 秒就會顯示工具列。開啟穿透後，可以直接點她身後的視窗。玩遊戲或進入全螢幕時，她也能自動避讓。
- **個人化**　可以改寫[對話台詞](#dialogue)、[切換角色包](#pack)，或指定全域快捷鍵。快捷鍵預設留空，註冊成功後才會顯示在選單上。

<details>
<summary>什麼時候會說話？連點、拖曳和早安問候怎麼觸發？</summary>

- 兩句對話至少間隔 **6 秒**，並避開最近三句。氣泡不會擋住滑鼠。
- 開啟安靜陪伴或穿透時、角色正在避讓或身旁空間不足時，互動台詞會略過，提醒照常顯示。
- 3 秒內單擊同一部位，從第三次起，可能出現不同的回應。雙擊仍會伸懶腰。
- 抓起、掙扎、抓久了和放下各有台詞。一次拖曳只說一句，已經說過就不補播。拖到窗沿時，若還沒說話，會優先使用坐穩的台詞。
- 早上 06:00–10:59 第一次見面會打招呼，同一天重開不重播。離開後回來若碰上提醒，會先顯示提醒。
- 選句依事件、時段與部位決定，與互動次數及相處天數無關。

</details>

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

為了讓升級後仍能讀取原檔，設定路徑沿用舊名。德蕾琪娜的檔案位置為 macOS 的 `~/Library/Application Support/Dereqina3D/dialogue.txt`、Windows 的 `%APPDATA%\DereqinaPet\dialogue.txt` 或 Linux 的 `~/.config/dereqina-pet/dialogue.txt`（依 `XDG_CONFIG_HOME` 調整）。

</details>

<a id="pack"></a>
### 菲歐妮・空想症候群

程式內建德蕾琪娜。想換成菲歐妮，可以安裝倉庫裡的 [`phoenix-fantasy` 角色包](packs/phoenix-fantasy)。她有自己的台詞，試著把她拖到窗沿，等她坐下來聊兩句。

1. 在本頁上方選 **Code → Download ZIP**，解壓後找到 `packs/phoenix-fantasy`。這會下載整個倉庫，Release 的三平台程式包未含菲歐妮。
2. 右鍵點桌寵，選「角色包 → 打開角色包資料夾」，將整個 `phoenix-fantasy` 資料夾放進去。打開該資料夾就應看到 `manifest.json`、`character.json`、`dialogue.json`、`frames`、`masks` 和 `Extras`。
3. 重新打開「角色包」，選「菲歐妮・空想症候群」。一次顯示一位，隨時可以切回德蕾琪娜。

<details>
<summary>用 Git 只下載菲歐妮角色包</summary>

```sh
git clone --filter=blob:none --sparse https://github.com/lamb-liver/desktop-pet.git
cd desktop-pet
git sparse-checkout set packs/phoenix-fantasy
```

完成後從上方第 2 步繼續。其他角色包需自備。[各平台路徑與格式](docs/character-pack.md)

</details>

外部角色包各自保存自訂台詞。沒有可用台詞時，該角色會保持安靜。

<a id="privacy"></a>
## HoYoLAB 與隱私

**不連動也能使用桌寵、提醒和手動電量估算。** 這是非官方工具，第三方存取可能涉及服務條款與帳號風險。請勿輸入密碼，或在截圖、Issues、私訊中提供 UID、Cookie 或 Token。

驗證及同步透過 HTTPS 將角色 UID、伺服器及 Cookie 欄位 `ltuid_v2`、`ltoken_v2` 送至 `sg-act-public-api.hoyolab.com`。可選亞服、台港澳、美服及歐服。

**macOS 更新後顯示同步暫停？** 在「設定 → 提醒」選「重試或重新驗證…」。桌寵會先靜默讀取，失敗才開啟同一角色的驗證表單。只在桌寵內填入兩個 Cookie，請勿輸入 Mac 密碼。這項修正目前在原始碼中，未收錄於上方的正式版下載檔。

連動與憑證保存方式見 [macOS 指南](macos/README.md#keychain) · [Windows 指南](windows/README.md#隱私與本機資料) · [Linux 指南](linux/README.md#隱私與本機資料)。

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

自備影格包須符合 `dereqina-3d-pack-v1`，並包含 `idle`、`walk`、`start`、`stop`、`sit`、`perch`、`rise`、`greeting`、`tuck`、`drowsy`、`look`、`stretch`。外部角色的選用動作放在該包自己的 `Extras`，請一併保留。

</details>

## 文件與版本

| 想做什麼 | 從這裡開始 |
| --- | --- |
| 安裝、設定、解除連動或移除桌寵 | [macOS](macos/README.md) · [Windows](windows/README.md) · [Linux](linux/README.md) |
| 查看更新或下載舊版 | [發行紀錄](https://github.com/lamb-liver/desktop-pet/releases) · [版本變更與回退](docs/release.md) |
| 自行建置與測試 | [macOS 建置](macos/README.md#建置與啟動) · [Windows 交叉編譯](windows/README.md#從原始碼重建) · [Linux 建置](linux/README.md#建置) · [CI](.github/workflows/ci.yml) |
| 了解程式與動作設計 | [專案架構](docs/architecture.md) · [渲染規格](docs/render-spec.md) · [角色筆記](docs/character-notes.md) · [動作檢查](docs/audit-motion.md) |
| 查閱歷史測試 | [Windows 效能量測與測試條件](docs/windows-performance.md) |

<a id="rights"></a>
## 授權與素材權利

本專案為免費、非商業的《絕區零》同人創作，與官方無關。<br>
[MIT 授權](LICENSE)僅涵蓋有權授權的原創程式碼，角色、模型及美術等素材除外。[完整權利聲明](docs/rights.md)<br>
權利人可透過 [GitHub Issues](https://github.com/lamb-liver/desktop-pet/issues/new) 聯絡，作者收到通知後會立即下架相關內容。請勿公開私人資料。

[mac-download]: https://github.com/lamb-liver/desktop-pet/releases/download/v0.10.2/DesktopPet-macOS-arm64-0.10.2.zip
[win-download]: https://github.com/lamb-liver/desktop-pet/releases/download/v0.10.2/DesktopPet-windows-0.10.2.zip
[linux-download]: https://github.com/lamb-liver/desktop-pet/releases/download/v0.10.2/desktop-pet-linux-0.10.2.tar.gz
