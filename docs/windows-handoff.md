# Windows Codex 接手測試｜角色包修正

目標是驗證 v0.9.6 之後的 main。現有 Release 不含修正，兩者版本字串相同，請以提交 SHA 和 Actions run ID 識別。只做驗收與回報，不發布、不覆蓋安裝、不使用真實帳號。

## 取得同一提交的 Windows 成品

在 Windows 10 x64 或 Windows 11 的拋棄式測試環境中執行。使用乾淨的測試使用者，避免讀寫日常的偏好或台詞。在包含這份文件的 Git 工作目錄，以已登入 GitHub CLI 的 PowerShell 取得成品。若在另一台機器下載，只把解壓後的成品帶進測試環境。

```powershell
$ErrorActionPreference = 'Stop'
$sha = git rev-parse HEAD
$run = gh run list --workflow ci.yml --branch main --commit $sha --status success --limit 1 --json databaseId --jq '.[0].databaseId'
if (!$run -or $run -eq 'null') { throw '找不到該提交的成功 CI' }
$work = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
gh run download $run -n dereqina-windows-0.9.6 -D $work
$zip = Join-Path $work 'DereqinaPet-windows-0.9.6.zip'
Get-FileHash $zip -Algorithm SHA256
Expand-Archive $zip (Join-Path $work 'app')
Set-Location (Join-Path $work 'app')
$p = Start-Process .\DereqinaPet.exe -ArgumentList '--self-test' -Wait -PassThru -RedirectStandardOutput ..\out.txt -RedirectStandardError ..\err.txt
Get-Content ..\out.txt, ..\err.txt
if ($p.ExitCode -ne 0) { throw '內建資源自測失敗' }
```

自測應通過並列出 29 個動作。CI 的 Windows 工作會執行 [主機端回歸測試](../windows/tests/host_tests.cpp)，共用[測試案例](../linux/tests/host_tests.cpp)。這些測試覆蓋控制器與部分 Extras，仍需下列 Win32 視窗、選單與檔案實測。

## 隔離測試資料

以下命令只在乾淨測試環境的解壓目錄執行。複用成品原有影格，不修改原件。清單末尾加換行以區別內建包。A 只有 wriggle 額外動作，B 有預設句，C 用於失敗測試。

```powershell
$root = Join-Path $env:APPDATA 'DereqinaPet'
if (Test-Path $root) { throw '已有使用資料，請改用乾淨測試環境' }
$packs = Join-Path $root 'packs'
New-Item -ItemType Directory -Path $packs -Force | Out-Null
$utf = [Text.UTF8Encoding]::new($false)
foreach ($id in 'qa-a','qa-b','qa-c') {
    $dir = Join-Path $packs $id
    Copy-Item .\pack $dir -Recurse
    [IO.File]::AppendAllText("$dir\manifest.json", "`n", $utf)
    $meta = @{id=$id; name=$id; zones=@(@{name='hat';standMinY=0.72;standMaxY=1;seatMinY=0.56;seatMaxY=1;action='headPat';dialogue='hat'})}
    [IO.File]::WriteAllText("$dir\character.json", ($meta | ConvertTo-Json -Depth 8), $utf)
}
[IO.File]::WriteAllText("$packs\qa-b\dialogue.json", '{"hat":["B-default"]}', $utf)
$extra = "$packs\qa-a\Extras"
Copy-Item .\Extras $extra -Recurse
$m = Get-Content "$extra\manifest.json" -Raw -Encoding UTF8 | ConvertFrom-Json
$m.clips = @($m.clips | Where-Object { $_.id -eq 'wriggle' })
if ($m.clips.Count -ne 1) { throw '檢查 Extras 版本' }
[IO.File]::WriteAllText("$extra\manifest.json", ($m | ConvertTo-Json -Depth 16 -Compress), $utf)
Start-Process .\DereqinaPet.exe
```

## 實機驗收順序

保持正常互動模式，預留氣泡空間。單擊後等雙擊判定結束，發話間隔至少 6 秒。近期重複句可能被略過，必要時重啟再測。

| 測項 | 操作與通過條件 |
| --- | --- |
| 選單掃描 | 連開角色包選單 10 次，列出 A、B、C。記錄首次和後續中位數。若有 Process Monitor，依程序與 packs 路徑過濾，未切換前不得讀取外部 PNG 或遮罩。 |
| 右行 | 切 A，觀察向右起步、走路、停止及折返。三段皆鏡像，移動時不閃回待機。切回內建確認原生右行。 |
| 無預設句 | 選 A，單擊帽子，不應說德蕾琪娜台詞。開啟台詞檔應只有說明與註解範例 #general、#hat。 |
| hat 與 headPat | 在 A 台詞檔加入 `hat|*|A-one`，儲存並重新載入。單擊帽子顯示 A-one，走摸頭反應，缺 nuzzle 時用 greeting，不能判成衣服。坐姿再測一次。 |
| 首次切換 | 切 B，首次點帽子應為 B-default。再將 B 自訂檔改成 `hat|*|B-one`，重新載入。確認 characters/qa-a 與 characters/qa-b 下的 dialogue.txt 各自獨立。交替切換、重啟後首次點擊只用當前角色的句子。 |
| 延遲驗證 | 停在 B，執行下方命令暫時改名 C 的影格。重開選單仍列 C，選取後顯示失敗原因，B 的勾選、台詞及重啟後選擇不變。還原後 C 可以載入。 |
| 提醒回歸 | 使用測試環境的短計時提醒，記錄設定、到期、休眠及喚醒時間，確認沒有重複或遺失。先前模擬時鐘不一致已修正，若失敗請分開記錄實機與模擬結果。 |

```powershell
$frame = "$packs\qa-c\frames\walk\000.png"
Rename-Item $frame '000.png.hold'
# 完成失敗驗證後才執行下一行
Rename-Item "$frame.hold" '000.png'
```

回報請附 SHA、run ID、ZIP SHA256、Windows 版本、顯示縮放、時區、自測輸出和每項通過／失敗／未測。失敗時附最短重現步驟、預期與實際結果。只保留去識別化紀錄，完成後關閉測試環境。
