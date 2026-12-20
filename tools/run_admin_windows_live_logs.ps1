$ErrorActionPreference = 'Stop'

$app = 'C:\Allin1AdminWindows\app\allin1_admin.exe'
$logDir = 'C:\Allin1AdminWindows\logs'
$logFile = Join-Path $logDir 'admin-live.log'

if (-not (Test-Path -LiteralPath $app)) {
  throw "Admin Windows executable not found: $app"
}

New-Item -ItemType Directory -Force -Path $logDir | Out-Null

Get-Process allin1_admin -ErrorAction SilentlyContinue |
  Where-Object { $_.Path -eq $app } |
  ForEach-Object { Stop-Process -Id $_.Id -Force }

Write-Host "Starting MyAllin1 Admin with live console logs..."
Write-Host "Log file: $logFile"
Write-Host "Press Ctrl+C to stop the monitor and the app."

& $app '--console' 2>&1 |
  Tee-Object -FilePath $logFile -Append

Write-Host "Admin app exited with code $LASTEXITCODE"
