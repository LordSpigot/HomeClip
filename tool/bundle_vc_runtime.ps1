# Copies the Visual C++ runtime DLLs next to homeclip.exe, so HomeClip starts
# on PCs without the "Visual C++ Redistributable" installed.
# Prefers Visual Studio's redistributable folder for the requested
# architecture (x64 or arm64); falls back to the runner's System32.
param(
  [Parameter(Mandatory = $true)][ValidateSet('x64', 'arm64')][string]$Arch,
  [Parameter(Mandatory = $true)][string]$Release
)
$ErrorActionPreference = 'Stop'
$dlls = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')

$sourceDir = $null
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (Test-Path $vswhere) {
  $vs = & $vswhere -latest -products * -property installationPath
  if ($vs) {
    $crt = Get-ChildItem -Path (Join-Path $vs 'VC\Redist\MSVC') -Directory -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending |
      ForEach-Object { Get-ChildItem -Path (Join-Path $_.FullName $Arch) -Directory -Filter 'Microsoft.VC14*.CRT' -ErrorAction SilentlyContinue } |
      Select-Object -First 1
    if ($crt) { $sourceDir = $crt.FullName }
  }
}
if (-not $sourceDir) {
  Write-Host "::warning::VC redist folder for $Arch not found, using System32"
  $sourceDir = Join-Path $env:WINDIR 'System32'
}
Write-Host "VC runtime source: $sourceDir"

foreach ($dll in $dlls) {
  $source = Join-Path $sourceDir $dll
  if (Test-Path $source) {
    Copy-Item -Force $source $Release
    Write-Host "Bundled $dll"
  } else {
    Write-Host "::warning::$dll not found in $sourceDir"
  }
}
