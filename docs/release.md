# 發行、版號與回退

每次更新都要升版號，並保留該版的標籤與產物。回退目標可以是任何一個已發行的版本號，不限上一版。

## 每次更新都要做的事

1. 三平台升到同一個版本號。
2. 合併後打標籤 `vX.Y.Z`，並保留該次 CI 產物。
3. 寫下這一版的偏好、憑證、登入項目是否與舊版相容。
4. 先結束舊行程再換版。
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
| 0.8.5 | 合併後才打 `v0.8.5` | 寫下新動作候選。歪頭要等 Mac 重渲。不改動作。 |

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

0.7.6、0.7.7、0.8.0、0.8.1、0.8.2、0.8.4 與 0.8.5：

- 偏好鍵不變
- 憑證保存位置不變
- macOS 登入項目不變
- 0.7.7 起不再把已存 Cookie 填回 Linux／Windows 表單。回退到 0.7.6 後，舊表單會再次填回，這是舊版行為
- 0.8.0 多了 `pack/character.json`。回到 0.7.7 時舊版會忽略這個檔
- 0.8.4 與 0.8.5 不改偏好鍵、憑證位置或動作輸出
- 沒有合併、也還沒打標籤的版本，回退目標寫「合併後才有的標籤」，並附上可重建的提交

之後若改了偏好鍵或憑證位置，要在該版發行說明另寫，不能假設舊版讀得懂。
