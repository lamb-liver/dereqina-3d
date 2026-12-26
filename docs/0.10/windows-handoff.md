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
$repo = 'lamb-liver/dereqina-3d'
$branch = "integration/v$version"
$src = (Get-Location).Path
$root = Join-Path $env:APPDATA 'DereqinaPet'
if ((Test-Path $root) -or (Get-Process DereqinaPet -ErrorAction SilentlyContinue)) {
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
gh run download $run.databaseId --repo $repo --name "dereqina-windows-$version" --dir $work
if ($LASTEXITCODE) { throw '下載失敗，確認權限及成品是否過期' }
$zip = Join-Path $work "DereqinaPet-windows-$version.zip"
Get-FileHash -LiteralPath $zip -Algorithm SHA256
$app = Join-Path $work 'app'
Expand-Archive -LiteralPath $zip -DestinationPath $app
Set-Location -LiteralPath $app
foreach ($f in 'DereqinaPet.exe','pack\manifest.json','Extras\manifest.json','fonts\NaikaiFont-Regular.ttf') {
    if (!(Test-Path -LiteralPath $f)) { throw "缺少 $f" }
}
if ((Get-Item .\DereqinaPet.exe).VersionInfo.ProductVersion -ne $version) { throw '版本不符' }
$p = Start-Process .\DereqinaPet.exe -ArgumentList '--self-test' -Wait -PassThru -RedirectStandardOutput "$work\out.txt" -RedirectStandardError "$work\err.txt"
Get-Content "$work\out.txt","$work\err.txt"
if ($p.ExitCode -ne 0) { throw '內建包自測失敗' }
```

預期內建 29 個動作 ID。Windows CI 在 Linux 執行共用控制器測試及 MinGW 交叉編譯。它不涵蓋 Win32 的原生點擊、視窗、字體與 DPI。

## v0.10.0　選包、失敗回復與效能基準

留在解壓後的 app 目錄。只執行[既有測試資料步驟](../windows-handoff.md#隔離測試資料)的 PowerShell 區塊。它在乾淨測試帳戶產生 qa-a、qa-b、qa-c，啟動測試程式。不要執行舊文件的下載區塊。先跑[原有操作表](../windows-handoff.md#實機驗收順序)，再做下列補測。

1. 中文與空白路徑下啟動，確認內海字體、系統匣、懸停三點、左右走、拖曳與穿透切換。雙螢幕分別點桌面及一般程式，檢查不會誤隱藏。全螢幕避讓開啟時測進入與退出，記錄動態桌布軟體及螢幕配置。
2. 連開選單 10 次，分別記第一次與後九次中位時間。選包前不應解碼外部 PNG。清單與「提醒與電量 → 選擇影格包…」兩種入口都測。快速 A → B → A，最後一次選擇生效。驗證中可操作選單，結束後再啟動仍為正確包。
3. 只在測試副本把 C 的 walk/000.png 改名，重開清單再選 C。應顯示具體檔名或動作，保留 B 的畫面、勾選及偏好。還原再選成功。另測驗證途中移除 C、同 ID 大小寫衝突、中文資料夾配合法 ASCII ID、無效 ID 顯示原因。逐案還原。手動選取時避免讓同 ID 的第二份同時留在清單。
4. A 的 `%APPDATA%\DereqinaPet\characters\qa-a\dialogue.txt` 寫合法第一行及缺欄第二行，重新載入應指出第 2 行。移除壞行後恢復。核對 A 的 hat、B 的預設句和內建台詞互不串用，無預設句的包不得套用內建角色台詞。
5. 選取 C，正常結束，再把 C 暫移到測試帳戶的 packs 目錄外。重啟應有提示並回到內建，內建動作、點擊與右行仍可用。還原測試副本。每次切換前後記錄成功、取消、失敗、UI 等候及有無殘留錯誤。

## 回報與回退

每版分開附 PR、head SHA、base SHA、run URL、ZIP SHA-256、Windows 組建、CPU/GPU、記憶體、螢幕解析度與縮放率、桌布與電源模式。每項填「通過／失敗／未測」，寫明步驟、預期、實際、重現次數與時間點。失敗時只錄測試視窗，勿附憑證、完整使用者路徑、個人桌面或帳號資料。離開時正常結束測試程序，不覆蓋日用版。

整合者保留各分支與合併提交。用 `git log --first-parent --oneline` 核對版本。v0.10.0 的 A 合併點為 `9ed185c`，D 基準為 `a728216`。需要撤回時，在獲准的修復分支對相應合併點執行 `git revert -m 1 <合併提交>`，保留其他線與歷史。一般提交用 `git revert <提交>`。依賴項先逆序撤回，重跑該版 CI 及相關實機案例。Windows 驗收者只回報，不執行撤回。
