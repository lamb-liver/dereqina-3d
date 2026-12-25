# 0.8.1 計畫

完整分期見 [roadmap.md](roadmap.md)。角色依據見 [character-notes.md](character-notes.md)。

## 這版先修

- 從窗沿把她抱起來時，不要繼續用坐姿停在空中
- Linux／Windows 被抓起來時，改成像 macOS 一樣淡入 `wriggle`／`wind`，不要瞬間換姿勢
- 起步、收步、轉向、站坐這類大位移，混合改成約 0.06 秒。0.7.7 的 0.18 秒與 0.12 秒只留給姿勢差小的切換
- 標籤發行工作補上 checkout 與 `--repo`，否則 `gh release` 會因找不到 git 倉庫而失敗。已打的 `v0.7.6`、`v0.7.7`、`v0.8.0` 在這版進 main 後補掛產物

走路滑腳、落地高度、窗沿穿模若這次還沒對完，留在後續 0.8.1 修正，不加新動作。

## 回退

回到 `v0.8.0`。見 [release.md](release.md)。
