param(
  [Parameter(Mandatory)][string]$Version,
  [Parameter(Mandatory)][string]$BuildName
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$art = Join-Path $root 'build/installer-art'
$dist = Join-Path $root 'build/distribution'
$release = Join-Path $root 'build/windows/x64/runner/Release'
New-Item -Path $dist,$art -ItemType Directory -Force | Out-Null

# Bundle MSVC Release CRT DLLs beside stageview.exe for clean classroom machines.
$vswhere = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft Visual Studio/Installer/vswhere.exe'
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$runtime = Get-ChildItem -Path (Join-Path $vs 'VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT') -Directory |
    Sort-Object FullName -Descending | Select-Object -First 1
if (!$runtime) { throw 'No release CRT found' }
Get-ChildItem -LiteralPath $runtime.FullName -Filter '*.dll' | Copy-Item -Destination $release
if (!(Test-Path (Join-Path $release 'stageview.exe'))) { throw 'Missing stageview.exe in Release output' }
if (!(Test-Path (Join-Path $release 'msvcp140.dll'))) { throw 'Missing Visual C++ runtime' }

# Generate crisp MD3-styled installer wizard BMPs from icon512.png
Add-Type -AssemblyName System.Drawing
$mark = [Drawing.Image]::FromFile((Join-Path $root 'assets/icons/icon512.png'))
function New-WizardArtwork([string]$FileName,[int]$CanvasWidth,[int]$CanvasHeight) {
  $bmp = [Drawing.Bitmap]::new($CanvasWidth,$CanvasHeight,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
  $g = [Drawing.Graphics]::FromImage($bmp)
  $navy = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#1A2438'))
  $blue = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#1A64E8'))
  try {
    $g.SmoothingMode = 'AntiAlias'
    $g.InterpolationMode = 'HighQualityBicubic'
    if ($FileName -eq 'mark') {
      $g.Clear([Drawing.ColorTranslator]::FromHtml('#F4F7FC'))
      $g.DrawImage($mark, 6, 6, $CanvasWidth - 12, $CanvasHeight - 12)
    } else {
      $g.Clear([Drawing.ColorTranslator]::FromHtml('#111622'))
      $g.FillEllipse($navy, -180, 420, 560, 560)
      $g.FillEllipse($blue, 90, 520, 400, 400)
      $g.DrawImage($mark, 62, 160, 204, 204)
    }
    $bmp.Save((Join-Path $art "$FileName.bmp"),[Drawing.Imaging.ImageFormat]::Bmp)
  } finally {
    $navy.Dispose(); $blue.Dispose(); $g.Dispose(); $bmp.Dispose()
  }
}
try {
  New-WizardArtwork 'mark' 112 112
  New-WizardArtwork 'side' 328 628
} finally { $mark.Dispose() }

# Also produce portable ZIP archive
$portableZip = Join-Path $dist "StageView-$BuildName-win-x64-portable.zip"
Compress-Archive -Path (Join-Path $release '*') -DestinationPath $portableZip -Force
$zipHash = (Get-FileHash -LiteralPath $portableZip -Algorithm SHA256).Hash.ToLowerInvariant()
"$zipHash  $(Split-Path $portableZip -Leaf)" | Set-Content -LiteralPath "$portableZip.sha256" -Encoding ascii

# Build Inno Setup single-file installer
$iscc = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Inno Setup 6/ISCC.exe'
if (!(Test-Path -LiteralPath $iscc)) {
  if (!$env:GITHUB_ACTIONS) { throw 'Inno Setup 6 is required' }
  choco install innosetup --version=6.4.3 -y --no-progress --allow-downgrade
  if ($LASTEXITCODE -ne 0) { throw 'Inno Setup installation failed' }
}

$numVer = ($Version -replace '-.*$','') + '.0'
& $iscc "/DProductVersion=$Version" "/DVersionFourPart=$numVer" "/DBuildName=$BuildName" (Join-Path $PSScriptRoot 'stageview.iss')
if ($LASTEXITCODE -ne 0) { throw 'ISCC failed' }

$package = Get-Item -LiteralPath (Join-Path $dist "StageView-$BuildName-Setup-x64.exe")
$digest = (Get-FileHash -LiteralPath $package.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
"$digest  $($package.Name)" | Set-Content -LiteralPath "$($package.FullName).sha256" -Encoding ascii
