# 角色包

單視窗一次只載入一個角色包。把資料夾放進角色包目錄後，從選單「角色包」切換即可。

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

新格式可寫顯示資訊與資料驅動點擊區。缺 `id` 時視為 `dereqina`。`name` 缺省時用 `label`。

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

切換到該角色包時，優先使用包內預設台詞。缺檔或格式錯誤時，退回程式內建台詞。使用者自訂台詞檔不受影響。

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

## 偏好

- 目前角色包記在 `pet.activePackId`，預設 `dereqina`。
- 德蕾琪娜繼續使用既有 `pet.*` 鍵、`dialogue.txt` 與 `pet.contacts.v1`。
- 其他角色的自訂台詞在設定目錄的 `characters/<id>/dialogue.txt`，偏好鍵為 `pet.pack.<id>.dialogue.builtin`。

## 驗證

啟動與打開選單時會掃描 `packs/`。能通過載入檢查的包才會出現在選單。

下列情況會退回內建德蕾琪娜，桌寵仍可操作：

- 選用的資料夾被刪除
- 缺少必要動作（例如 `idle`）
- `manifest.json` 或影格／遮罩損壞
- 尺寸為 0 或超過 2048
