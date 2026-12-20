$projectRoot = 'C:\Projects\Allin1'
$scriptPath = Join-Path $projectRoot 'tools\laptop_presence_agent.js'
$existing = Get-CimInstance Win32_Process -Filter "Name='node.exe'" |
    Where-Object { $_.CommandLine -like '*laptop_presence_agent.js*' }
if ($existing) { return }

$logDir = Join-Path $projectRoot 'tmp'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
Start-Process -FilePath 'C:\Program Files\nodejs\node.exe' `
    -ArgumentList @($scriptPath, '--firebase-cli-account') `
    -WorkingDirectory $projectRoot `
    -WindowStyle Hidden `
    -RedirectStandardOutput (Join-Path $logDir 'laptop-presence-out.log') `
    -RedirectStandardError (Join-Path $logDir 'laptop-presence-err.log')
