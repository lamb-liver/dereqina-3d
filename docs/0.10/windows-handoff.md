# Windows Codex 接手｜v0.10 分版實機驗收

依序測三版。每次採用該 PR 最新成功的 Windows 產物，先測該版新增的項目，再回歸前版。上一版尚未合併時，後一版已含上游程式。各版分開報告。不要上傳角色素材、改日用設定、登入真實帳號、推送或發行。

| 候選分支 | 本輪重點 |
|---|---|
| `integration/v0.10.0` | A 角色包載入、台詞隔離、失敗回復，D 記錄 Windows 首次與重複操作成本 |
| `integration/v0.10.1` | B 菲歐妮外部包、抓起反向與放手，C 接地資料，D 長時間切換 |
| `integration/v0.10.2` | C 螢幕邊界、窗沿及不同縮放率，分辨獨立測試工具和產品行為 |

蕾米埃爾・影池獨舞安排在 v0.11。這輪不需要她的模型。v0.9.9 的六段內建動畫另在 PR #23。

## 取得對應的 Windows CI 成品

使用乾淨的 Windows 10/11 x64 測試帳戶、PowerShell 和已登入的 GitHub CLI。每次換版先正常結束前一次的測試程序，從獨立乾淨的測試環境開始。以下指令在倉庫根目錄執行，第一次先用 0.10.0。GitHub Actions 會測 PR 與基底的合併結果，記錄 head、base、run ID 與 ZIP 雜湊。若 PR 換基底或新增提交，重新確認 CI。

```powershell
$ErrorActionPreference = 'Stop'
$version = '0.10.0'
$repo = 'lamb-liver/desktop-pet'
$renamed = [version]$version -ge [version]'0.10.2'
$processName = if ($renamed) { 'DesktopPet' } else { 'DereqinaPet' }
$artifact = if ($renamed) { "desktop-pet-windows-$version" } else { "dereqina-windows-$version" }
$exe = "$processName.exe"
$branch = "integration/v$version"
$src = (Get-Location).Path
$root = Join-Path $env:APPDATA 'DereqinaPet'
if ((Test-Path $root) -or (Get-Process -Name DesktopPet,DereqinaPet -ErrorAction SilentlyContinue)) {
    throw '已有資料或執行個體，請改用乾淨的測試帳戶'
}
$pr = gh pr view $branch --repo $repo --json number,headRefOid,baseRefOid,baseRefName,url | ConvertFrom-Json
if ($LASTEXITCODE -or !$pr.headRefOid) { throw '找不到 PR' }
$pr
$runs = gh run list --repo $repo --workflow ci.yml --event pull_request --branch $branch --commit $pr.headRefOid --limit 10 --json databaseId,headSha,status,conclusion,url | ConvertFrom-Json
$run = $runs | Select-Object -First 1
if (!$run -or $run.headSha -ne $pr.headRefOid -or $run.conclusion -ne 'success') { throw '等本次 PR 的 CI 通過，勿改用舊檔' }
$run
$work = Join-Path $env:TEMP ("桌寵 驗收 " + [guid]::NewGuid())
gh run download $run.databaseId --repo $repo --name $artifact --dir $work
if ($LASTEXITCODE) { throw '下載失敗，確認權限及成品是否過期' }
$zip = Join-Path $work "$processName-windows-$version.zip"
Get-FileHash -LiteralPath $zip -Algorithm SHA256
$app = Join-Path $work 'app'
Expand-Archive -LiteralPath $zip -DestinationPath $app
Set-Location -LiteralPath $app
foreach ($f in $exe,'pack\manifest.json','Extras\manifest.json','fonts\NaikaiFont-Regular.ttf') {
    if (!(Test-Path -LiteralPath $f)) { throw "缺少 $f" }
}
if ((Get-Item -LiteralPath $exe).VersionInfo.ProductVersion -ne $version) { throw '版本不符' }
$p = Start-Process -FilePath (Join-Path $app $exe) -ArgumentList '--self-test' -Wait -PassThru -RedirectStandardOutput "$work\out.txt" -RedirectStandardError "$work\err.txt"
Get-Content "$work\out.txt","$work\err.txt"
if ($p.ExitCode -ne 0) { throw '內建包自測失敗' }
```

預期內建 29 個動作 ID。Windows CI 在 Linux 執行共用控制器測試及 MinGW 交叉編譯。它不涵蓋 Win32 的原生點擊、視窗、字體與 DPI。

## v0.10.0　選包、失敗回復與效能基準

留在解壓後的 app 目錄。以下沿用既有測試資料步驟，在乾淨帳戶產生 qa-a、qa-b、qa-c 並啟動對應版本。先跑[原有操作表](../windows-handoff.md#實機驗收順序)，再做下列補測。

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
Start-Process -FilePath (Join-Path $app $exe)
```

1. 中文與空白路徑下啟動，確認內海字體、系統匣、懸停三點、左右走、拖曳與穿透切換。雙螢幕分別點桌面及一般程式，檢查不會誤隱藏。全螢幕避讓開啟時測進入與退出，記錄動態桌布軟體及螢幕配置。
2. 連開選單 10 次，分別記第一次與後九次中位時間。選包前不應解碼外部 PNG。清單與「提醒與電量 → 選擇影格包…」兩種入口都測。快速 A → B → A，最後一次選擇生效。驗證中可操作選單，結束後再啟動仍為正確包。
3. 只在測試副本把 C 的 walk/000.png 改名，重開清單再選 C。應顯示具體檔名或動作，保留 B 的畫面、勾選及偏好。還原再選成功。另測驗證途中移除 C、同 ID 大小寫衝突、中文資料夾配合法 ASCII ID、無效 ID 顯示原因。逐案還原。手動選取時避免讓同 ID 的第二份同時留在清單。
4. A 的 `%APPDATA%\DereqinaPet\characters\qa-a\dialogue.txt` 寫合法第一行及缺欄第二行，重新載入應指出第 2 行。移除壞行後恢復。核對 A 的 hat、B 的預設句和內建台詞互不串用，無預設句的包不得套用內建角色台詞。
5. 選取 C，正常結束，再把 C 暫移到測試帳戶的 packs 目錄外。重啟應有提示並回到內建，內建動作、點擊與右行仍可用。還原測試副本。每次切換前後記錄成功、取消、失敗、UI 等候及有無殘留錯誤。

## v0.10.1　抓取、接地、換包與常駐資源

先跑前版操作表。qa-a 只有 wriggle，缺少 wind 時仍應維持抓起動作。內建德蕾琪娜與外部抓取分開記錄。清單選取時不要把外部包當成啟動參數傳給 --pack，否則會略過實際換包流程。

菲歐妮需另有已提供給測試者的本機接地版。核對資料夾 phoenix-fantasy、288 × 346、15 fps、24 段獨立動畫、26 個 ID、1,167 張 PNG。以[驗收摘要](results/B/FIO-01-contact.json)核對各段。工具和數值資料隨 PR，原始模型與角色包未公開。缺包時只將菲歐妮專屬項目列為未測，繼續 qa-a、內建與數值檢查。不要重新下載模型或改用其他角色冒充通過。

1. 一般互動、關閉低耗電及減少動態。分別抓頭、胸、偏心衣袖，抬高約 230 pt，向右拖、立刻左轉、急停，懸停至少 8 秒後放手。再測移動中放手、座姿抓起、拖到導引線後放手各 5 次。記錄身體偏離抓點、手臂突跳、蝴蝶結抖動、穿模、落地二次下蹲或回到窗沿後仍傾斜。透明留白應穿透。
2. 用 60 fps 錄角色視窗，排除游標、台詞、背景與位置變化。在停住後第 3 至 7 秒統計角色影格變化次數及最長連續停格。15 fps 目標約 60 次變化，若降至約 22 次或反覆凍住，附帶時間碼。外部擺角上限 7°。參考路徑在 Mac 約 0.48 秒回穩，請報 Windows 實測值。低耗電、減少動態另列。
3. 左右起步、巡航、收步、反向及坐下各觀察 5 次。以承重鞋跟、前掌及窗沿接觸點為準。數值模擬 1 pt 容差與肉眼觀察分開記錄。確認台詞只屬於當前角色，重新啟動後相同。
4. 固定螢幕與尺寸，暖機 60 秒。記錄待機、行走、長拖、收起、再次顯示各 60 秒。另做 50 次來回切換，每 10 次記一次回到同角色後的低點。用下列指令在各時段前後取樣，確認 PID 未變。CPU 秒差除以牆鐘秒數得到單核利用率。工作集、私有位元組分欄，工作集沒有回落不單獨判定洩漏。

```powershell
Get-Process -Name $processName | Select-Object Id,CPU,WorkingSet64,PrivateMemorySize64,Handles,Responding
Push-Location $src
try {
    if ((git rev-parse HEAD) -ne $pr.headRefOid) { throw '數值測試需要相同 PR 的原始碼' }
    node --test tests/character-geometry/geometry.test.mjs
    if ($LASTEXITCODE) { throw '幾何單元測試失敗' }
    node tests/character-geometry/run.mjs docs/0.10/results/C/FIO-01-contact.json > $null
    if ($LASTEXITCODE) { throw '接地資料未通過' }
} finally { Pop-Location }
```

建議 Node.js 24。修正版應有 180 案、7,200 項，最大誤差約 0.665 pt。舊 FIO-01.json 保留原本的失敗案例。

## v0.10.2　C 線 Windows 幾何與窗沿

先測 CI 的產品程式，再關閉它。檔案內容的產品名稱與檔案描述、系統匣提示、設定視窗及結束選單都應顯示「桌寵」。執行檔為 `DesktopPet.exe`，內建角色選項仍叫「德蕾琪娜」。下列測試只驗證 C 的幾何候選碼，產品尚未套用這套座標公式。[Windows 原生測試說明](results/C/handoff.md)及 [R3.1 紀錄](results/C/windows-r3.md)屬於先前環境。不得用舊 ZIP 或該次結果代替本次驗收。

在有 MinGW-w64、Node.js 24 的同一台測試機，以相同 PR head 的完整原始碼執行。腳本在 TEMP 建置測試工具，從倉庫根目錄讀取內建素材。若編譯器不在預設目錄，將其目錄傳給 build-native.ps1 的 -CompilerDir。缺少工具時仍可完成上一節的產品實測。

```powershell
Push-Location $src
try {
    if ((git rev-parse HEAD) -ne $pr.headRefOid) { throw '請核對驗收用原始碼' }
    node tests/character-geometry/run.mjs > $null
    if ($LASTEXITCODE) { throw '畫布模擬失敗' }
    $probe = & .\tests\character-geometry\build-native.ps1
    foreach ($mode in 'gait','gait-edge','gait-dpi') {
        & $probe $mode --no-paint
        if ($LASTEXITCODE) { throw "失敗 $mode" }
    }
} finally { Pop-Location }
```

- 合成資料預期 540 案、18,360 項檢查，含左右不等留白。gait-dpi 為參數模擬。標明工具、產品和真人目視各自的結果。
- 實機優先測單螢幕 125% 和兩台不同縮放率。三種大小、左右起收步、折返及兩側窗角都要測。在兩台螢幕間來回拖動 10 次，含副螢幕位於左方的負座標。記錄實際縮放率、抓點偏移、提前轉向、透明區誤點和滑腳。
- 使用測試視窗，從窗沿中央及兩角放手，確認導引線、坐下、移動視窗跟隨、遮住及關閉視窗後回落。各測抓頭和抓胸，記錄髮飾或鞋底裁切。缺少真實雙螢幕時明列未測。

## 回報與回退

每版分開附 PR、head SHA、base SHA、run URL、ZIP SHA-256、Windows 組建、CPU/GPU、記憶體、螢幕解析度與縮放率、桌布與電源模式。每項填「通過／失敗／未測」，寫明步驟、預期、實際、重現次數與時間點。失敗時只錄測試視窗，勿附憑證、完整使用者路徑、個人桌面或帳號資料。離開時正常結束測試程序，不覆蓋日用版。

整合者保留各分支與合併提交。用 `git log --first-parent --oneline` 核對版本。v0.10.0 的 A 合併點為 `9ed185c`，D 基準為 `a728216`。需要撤回時，在獲准的修復分支對相應合併點執行 `git revert -m 1 <合併提交>`，保留其他線與歷史。一般提交用 `git revert <提交>`。依賴項先逆序撤回，重跑該版 CI 及相關實機案例。Windows 驗收者只回報，不執行撤回。


v0.10.1 的 B、C 模擬器、D 追測、外部抓取合併點依序是 `2f40eb2`、`c1373ec`、`4cbc23d`、`fae5833`。C 的兩筆樣本為一般提交，撤回時先 `f7c20e9`、後 `4158120`。若移除模擬器，先處理引用它的測試入口與下游驗收。版本資源和文件各自保留提交。

v0.10.2 的 Windows 驗證工具合併點為 `8d3d37c`。撤回工具時，同步撤回引用它的 CI 檢查。原始 C 線、v0.10.1 的接地案例及其他工作線可保留。
