$ErrorActionPreference = 'Stop'
$bundle = 'build/windows/x64/runner/Release'
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$crt = Get-ChildItem "$vs/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT" -Directory |
    Sort-Object { [version]$_.Parent.Parent.Name } -Descending | Select-Object -First 1
if (!$crt) { throw 'Visual C++ redistribution directory missing' }
Copy-Item "$($crt.FullName)/*.dll" $bundle
$iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
if (!(Test-Path $iscc)) { choco install innosetup --no-progress -y }
& $iscc "/DBuildVersion=$env:VERSION" packaging/windows.iss
if ($LASTEXITCODE) { throw 'Inno Setup failed' }

$destination = Join-Path $env:RUNNER_TEMP 'installed-archive'
$installer = Get-Item "dist/record-everything-$env:VERSION-windows-x64.exe"
$installed = Start-Process $installer.FullName -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',"/DIR=`"$destination`"" -WindowStyle Hidden -Wait -PassThru
if ($installed.ExitCode) { throw 'Offline installer failed' }
foreach ($required in @('flutter_windows.dll','msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll')) {
    if (!(Test-Path (Join-Path $destination $required))) { throw "Missing bundled $required" }
}
$env:RECORD_EVERYTHING_SMOKE = '1'
$app = Start-Process (Join-Path $destination 'record_everything.exe') -PassThru -WindowStyle Hidden
if (!$app.WaitForExit(60000) -or $app.ExitCode -ne 0) { throw 'Installed application failed to start' }
