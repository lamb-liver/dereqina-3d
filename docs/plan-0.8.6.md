# 0.8.6 計畫

完整分期見 [roadmap.md](roadmap.md)。

## 這版先做

0.8.5 已合併。這版只拆模組，不改動作輸出。

- Linux／Windows 的點擊與拖曳、待機與提醒、選單開關，從 `shared/companion.cpp` 拆到 `companion_input.cpp`、`companion_life.cpp`、`companion_shell.cpp`
- 亂數仍是同一顆產生器，改由 `companion_rng.cpp` 提供
- macOS 把點擊與待機選擇拆到 `CompanionTap.swift`、`CompanionLife.swift`
- macOS 仍是獨立 Swift，這版不改走 `shared/`。硬接 C++ 會讓動作路徑變兩套，風險比這次拆檔大

## 回退

回到 `v0.8.5`。見 [release.md](release.md)。
