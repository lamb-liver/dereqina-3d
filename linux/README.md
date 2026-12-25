# 德蕾琪娜 3D 0.7.5 · Linux

C++17、GTK 3、Cairo、Xlib（EWMH）。版本字串 `0.7.5`。與 macOS 共用 `macos/pack` 與 `macos/Extras`。

程式啟動時執行 `gdk_set_allowed_backends("x11")`，只走 X11。Wayland 工作階段必須提供 XWayland；沒有 XWayland 時無法啟動。原生 Wayland 的窗沿、全螢幕與全域快捷鍵不在支援範圍。

系統匣使用 `GtkStatusIcon`。部分桌面環境預設不顯示這類圖示，此時請用角色右鍵或再次執行程式叫出選單與恢復控制。透明視窗需要合成器提供 RGBA visual。

產物未簽章。

## 建置

Debian／Ubuntu：

```sh
sudo apt install g++ pkg-config libgtk-3-dev libx11-dev zlib1g-dev libcurl4-openssl-dev libsecret-1-dev
cd linux
./build.sh
```

`./build.sh` 會產出 `./dereqina-pet`，並執行 `tests/host_tests` 與：

```sh
./dereqina-pet --self-test --pack ../macos/pack --extras ../macos/Extras
```

執行期需要 GTK 3、libX11、zlib、libcurl、libsecret。

X11 冒煙測試（需先建置，並安裝 `xvfb`、`xfwm4`、`x11-utils`、`python3-pil`）：

```sh
gcc -O2 -o tests/xprobe tests/xprobe.c -lX11
gcc -O2 -o tests/fakewin tests/fakewin.c -lX11
bash tests/smoke_x11.sh
```

## 執行與安裝

在 `linux/` 目錄、且尚未安裝時，程式會尋找旁邊或 `../macos/pack` 的影格包：

```sh
./dereqina-pet
./dereqina-pet --version
```

也可指定：

```sh
./dereqina-pet --pack /path/to/pack --extras /path/to/Extras
```

環境變數 `DEREQINA_PACK` 可覆寫影格包路徑。

安裝到使用者目錄：

```sh
./install.sh
./install.sh --autostart
```

安裝位置：

- 程式與影格包：`~/.local/opt/dereqina-pet/`
- 桌面項目：`~/.local/share/applications/dereqina-pet.desktop`
- 圖示：`~/.local/share/icons/hicolor/256x256/apps/dereqina-pet.png`
- `--autostart` 時另寫入 `~/.config/autostart/dereqina-pet.desktop`

偏好寫入 `~/.config/dereqina-pet/settings.json`。若設定了 `XDG_CONFIG_HOME`，則改為 `$XDG_CONFIG_HOME/dereqina-pet/settings.json`。

## 操作

- 系統匣圖示、角色右鍵，或懸停工具列開啟選單。
- 設定視窗分頁為一般、外觀、行為、桌面、提醒、支援。
- 拖到窗沿可坐下；點帽子、衣袖、靴子或身體有不同反應；雙擊伸懶腰。
- 可選 25／45 分鐘提醒、手動輸入目前電量、遊戲與全螢幕避讓、電池省電。
- 全域快捷鍵預設未指定。可在「設定 → 一般」設定或按「清除快捷鍵」。註冊失敗的快捷鍵不會出現在選單上。

HoYoLAB 連動入口在「設定 → 提醒」與「提醒與電量」選單：「連動 HoYoLAB 即時電量…」／「解除 HoYoLAB 連動」。需填 UID、伺服器（含歐服 `prod_gf_eu`）、`ltuid_v2` 與 `ltoken_v2`。核心陪伴、窗沿、提醒與手動電量估算不需帳號，可離線使用。

## 恢復控制

同一時間只會有一個行程。再次執行 `dereqina-pet` 會通知既有行程，並跳出「德蕾琪娜 3D · 恢復控制」：

- 顯示角色
- 恢復互動
- 查看生效規則
- 結束
- 關閉

## 影格包

「設定 → 支援」可「選擇影格包…」或「回到內建素材」。自備包須符合 `dereqina-3d-pack-v1` 與必要片段。載入失敗時保留目前角色，並提示可回到內建素材。

只有與內建包 manifest 完全相同時，才會再載入 `Extras`。

## 隱私與本機資料

| 資料 | 存放 | 外傳 |
| --- | --- | --- |
| 游標位置 | 記憶體 | 否 |
| 前景視窗、幾何、`WM_CLASS`、行程路徑與命令列 | 記憶體，用於避讓與窗沿 | 否 |
| 視窗標題（`_NET_WM_NAME`／`WM_NAME`） | 記憶體，用於辨識部分遊戲 | 否 |
| 偏好、熟悉度、提醒 | `settings.json` | 否 |
| 可選 HoYoLAB 憑證 | Secret Service，schema `local.dereqina3d.hoyolab`，標籤 `Dereqina HoYoLAB` | 僅在設定檔已標示連動且密鑰庫有憑證時，請求 HoYoLAB 便箋 API |

沒有遙測、分析，也不會上傳截圖或視窗標題。

## 疑難排解

**看不到角色**  
再執行一次 `dereqina-pet`，選「顯示角色」。若正在遊戲或全螢幕避讓，先結束該視窗。若系統匣圖示被桌面環境隱藏，仍可用再次執行叫出恢復控制。

**無法點選**  
再執行一次，選「恢復互動」。穿透生效時角色與工具列都不會攔截滑鼠。

**外部影格包載入失敗**  
對話框提供「回到內建素材」。也可在「設定 → 支援」按同一按鈕。

**Wayland 下無法啟動或無法坐窗沿**  
確認工作階段有 XWayland，且 `echo $DISPLAY` 有值。本版不支援純 Wayland。

## 解除連動與完整移除

先在「設定 → 提醒」或「提醒與電量」選「解除 HoYoLAB 連動」，確認沒有錯誤提示。若密鑰庫或設定檔仍有舊資料：

1. 結束 `dereqina-pet`。
2. 在「密碼與金鑰」或發行版的密鑰庫工具中，刪除標籤為 `Dereqina HoYoLAB` 的項目。若已安裝 `secret-tool`：

```sh
secret-tool clear account ltuid_v2
secret-tool clear account ltoken_v2
secret-tool search account ltuid_v2
secret-tool search account ltoken_v2
```

搜尋沒有結果即表示對應項目已清除。

3. 若曾用 `--autostart`，刪除自動啟動項目。
4. 刪除程式、設定與桌面項目：

```sh
rm -rf "$HOME/.local/opt/dereqina-pet"
rm -f "$HOME/.local/share/applications/dereqina-pet.desktop"
rm -f "$HOME/.config/autostart/dereqina-pet.desktop"
rm -f "$HOME/.local/share/icons/hicolor/256x256/apps/dereqina-pet.png"
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/dereqina-pet"
```

## 授權

本專案為免費非官方同人作品。原作、模型、影格和第三方元件的權利歸各自權利人。有權授權的原創程式碼採 [MIT](../LICENSE)，美術、角色、模型、預渲染影格與其他素材明確排除。權利人不同意即下架相關內容。詳見[權利聲明及下架聯絡方式](../README.md#rights)與[授權排除及第三方聲明](../macos/NOTICE.txt)。
