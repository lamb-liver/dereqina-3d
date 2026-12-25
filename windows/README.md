# 德蕾琪娜 3D 0.7.6 · Windows

Win32 x64 分層視窗、系統匣、認證管理員、WinHTTP。版本字串 `0.7.6`。需求：Windows 10 1703 以上或 Windows 11，64 位元。資訊清單宣告 Per-Monitor V2 DPI。

0.7.6 把略過、只移動、整張提交、提示寬度與秒數、桌面 Y 軸換算、外框最小尺寸、系統匣是否要更新，收進 `win_decide.hpp`。Windows 建置的主機測試會核對這些判斷。角色動作、計時器週期與 Mac、Linux 的繪製沒有改。沒有把主程式再拆成沒有新行為的空檔。

0.7.5 在 `--quit-after` 結束時印出 GDI、USER 與 Handle 的起迄數量，用來看短程有沒有一直變多。這一版沒有改電源計畫，也沒有讓電腦睡眠。八小時長測、真實睡眠、第二個螢幕和真實《絕區零》都還沒有在這台跑完，所以免費測試版還不能標成可公開。

0.7.4 的窗沿改看 `DWMWA_EXTENDED_FRAME_BOUNDS`。這和 `GetWindowRect` 在 Per-Monitor V2 下都是實體像素；延伸框失敗或太小時才退回 `GetWindowRect`。系統匣廣播 `TaskbarCreated` 由角色視窗接收，因為 `HWND_MESSAGE` 收不到廣播。收到後先刪除再重新加入圖示。提示文字只在 Windows 用 GDI 畫進既有底板，共用的 `drawHintPill` 仍不畫字，也沒有改成 Toast。這台只有一個螢幕，沒有重啟 Explorer，也沒有跑《絕區零》。純桌面陪伴、完全離線、收起時停止同步仍只在 macOS。`--quit-after` 結束時不寫回設定，並和 `--hint-check` 使用另一個 mutex，避免叫出已經在跑的個體。

0.7.3 在 Windows 上分開保存角色、懸停列與提示的畫面。像素和位置都沒變就不再呼叫 `UpdateLayeredWindow`；只有位置變了就只移動視窗。系統匣圖示與提示文字沒變就不再重建、不再 `NIM_MODIFY`。視窗列舉在 0.25 秒內重用，同一個行程的路徑只讀一次。Mac 與 Linux 的繪製路徑沒有改。

0.7.2 把 Windows 的視窗、畫布、滑鼠與碰撞放在同一套實體像素。螢幕倍率是 DPI ÷ 96，144 pt 在 100% 是 144×156，在 150% 是 216×234。畫布不再把這個尺寸乘第二次。Mac 用邏輯點，Linux 的縮放另計，所以這段不改那兩個平台。三平台目前的版本號見檔首。`--quit-after` 會在標準錯誤印出計時器間隔的 p50、p95、p99 與最大值；這一版沒有改計時器週期，也沒有呼叫 `timeBeginPeriod`。

與 macOS 共用 `macos/pack` 與 `macos/Extras`。`DereqinaPet.exe` 必須與 `pack`、`Extras` 放在同一層。

交叉編譯產物以 `-static` 連結，執行期只依賴系統 DLL。產物未做 Authenticode 簽章。SmartScreen 可能顯示「Windows 已保護您的電腦」；確認來源後選「其他資訊」再執行。

## 開啟已建置的資料夾

1. 確認 `DereqinaPet.exe`、`pack`、`Extras` 在同一層。
2. 雙擊 `DereqinaPet.exe`。

## 從原始碼重建

在 Linux 安裝 mingw-w64 後：

```sh
sudo apt install g++ g++-mingw-w64-x86-64-posix binutils-mingw-w64-x86-64
cd windows
sh build_win.sh
```

`build_win.sh` 會先跑主機端 `tests/host_tests`，再產出 `dist/DereqinaPet.exe`，並把 `macos/pack`、`macos/Extras` 與本說明複製到 `dist/`。接著檢查 PE 匯入是否只有系統 DLL。

把整個 `dist/` 複製到 Windows 使用。

## 操作

- 系統匣圖示，或在角色上按右鍵開啟選單。
- 滑鼠停在附近約 0.3 秒會出現懸停工具列：選單、穿透、立即收起、結束。按下後拖出按鈕會取消。
- 點帽子、衣袖、靴子或身體有不同反應；雙擊伸懶腰；拖到窗沿可坐下。
- 「設定…」可切換靠近游標與自己找窗沿。其餘選項在系統匣選單。
- 提醒、手動電量、選擇影格包、回到內建素材、快捷鍵與重設都在系統匣選單。
- 全域快捷鍵預設未指定。用「設定穿透快捷鍵…」「設定收起快捷鍵…」「清除快捷鍵」管理。註冊失敗時會提示，且選單不顯示該快捷鍵。
- 設定檔：`%APPDATA%\DereqinaPet\settings.json`。

HoYoLAB 連動入口在系統匣「提醒與電量」：「連動 HoYoLAB 即時電量…」／「解除 HoYoLAB 連動」。需填 UID、伺服器（含歐服 `prod_gf_eu`）、`ltuid_v2` 與 `ltoken_v2`。核心陪伴、窗沿、提醒與手動電量估算不需帳號，可離線使用。

## 恢復控制

同一時間只會有一個行程（mutex `Local\Dereqina3D`）。再次執行 `DereqinaPet.exe` 會通知既有行程，並跳出「德蕾琪娜 3D · 恢復控制」：

- 是：顯示角色
- 否：恢復互動
- 取消：關閉此提示

「查看生效規則」與「結束德蕾琪娜 3D」在系統匣選單。若仍在避讓或規則穿透，提示會寫出原因。

## 影格包

系統匣 →「提醒與電量」→「選擇影格包…」或「回到內建素材」。自備包須符合 `dereqina-3d-pack-v1` 與必要片段。載入失敗時保留目前角色，並提示可回到內建素材。

只有與內建包 manifest 完全相同時，才會再載入同層的 `Extras`。

## 隱私與本機資料

| 資料 | 存放 | 外傳 |
| --- | --- | --- |
| 游標位置 | 記憶體 | 否 |
| 前景視窗、幾何、行程映像路徑 | 記憶體，用於避讓與窗沿 | 否 |
| 視窗標題 | 記憶體，用於辨識部分遊戲 | 否 |
| 偏好、熟悉度、提醒 | `%APPDATA%\DereqinaPet\settings.json` | 否 |
| 可選 HoYoLAB 憑證 | Windows 認證管理員，目標 `local.dereqina3d.hoyolab/ltuid_v2`、`local.dereqina3d.hoyolab/ltoken_v2` | 僅在設定檔已標示連動且認證管理員有憑證時，請求 HoYoLAB 便箋 API |

沒有遙測、分析，也不會上傳截圖或視窗標題。

## 疑難排解

**看不到角色**  
看系統匣。再執行一次 `DereqinaPet.exe`，選「是」以顯示角色。若正在遊戲或全螢幕避讓，先結束該視窗。

**無法點選**  
再執行一次，選「否」以恢復互動。也可從系統匣關閉穿透。

**外部影格包載入失敗**  
提示會保留目前角色。到「提醒與電量 → 回到內建素材」。

**找不到 pack**  
確認 `pack\manifest.json` 與 `Extras` 和執行檔在同一層。

## 解除連動與完整移除

先在系統匣「提醒與電量」選「解除 HoYoLAB 連動」，確認沒有錯誤提示。若認證管理員或設定檔仍有舊資料：

1. 從系統匣結束德蕾琪娜 3D。
2. 開啟「認證管理員 → Windows 認證」，刪除 `local.dereqina3d.hoyolab/ltuid_v2` 與 `local.dereqina3d.hoyolab/ltoken_v2`。或在命令提示字元：

```bat
cmdkey /list | findstr dereqina
cmdkey /delete:local.dereqina3d.hoyolab/ltuid_v2
cmdkey /delete:local.dereqina3d.hoyolab/ltoken_v2
```

`cmdkey /list` 不再列出上述目標，即表示已刪除。

3. 本版不會寫入開機啟動。若你曾自行把捷徑放到啟動資料夾，請一併刪除。
4. 刪除程式資料夾，以及：

```bat
rmdir /s /q "%APPDATA%\DereqinaPet"
```

## 授權

本專案為免費非官方同人作品。原作、模型、影格和第三方元件的權利歸各自權利人。有權授權的原創程式碼採 [MIT](../LICENSE)，美術、角色、模型、預渲染影格與其他素材明確排除。權利人不同意即下架相關內容。詳見[權利聲明及下架聯絡方式](../README.md#rights)與[授權排除及第三方聲明](../macos/NOTICE.txt)。
