# 0.8.4 計畫

完整分期見 [roadmap.md](roadmap.md)。角色依據見 [character-notes.md](character-notes.md)。

## 這版先做

0.8.3 新動作這次跳過。沒有原渲染工程，不拿現有 PNG 硬扭出新動作。

0.8.4 把 0.9 要用的規則收成同一套，不改動作輸出：

- 可點區域仍只讀 `character.json`。Linux／Windows 走 `shared/rules.hpp`，macOS 走對齊的 `macos/src/Rules.swift`
- 早上 6–10 點、深夜 23–5 點的時段判斷改走同一套函式
- 對話先只鎖規則：冷卻 6 秒，最近三句不重複。這版不畫氣泡
- `pet.contacts.v1` 照舊讀寫，選句不看這個值，也不做熟悉度或相處天數分級

macOS 仍是獨立 Swift，不編譯 `shared/`。平台之後只傳座標、畫氣泡。

## 不做

新動作、對話氣泡、自訂台詞、貝雷帽點擊區。

## 回退

回到 `v0.8.2`。見 [release.md](release.md)。
