$projectRoot = 'C:\Projects\Allin1'
$scriptPath = Join-Path $projectRoot 'tools\chitti_team_relay.js'
$existing = Get-CimInstance Win32_Process -Filter "Name='node.exe'" |
    Where-Object { $_.CommandLine -like '*chitti_team_relay.js*' }
if ($existing) { return }

$logDir = Join-Path $projectRoot 'tmp'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
Start-Process -FilePath 'C:\Program Files\nodejs\node.exe' `
    -ArgumentList @($scriptPath, '--firebase-cli-account') `
    -WorkingDirectory $projectRoot `
    -WindowStyle Hidden `
    -RedirectStandardOutput (Join-Path $logDir 'chitti-team-relay-out.log') `
    -RedirectStandardError (Join-Path $logDir 'chitti-team-relay-err.log')
