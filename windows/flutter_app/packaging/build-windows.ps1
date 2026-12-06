param([string]$Flutter = "flutter", [string]$InnoSetup, [string]$OutputDirectory)
$ErrorActionPreference = "Stop"
$project = Split-Path -Parent $PSScriptRoot
if (!$OutputDirectory) { $OutputDirectory = Join-Path $project "..\release" }
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
Push-Location $project
try {
  & $Flutter pub get --enforce-lockfile
  if ($LASTEXITCODE -ne 0) { throw "Dependency resolution failed." }
  & $Flutter analyze --no-pub --no-fatal-infos
  if ($LASTEXITCODE -ne 0) { throw "Flutter analyze failed." }
  & $Flutter test --no-pub
  if ($LASTEXITCODE -ne 0) { throw "Flutter tests failed." }
  & $Flutter build windows --release --no-pub
  if ($LASTEXITCODE -ne 0) { throw "Windows Flutter build failed." }
  $bundle = Get-ChildItem (Join-Path $project "build\windows") -Directory |
    ForEach-Object { Join-Path $_.FullName "runner\Release" } |
    Where-Object { Test-Path (Join-Path $_ "planora.exe") } |
    Select-Object -First 1
  if (!$bundle) { throw "Windows release bundle was not found." }
  $arch = if ($bundle -match '[\\/]arm64[\\/]') { 'arm64' } else { 'x64' }
  New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
  if (!$InnoSetup) {
    $probe = Get-Command "ISCC.exe" -ErrorAction SilentlyContinue
    if ($probe) { $InnoSetup = $probe.Source }
    elseif (${env:ProgramFiles(x86)}) { $InnoSetup = Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe" }
  }
  if ($InnoSetup -and (Test-Path $InnoSetup)) {
    & $InnoSetup "/DBundleDir=$bundle" "/DPackageArch=$arch" "/DOutputFolder=$OutputDirectory" (Join-Path $PSScriptRoot "Planora.iss")
    if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed." }
    Get-FileHash -Algorithm SHA256 (Join-Path $OutputDirectory "Planora-2.5.6-Windows-$arch-Setup.exe")
  } else {
    Write-Warning "Inno Setup is not installed. Only the native executable bundle was produced."
  }
  Write-Output $bundle
} finally { Pop-Location }
