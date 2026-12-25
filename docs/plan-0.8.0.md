# 0.8.0 計畫

完整分期見 [roadmap.md](roadmap.md)。檢查表見 [audit-motion.md](audit-motion.md)。

優先順序：先修情境錯誤的姿勢，再談順暢。不加新動作。效能只要跑得順。任何會讓動畫變差的優化都不做。

## 標題範圍

**查出並修掉姿勢跟支撐、高度、是否被抓住對不上的狀態。角色資料只打底。**

## 這版要修

- P01　坐姿失去支撐後，下落改用已有的 `flight`
- P02　副螢幕休息改站姿 `idle`
- P03　Linux／Windows 坐姿按下未拖，維持坐姿
- P04　Linux／Windows 坐姿互動結束後接到正確相位
- P05　Linux／Windows 收步搜尋接近格
- P06　回到坐姿循環時找接近格
- 角色與可點區域另放資料檔，不改 `pack/manifest.json` 雜湊

## 不做

新掙扎動作、對話、重繪、減格、相鄰影格像素混合。角色依據見 [character-notes.md](character-notes.md)，這版不替她加戲。

## 這版實際改了什麼

- 坐姿失去支撐後改播 `flight`
- 副螢幕休息改 `idle`，錨點改回腳底
- Linux／Windows 坐姿按下未拖不再切成站姿 `look`
- 坐姿互動結束接到第 24 格；收步與回坐姿循環找接近格
- 新增 `macos/pack/character.json`，不改 `manifest.json` 雜湊

## 回退

回到 `v0.7.7`。見 [release.md](release.md)。
