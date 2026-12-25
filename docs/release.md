# 發行、版號與回退

本規則從寫入本檔之後的每一次更新開始適用。

## 每次更新都要做的事

1. **升高版本號。** 三平台使用同一個版本字串。至少更新：
   - `shared/version.hpp`
   - `macos/src/Info-pet.plist` 的 `CFBundleShortVersionString` 與 `CFBundleVersion`
   - `macos/build.sh` 覆寫既有 App 時核對的版本
   - `macos/build_p0.sh` 與 `.github/workflows/ci.yml` 的產物名稱
   - `windows/res/DereqinaPet.rc` 的 FILEVERSION／PRODUCTVERSION
   - `linux/dereqina-pet.desktop` 的說明文字
   - 根目錄與三平台 README、`macos/NOTICE.txt` 的版本標示
2. **附上回退方法。** 發行說明或本檔必須寫清楚：如何回到上一版、偏好／鑰匙圈或密鑰庫／登入項目／本機資料會怎樣、哪些資料不會自動還原。
3. **先結束舊行程再換版。** 同一時間只應留下一個角色行程。
4. **回退不得默默恢復已解除的連動。** 若新版清過憑證，舊版重開後仍應維持未連動，或明確要求重新連動。

文件修正、測試與未改執行行為的清理，若專案擁有者同意，可以不升執行檔版號，但仍要寫回退方法。

## PR #1 如何符合

[PR #1](https://github.com/lamb-liver/dereqina-3d/pull/1) 只改說明、驗收文件、CI 產物檔名，並刪除現行執行檔不讀取的舊 2D 素材。執行行為與偏好格式維持 `0.7.6`。這次後續只再收斂文件門檻，仍不升執行檔版號。

回退方式：

```bash
git fetch origin main
git checkout 2a601de8117bf21e632ec77feaf23a2f364161a1
```

或直接還原這個 PR 的合併提交。回退後：

- 重新建置即回到合併前的 `0.7.6` 原始碼。
- 偏好、鑰匙圈／Secret Service／認證管理員、登入項目都不需遷移，因為這個 PR 沒改那些格式。
- 被刪除的 `assets/Resources` 舊圖會隨該提交回到工作樹；現行三平台建置本來就不讀它們。

下一版功能發行見 [plan-0.7.7.md](plan-0.7.7.md)。

## 使用者回退到上一版的共通步驟

1. 從選單列、系統匣或恢復控制結束目前行程。
2. 用上一版安裝包或上一版原始碼重建並覆蓋。
3. 再開一次，確認只有一個角色、選單可用。
4. 若新版改過偏好鍵、憑證保存或登入項目，依該版發行說明處理；不能假設舊版讀得懂新資料。
5. 需要連動時，先確認帳號狀態。已解除的憑證不應因為回退又自動出現。
