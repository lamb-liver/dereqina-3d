# 發行、版號與回退

每次更新都要升版號，並保留該版的標籤與產物。回退目標可以是任何一個已發行的版本號，不限上一版。

## 每次更新都要做的事

1. 三平台升到同一個版本號。
2. 通過本機測試後提交並推送主線，確認三平台 CI 通過後再推送版本標籤 `vX.Y.Z`。保留 GitHub 上的歷史提交、標籤及各版 Release。
3. 寫下這一版的偏好、憑證、登入項目是否與舊版相容。
4. 確認新版 Release 的三平台壓縮檔可下載，再結束舊行程、移除本機舊版 App、舊安裝包與該版建置暫存。保留工作目錄、原始素材、設定與帳號資料。從 Release 重新下載對應版本，核對 SHA-256、安裝並實測。
5. 回退不得讓已解除的連動自己恢復。

## 已保留的回退點

| 版本 | 標籤 | 說明 |
| --- | --- | --- |
| 0.7.6 | `v0.7.6` | PR #1 合併後的 main。偏好與憑證格式與 0.7.7 相同。 |
| 0.7.7 | `v0.7.7` | 動作銜接、閒置重繪、連動表單不回填。 |
| 0.8.0 | `v0.8.0` | 坐姿下落仍用 `rise`，收腿加快；副螢幕休息改站姿。 |
| 0.8.1 | `v0.8.1` | 從窗沿抱起來時立刻換成被抓住的姿勢，並讓 Linux／Windows 淡入掙扎。大位移切換不再用長混合。 |
| 0.8.2 | `v0.8.2` | 整理頭髮後回待機改短混合，待機少重複，表情符號避開伸懶腰的手臂。 |
| 0.8.4 | `v0.8.4` | 可點區域、時段、對話冷卻與最近三句不重複收成同一套規則。不改動作。 |
| 0.8.5 | `v0.8.5` | 寫下新動作候選。歪頭與繞頭髮要等 Mac 重渲。不改動作。 |
| 0.8.6 | `v0.8.6` | 拆開點擊、待機與選單模組。不改動作。 |
| 0.8.7 | `v0.8.7` | 寫下 0.8 線審查。不改動作。 |
| 0.8.8 | `v0.8.8` | 寫下完整 0.9 計畫。不實作 0.9，不改動作。 |
| 0.8.9 | `v0.8.9` | Linux／Windows 修正轉向混影、收步等待及慢走步速。三平台更新下載與互動次數說明。 |
| 0.9.0 | `v0.9.0` | 三平台加入離線對話氣泡，沿用原有互動、影格及提醒。 |
| 0.9.1 | `v0.9.1` | 精修 63 句內建台詞，支援本機自訂、停用、重載與恢復內建台詞。 |
| 0.9.2 | `v0.9.2` | 新增貝雷帽點擊區與同區連續點擊回應。舊影格包缺少帽區時沿用原本頭部判定。 |
| 0.9.3 | `v0.9.3` | 抓起、掙扎、抓久了與放下分情境選一句。動作仍用原本的掙扎與放下影格。 |
| 0.9.4 | `v0.9.4` | 時段邊界對齊，早安每天一次，離開後回來會打招呼。提醒優先於回來與早安。 |
| 0.9.5 | `v0.9.5` | 站姿待機加入慢慢歪頭與繞側髮，坐姿待機加入坐著歪頭。舊的 Extras 若沒有這三段，會略過而不中斷。 |
| 0.9.6 | `v0.9.6` | 單視窗可切換角色包。畫布尺寸改由影格包清單決定。德蕾琪娜預設行為、偏好與台詞檔維持相容。 |
| 0.9.7 | `v0.9.7` | 以 Extras 覆寫 stretch、flight、wriggle、wind、greeting、boot、leftboot 的重渲染影格。對話氣泡改顯示台詞，不再附帶愛心。 |

0.9.7 回退至 [v0.9.6](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.6)（`5575178`）。結束桌寵後換回完整發行檔，並把 `pack` 與 `Extras` 一起換回。偏好、台詞檔、角色包目錄、連動、憑證與登入項目不變。合併後才打 `v0.9.7` 標籤。

| 0.9.7 | `v0.9.7` | 更新七段動作與對話氣泡。 |
| 0.9.8 | `v0.9.8` | 保留內海字體，修正 Windows 中文路徑，優化隱藏排程、待機快取與縮放。覆寫扭動與吹風影格；有台詞時不附帶表情或裝飾符號。揮手 greeting 留待 0.9.9。 |
| 0.9.9 | `v0.9.9` | 覆寫 greeting v2 與 wriggle、wind、flight、settle、boot、leftboot 六段全身動作。 |

0.9.9 沿用 0.9.8 的偏好、角色包、憑證與登入項目。回退時先結束桌寵，再換回完整的 [v0.9.8](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.8) 壓縮檔。保留使用者資料。合併後才打 `v0.9.9` 標籤。

0.9.8 沿用 0.9.7 的偏好、角色包、憑證與登入項目。回退時先結束桌寵，再換回完整的 [v0.9.7](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.7) 壓縮檔。Windows 舊版請使用純英文路徑。保留使用者資料。

0.9.6 回退至 [v0.9.5](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.5)（`d176716`）。結束桌寵後換回完整發行檔。保留 `pet.activePackId` 以外的既有偏好、`dialogue.txt`、角色包目錄、連動、憑證與登入項目。舊版會忽略 `pet.activePackId`，並繼續使用內建德蕾琪娜。合併後才打 `v0.9.6` 標籤。

0.9.5 回退至 [v0.9.4](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.4)（`86f21f2`）。結束桌寵後換回完整發行檔，並把 `pack` 與 `Extras` 一起換回。偏好、台詞檔、連動、憑證與登入項目不變。合併後才打 `v0.9.5` 標籤。

0.9.4 回退至 [v0.9.3](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.3)（`47e5ed2`）。結束桌寵後換回完整發行檔。舊版會忽略自訂檔裡多出來的 `return` 事件；若整份因此無法載入，會改用該版內建台詞。保留偏好目錄中的 `dialogue.txt`、`pet.dialogue.builtin` 與 `pet.lastMorningGreetDay`。連動、憑證與登入項目不變。合併後才打 `v0.9.4` 標籤。

0.9.3 回退至 [v0.9.2](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.2)（`255b46d`）。結束桌寵後換回完整發行檔。舊版會忽略自訂檔裡多出來的 `struggle` 與 `hold` 事件；若整份因此無法載入，會改用該版內建台詞。保留偏好目錄中的 `dialogue.txt` 與 `pet.dialogue.builtin`。連動、憑證與登入項目不變。

0.9.2 回退至 [v0.9.1](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.1)（`d7201c7`）。結束桌寵後換回完整發行檔。舊版會忽略 `character.json` 多出來的貝雷帽區，點帽子仍算頭部。保留偏好目錄中的 `dialogue.txt` 與 `pet.dialogue.builtin`。連動、憑證與登入項目不變。

0.9.1 回退至 [v0.9.0](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.9.0)（`f923713`）。結束桌寵後換回完整發行檔。保留偏好目錄中的 `dialogue.txt` 與 `pet.dialogue.builtin`，舊版會忽略兩者。連動、憑證與登入項目不變。

0.9.0 回退至 [v0.8.9](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.8.9)（`75f3a75`）。結束桌寵後換回該平台的完整發行檔。氣泡與最近三句只存在記憶體，沒有新增偏好鍵或使用者檔案。保留既有連動狀態、憑證與登入項目。

0.8.9 回退至 [v0.8.8](https://github.com/lamb-liver/desktop-pet/releases/tag/v0.8.8)（`c161124`）。先退出桌寵，換回對應平台的完整程式與影格包。偏好鍵、憑證位置、帳號連動與登入項目均未改動，無須清除設定。

標籤推上去之後，CI 會把該次建置產物掛到同名 GitHub Release。回退時優先用這些產物，不必重編。

若標籤尚未出現在遠端，用下表的提交建置：

- 0.7.6：`c03b043`（合併 PR #1 之後）
- 更早的 0.7.6 原始碼：`2a601de`

## 回到指定版本

先結束目前行程。

### macOS

```bash
git fetch --tags
git checkout v0.7.6
bash macos/build.sh
open ./德蕾琪娜3D.app
```

偏好在 `~/Library/Preferences/local.dereqina.pet3d.companion.plist`。0.7.6 與 0.7.7 共用同一組鍵，回退後應仍讀得到。登入項目綁 Bundle ID `local.dereqina.pet3d.companion`，這兩版沒改。

鑰匙圈服務名是 `local.dereqina3d.hoyolab`。回退不會自動清憑證。若你在較新版解除過，舊版重開後應維持未連動；若舊版仍顯示已連動，到設定裡再解除一次。

### Linux

```bash
git fetch --tags
git checkout v0.7.6
cd linux && ./build.sh && ./install.sh
```

偏好在 `~/.config/dereqina-pet/settings.json`。0.7.6 與 0.7.7 格式相同。憑證在 Secret Service，標籤 `Dereqina HoYoLAB`。回退不刪這些項目。

### Windows

用該版本的 `DereqinaPet.exe`、`pack`、`Extras` 覆蓋舊資料夾。若沒有現成產物：

```bash
git fetch --tags
git checkout v0.7.6
cd windows && sh build_win.sh
```

偏好在 `%APPDATA%\DereqinaPet\settings.json`。憑證在認證管理員，目標 `local.dereqina3d.hoyolab/ltuid_v2` 與 `ltoken_v2`。

## 相容性

0.7.6、0.7.7、0.8.0、0.8.1、0.8.2、0.8.4、0.8.5、0.8.6、0.8.7 與 0.8.8：

- 偏好鍵不變
- 憑證保存位置不變
- macOS 登入項目不變
- 0.7.7 起不再把已存 Cookie 填回 Linux／Windows 表單。回退到 0.7.6 後，舊表單會再次填回，這是舊版行為
- 0.8.0 多了 `pack/character.json`。回到 0.7.7 時舊版會忽略這個檔
- 0.8.4、0.8.5、0.8.6、0.8.7 與 0.8.8 不改偏好鍵、憑證位置或動作輸出
- 沒有合併、也還沒打標籤的版本，回退目標寫「合併後才有的標籤」，並附上可重建的提交

之後若改了偏好鍵或憑證位置，要在該版發行說明另寫，不能假設舊版讀得懂。
