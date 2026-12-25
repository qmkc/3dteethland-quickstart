# One-click run with split (Windows, run_with_split): 分牙。一次匯入輸入資料夾內所有 STL 牙模，每筆輸出一個資料夾
# （內含每顆牙齒的 STL），使用 install.ps1 在 .\.runtime\ 裝好的獨立環境。
# 用法：.\scripts\run_with_split.bat [--input 輸入資料夾 (預設 input)] [--out-dir 輸出資料夾 (預設 output)]
# 參數直接傳給 infer.py，後面的會覆蓋預設值。

$ErrorActionPreference = "Stop"
# 從點開到結束的總時間 (老師記錄的時間，含啟動、模型載入，不含之後額外產生的 html)
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$ProjectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

$envPython = Join-Path $ProjectRoot ".runtime\micromamba\envs\3dteethland\python.exe"
if (-not (Test-Path $envPython)) {
    Write-Error "找不到虛擬環境，請先執行 .\scripts\install.ps1"
    exit 1
}

# 相對路徑以使用者目前所在位置為準：先轉成絕對路徑再切到專案根目錄
$pyArgs = @()
foreach ($a in $args) {
    if ($a -notlike "-*" -and (Test-Path -LiteralPath $a -ErrorAction SilentlyContinue)) {
        $a = (Resolve-Path -LiteralPath $a).Path
    }
    $pyArgs += $a
}
Set-Location $ProjectRoot

& $envPython infer.py landmarks --config teethland/config/config_local.yaml --devices 1 --input input --out-dir output --keep-intermediate @pyArgs
$exitCode = $LASTEXITCODE
$stopwatch.Stop()
Write-Host ("點開到結束總時間：{0:N3}秒" -f $stopwatch.Elapsed.TotalSeconds)
if ($exitCode -ne 0) {
    Write-Error "分牙失敗（infer.py 回傳代碼 $exitCode），請看上面的錯誤訊息。"
    exit 1
}

# 計時之外額外產生 html (不算進上面的時間)；--out-dir 若被覆蓋也要一起帶過去
$outDir = "output"
for ($i = 0; $i -lt $pyArgs.Count - 1; $i++) { if ($pyArgs[$i] -eq "--out-dir") { $outDir = $pyArgs[$i + 1] } }
& $envPython infer.py landmarks --html-only --out-dir $outDir
