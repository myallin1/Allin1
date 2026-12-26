param(
  [ValidateSet('debug', 'release')]
  [string]$Mode = 'debug',
  [switch]$InstallM33,
  [string]$AdbSerial = ''
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
  Write-Host "=== [1/2] Building Admin Android APK ($Mode) ===" -ForegroundColor Cyan
  flutter build apk "--$Mode" --flavor admin -t lib/main_admin.dart
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

  $apkPath = if ($Mode -eq 'release') {
    'build\app\outputs\flutter-apk\app-admin-release.apk'
  } else {
    'build\app\outputs\flutter-apk\app-admin-debug.apk'
  }
  Write-Host "APK ready: $apkPath" -ForegroundColor Green

  if ($InstallM33) {
    $adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
    if (-not (Test-Path $adb)) {
      throw "adb.exe not found at $adb"
    }
    $adbArgs = @()
    if ($AdbSerial.Trim().Length -gt 0) {
      $adbArgs += @('-s', $AdbSerial.Trim())
    }
    Write-Host "Installing $apkPath in-place (-r) to M33..." -ForegroundColor Cyan
    & $adb @adbArgs install -r $apkPath
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
  }

  $corruptZip = 'build\windows\x64\firebase_cpp_sdk_windows_13.13.1.zip'
  $extractedSdk = 'build\windows\x64\extracted\firebase_cpp_sdk_windows'
  $libPath = Join-Path $extractedSdk 'libs\windows\VS2019\MD\x64\Debug\firebase_firestore.lib'
  if (-not (Test-Path $libPath)) {
    Write-Host "Resetting Windows Firebase SDK / CMakeCache before build..." -ForegroundColor Yellow
    Remove-Item -Force -ErrorAction SilentlyContinue $corruptZip
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $extractedSdk
    Remove-Item -Force -ErrorAction SilentlyContinue 'build\windows\x64\CMakeCache.txt'
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue 'build\windows\x64\CMakeFiles'
  }

  Write-Host "=== [2/2] Building Admin Windows Desktop ($Mode) ===" -ForegroundColor Cyan
  flutter build windows "--$Mode" -t lib/main_admin.dart
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

  $exeDir = if ($Mode -eq 'release') { 'Release' } else { 'Debug' }
  $exePath = "build\windows\x64\runner\$exeDir\allin1_admin.exe"
  Write-Host "Windows EXE ready: $exePath" -ForegroundColor Green
} finally {
  Pop-Location
}
