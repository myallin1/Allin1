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

# Native Flutter writes normal startup diagnostics to stderr. PowerShell treats
# that stream as a terminating error when ErrorActionPreference is Stop, which
# used to kill this monitor before the app could emit later logs. Keep strict
# handling for setup above, but merge the app's stderr without promoting it to
# a terminating PowerShell error.
$oldErrorActionPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
  & $app '--console' 2>&1 |
    Tee-Object -FilePath $logFile -Append
} finally {
  $ErrorActionPreference = $oldErrorActionPreference
}

Write-Host "Admin app exited with code $LASTEXITCODE"
