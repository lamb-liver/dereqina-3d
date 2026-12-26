# Build the standalone demo with the same runtime objects as the C probe.
param([string]$CompilerDir="C:\msys64\mingw64\bin",
      [string]$Destination=(Join-Path $env:TEMP ("C-Preview-"+[guid]::NewGuid())))
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot/../..").Path
$out=(New-Item -ItemType Directory -Path $Destination).FullName
$probe=& "$PSScriptRoot/build-native.ps1" -CompilerDir $CompilerDir
$obj=Split-Path $probe
Push-Location $root
try {
    $measurement=(& $probe --measure-margin | Select-Object -Last 1)
    if ($LASTEXITCODE -or $measurement -notmatch 'margin_px=(\d+)$') {throw 'margin'}
    $margin=[int]$Matches[1]
} finally {Pop-Location}
$original=$env:Path
Push-Location $obj
try {
    $env:Path="$CompilerDir;$original"
    Copy-Item -LiteralPath "$root/windows/res/DereqinaPet.ico","$root/windows/res/DereqinaPet.manifest","$PSScriptRoot/preview.rc" -Destination $obj
    windres -O coff -c 65001 -i preview.rc -o preview.res
    if ($LASTEXITCODE) {throw 'resources'}
    g++ -std=c++17 -O2 -DNDEBUG -DC_PREVIEW "-DC_MARGIN_PX=$margin" -municode -mwindows -s -fno-access-control "-I$root/shared" "-I$root/windows/src" "$PSScriptRoot/native.cpp" (Get-ChildItem *.o).Name preview.res -static -ldwmapi -lshell32 -lcomdlg32 -lgdi32 -luser32 -lkernel32 -ladvapi32 -lole32 -lshcore -lwinhttp -lwinpthread -o DereqinaPreview.exe
    if ($LASTEXITCODE) {throw 'preview'}
    Copy-Item -LiteralPath DereqinaPreview.exe -Destination $out
    foreach($folder in 'pack','Extras') {
        Copy-Item -LiteralPath "$root/macos/$folder" -Destination $out -Recurse
    }
    Copy-Item -LiteralPath "$root/macos/NOTICE.txt","$root/LICENSE","$PSScriptRoot/preview.txt" -Destination $out
    Join-Path $out 'DereqinaPreview.exe'
} finally {
    $env:Path=$original
    Pop-Location
}
