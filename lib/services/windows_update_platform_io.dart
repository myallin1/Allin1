import 'dart:io';

Future<bool> stageAndRestartWindowsUpdate({
  required String zipPath,
  required String executableName,
}) async {
  if (!Platform.isWindows) return false;

  final executable = File(Platform.resolvedExecutable);
  final targetDir = executable.parent.path;
  final script = File(
    '${Directory.systemTemp.path}\\allin1_update_${DateTime.now().microsecondsSinceEpoch}.ps1',
  );
  const scriptBody = r'''
param([int]$ParentPid, [string]$ZipPath, [string]$TargetDir, [string]$ExecutableName)
$ErrorActionPreference = 'Stop'
while (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue) {
  Start-Sleep -Milliseconds 500
}
$stage = Join-Path $env:TEMP ("allin1_stage_" + $ParentPid)
Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $stage -Force | Out-Null
Expand-Archive -LiteralPath $ZipPath -DestinationPath $stage -Force
Copy-Item -Path (Join-Path $stage '*') -Destination $TargetDir -Recurse -Force
Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $ZipPath -Force -ErrorAction SilentlyContinue
Start-Process -FilePath (Join-Path $TargetDir $ExecutableName)
Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
''';
  await script.writeAsString(scriptBody);
  await Process.start(
    'powershell.exe',
    <String>[
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      script.path,
      '-ParentPid',
      pid.toString(),
      '-ZipPath',
      zipPath,
      '-TargetDir',
      targetDir,
      '-ExecutableName',
      executableName,
    ],
    mode: ProcessStartMode.detached,
  );
  // The detached updater waits for this process to exit before replacing
  // files, then starts the same executable again.
  exit(0);
}
