# 角色包

單視窗一次只載入一個角色包。把資料夾放進角色包目錄後，從選單「角色包」切換即可。

本頁說明 0.10.0 開發中的角色包切換流程，沿用 v1 格式。使用 v0.9.8 時請參考[該版說明](https://github.com/lamb-liver/dereqina-3d/blob/v0.9.8/docs/character-pack.md)。

## 放置路徑

| 平台 | 目錄 |
| --- | --- |
| macOS | `~/Library/Application Support/Dereqina3D/packs/` |
| Linux | `~/.local/share/dereqina-pet/packs/`（可用 `XDG_DATA_HOME`） |
| Windows | `%APPDATA%\DereqinaPet\packs\` |

選單「角色包 → 打開角色包資料夾」會打開上述目錄。每個子資料夾是一個角色包。

內建角色是德蕾琪娜，不必放進這個目錄。

## 資料夾結構

```
packs/my-character/
  manifest.json
  character.json      （可選）
  dialogue.json       （可選）
  frames/<clip>/000.png
  masks/<clip>.deflate
  Extras/             （可選，額外交互動畫）
```

必要動作：`idle`、`walk`、`start`、`stop`、`sit`、`perch`、`rise`、`greeting`、`tuck`、`drowsy`、`look`、`stretch`。

右行動作 `rightstart`、`rightwalk`、`rightstop` 齊全才使用原生右行。少任何一段就整組鏡像左行，與有無 `wriggle` 或 `nuzzle` 無關。

## manifest.json

沿用 `dereqina-3d-pack-v1`。

- `frameWidth`、`frameHeight`：正整數，範圍 1–2048。不再要求 12:13。
- `maskWidth`、`maskHeight`：正整數，且不可大於對應影格邊長。
- 每個 clip 的 `width`／`height`／`maskWidth`／`maskHeight` 必須與清單一致。
- PNG 尺寸必須等於該 clip 的寬高。
- 遮罩是無 zlib 檔頭的 deflate，長度必須是 `frames × maskWidth × maskHeight`，且每格不可全透明。
- `fps` 1–120。`footYFrac`、`sitXFrac` 在 0–1，`seatYFrac` 在 0–0.88。

德蕾琪娜內建包仍是 288×312，行為不變。

## character.json

缺檔或壞檔時，使用德蕾琪娜預設點擊區。

舊格式繼續有效：

```json
{
  "id": "dereqina",
  "label": "德蕾琪娜",
  "hitZones": {
    "standHeadY": 0.765,
    "seatHeadY": 0.57,
    "standBeretY": 0.80,
    "seatBeretY": 0.63,
    "standShoeY": 0.28,
    "seatShoeY": 0.30,
    "shoulderY": 0.42,
    "shoulderX": 0.089
  }
}
```

新格式可寫顯示資訊與點擊區。`name` 缺省時用 `label`，兩者都沒有時顯示資料夾名稱。

- 新包建議用 1 至 64 個小寫英文字母、數字、底線或連字號作為 `id`。顯示名稱和資料夾可用中文，例如 `packs/方塊貓/character.json` 可填 `"id": "squarecat"`。
- 既有大寫英文字母會保留。選單把 `Cat` 和 `cat` 視為衝突，避免在不分大小寫的磁碟共用台詞。兩包都會標明衝突的資料夾，排除衝突再開選單即可。
- `dereqina` 保留給內建角色。未提供 ID 的舊包，以及上例只有舊式 `hitZones`、沿用 `dereqina` 的外部包，以完整資料夾名稱識別。若名稱不符合 ID 規則，請在 `character.json` 明確指定有效 ID。程式不會刪字湊成新 ID，也不會搬移舊資料。

```json
{
  "id": "my-character",
  "name": "我的角色",
  "version": "1.0",
  "zones": [
    {
      "name": "head",
      "standMinY": 0.76,
      "standMaxY": 1.0,
      "seatMinY": 0.57,
      "seatMaxY": 1.0,
      "action": "headPat",
      "dialogue": "head"
    }
  ]
}
```

座標是相對角色視窗的比例，原點在左下。`action` 用 `headPat` 或 `click`。`dialogue` 是台詞鍵，對應 `dialogue.json` 或使用者台詞檔的事件名。

## dialogue.json

已啟用且有效的自訂台詞優先，否則使用該包的預設台詞。外部角色包沒有可用台詞時保持安靜。德蕾琪娜的內建台詞只供內建角色使用。

例如把上例的 `name` 和 `dialogue` 都改成 `hat`，保留 `action` 為 `headPat`，就能用摸頭反應搭配 `hat|*|帽子專用句`。無預設台詞時，第一次開啟的空白範本會以註解列出 `general` 與該包的區域事件。

可用下面任一寫法：

```json
{
  "head": ["你好"],
  "general": ["我在這裡"]
}
```

```json
{
  "lines": [
    {"event": "head", "period": "*", "text": "你好"}
  ]
}
```

`period` 可為 `*`、`morning`、`day`、`evening`、`night`。單句最長 96 位元組。

## 自訂台詞

第一次開啟自訂台詞時，若角色包未提供預設台詞，範本會依序列出 `general` 和各區域事件。保留所有註解即可保持安靜。開啟已有的檔案不會覆寫內容。

有效的自訂檔會整份取代角色預設。若檔案停用、遺失或格式錯誤，會使用該角色包的預設台詞。格式錯誤時可在角色包選單查看原因，例如「dialogue.txt 第 3 行 · 無效時段」。修正後選「重新載入台詞」。若看到 `dialogue.json` 警告，請檢查包內預設檔並重新選包。

## 偏好

- 目前角色包記在 `pet.activePackId`，預設 `dereqina`。
- 德蕾琪娜繼續使用既有 `pet.*` 鍵、`dialogue.txt` 與 `pet.contacts.v1`。
- 其他角色的自訂台詞在設定目錄的 `characters/<id>/dialogue.txt`，偏好鍵為 `pet.pack.<id>.dialogue.builtin`。

## 驗證

開啟選單只讀 `manifest.json`（上限 2,000,000 位元組）與 `character.json`（上限 20,000 位元組），不讀 PNG 或解壓遮罩。列在選單中的包仍可能缺少必要動作或影格。

選包後會顯示「正在檢查」，目前角色繼續播放。連續選取或切回內建時，只有最後一次選擇能生效。驗證成功才更新勾選、偏好與台詞。失敗時仍使用原角色，可重開角色包選單查看缺少的片段或損毀的相對路徑，例如 `frames/walk/000.png`。補齊檔案後再選一次即可。

啟動時若上次使用的角色包發生下列問題，會退回內建德蕾琪娜，桌寵仍可操作：

- 選用的資料夾被刪除
- 缺少必要動作（例如 `idle`）
- `manifest.json` 或影格／遮罩損壞
- 尺寸為 0 或超過 2048
