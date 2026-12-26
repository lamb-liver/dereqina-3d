# Run from PowerShell with a MinGW-w64 compiler. Build outside the source tree.
param([string]$CompilerDir="C:\msys64\mingw64\bin")
$ErrorActionPreference='Stop'
$originalPath=$env:Path
$root=(Resolve-Path "$PSScriptRoot/../..").Path
$out=Join-Path $env:TEMP ("dereqina-c-"+[guid]::NewGuid())
New-Item -ItemType Directory $out | Out-Null
Push-Location $out
try {
    $env:Path="$CompilerDir;$originalPath"
    $opts=@('-std=c++17','-DNDEBUG','-O2',"-I$root/shared","-I$root/windows/src")
    $files=(Get-ChildItem "$root/shared/*.cpp","$root/windows/src/*.cpp" -Exclude main_win.cpp,companion_rng.cpp).FullName
    g++ @opts -c @files
    if ($LASTEXITCODE) {throw 'compile'}
    # Internal access only for the probe translation unit. No product headers changed.
    g++ @opts -fno-access-control "$PSScriptRoot/native.cpp" (Get-ChildItem *.o).Name -static -ldwmapi -lshell32 -lcomdlg32 -lgdi32 -luser32 -lkernel32 -ladvapi32 -lole32 -lshcore -lwinhttp -lwinpthread -o probe.exe
    if ($LASTEXITCODE) {throw 'link'}
    Join-Path $out 'probe.exe'
} finally {
    $env:Path=$originalPath
    Pop-Location
}
