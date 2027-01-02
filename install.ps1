#requires -Version 5.1
# Turnkey installer for Monster Hunter Wilds on Windows.

[CmdletBinding()]
param(
  [string]$GameDir,
  [ValidateSet("auto", "amd", "nvidia", "intel")]
  [string]$Gpu = "auto",
  [switch]$Offline,
  [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($Help) {
  Write-Host @"
Usage: install.ps1 [options]

  -GameDir DIR     MonsterHunterWilds directory
  -Gpu MODE        auto, amd, nvidia, or intel (default: auto)
  -Offline         Skip downloads; use cached files in %LOCALAPPDATA%\mhwilds-enhancement\cache
  -Help            Show this help

Windows setup installs REFramework, REFramework D2D, OptiScaler, the matching cyboman
FSR 4.1.2 override on AMD, the mod scripts, and the fur texture pak.
Frame generation is left off because MAKO and LSFG-VK are Linux-only.
"@
  exit 0
}

if (-not $GameDir) {
  $GameDir = $env:MHWILDS_DIR
}

function Get-ProjectDirectory {
  param([string]$ScriptRoot)

  if ($ScriptRoot -and (Test-Path -LiteralPath (Join-Path $ScriptRoot "windows-common.ps1"))) {
    return $ScriptRoot
  }

  $stateDirectory = Join-Path $env:LOCALAPPDATA "mhwilds-enhancement"
  $repoDirectory = Join-Path $stateDirectory "repo"
  $zipPath = Join-Path $repoDirectory "main.zip"
  New-Item -ItemType Directory -Force -Path $repoDirectory | Out-Null

  [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
  $webClient = New-Object System.Net.WebClient
  try {
    $webClient.DownloadFile("https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/archive/refs/heads/main.zip", $zipPath)
  } finally {
    $webClient.Dispose()
  }
  Expand-Archive -LiteralPath $zipPath -DestinationPath $repoDirectory -Force

  return (Join-Path $repoDirectory "mhwilds-steamdeck-enhancement-main")
}

$scriptRoot = ""
if (Get-Variable -Name "PSScriptRoot" -ErrorAction SilentlyContinue) {
  $scriptRoot = $PSScriptRoot
}
$projectRoot = Get-ProjectDirectory -ScriptRoot $scriptRoot
. (Join-Path $projectRoot "windows-common.ps1")

function Backup-GameFile {
  param(
    [string]$Path,
    [string]$BackupDirectory
  )

  if (-not (Test-Path -LiteralPath $Path)) {
    return
  }

  $backupPath = Join-Path $BackupDirectory ([System.IO.Path]::GetFileName($Path))
  Copy-Item -LiteralPath $Path -Destination $backupPath -Force
}

function Write-Utf8NoBomFile {
  param(
    [string]$Path,
    [string]$Text
  )

  $utf8NoBom = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
  [System.IO.File]::WriteAllText($Path, $Text, $utf8NoBom)
}

function Install-Reframework {
  param(
    [string]$GameDirectory,
    [string]$CacheDirectory,
    [string]$StateDirectory,
    [string]$BackupDirectory
  )

  Write-Log "Installing REFramework"
  $extractDirectory = Join-Path $StateDirectory "reframework"
  if (Test-Path -LiteralPath $extractDirectory) {
    Remove-Item -LiteralPath $extractDirectory -Recurse -Force
  }
  Expand-Archive -LiteralPath (Join-Path $CacheDirectory "REFramework.zip") -DestinationPath $extractDirectory -Force

  $dinputSource = Join-Path $extractDirectory "dinput8.dll"
  if (-not (Test-Path -LiteralPath $dinputSource)) {
    Stop-WithError "dinput8.dll missing from downloaded REFramework archive"
  }

  $dinputDestination = Join-Path $GameDirectory "dinput8.dll"
  Backup-GameFile -Path $dinputDestination -BackupDirectory $BackupDirectory
  Copy-Item -LiteralPath $dinputSource -Destination $dinputDestination -Force
}

function Install-ReframeworkD2D {
  param(
    [string]$GameDirectory,
    [string]$CacheDirectory,
    [string]$BackupDirectory
  )

  Write-Log "Installing REFramework D2D"
  $pluginPath = Join-Path $GameDirectory "reframework\plugins\reframework-d2d.dll"
  Backup-GameFile -Path $pluginPath -BackupDirectory $BackupDirectory
  Expand-Archive -LiteralPath (Join-Path $CacheDirectory "REFramework-D2D.zip") -DestinationPath $GameDirectory -Force
  if (-not (Test-Path -LiteralPath $pluginPath)) {
    Stop-WithError "reframework-d2d.dll missing from downloaded REFramework D2D archive"
  }
}

function Install-OptiScaler {
  param(
    [string]$GameDirectory,
    [string]$CacheDirectory,
    [string]$StateDirectory,
    [string]$BackupDirectory
  )

  Write-Log "Installing OptiScaler"
  $extractDirectory = Join-Path $StateDirectory "optiscaler"
  Expand-SevenZip -ArchivePath (Join-Path $CacheDirectory "OptiScaler.7z") -Destination $extractDirectory

  $optiScalerDll = Get-ChildItem -LiteralPath $extractDirectory -Recurse -Filter "OptiScaler.dll" |
    Select-Object -First 1
  if (-not $optiScalerDll) {
    Stop-WithError "OptiScaler.dll missing from downloaded OptiScaler archive"
  }

  $optiScalerRoot = $optiScalerDll.DirectoryName
  $dxgiDestination = Join-Path $GameDirectory "dxgi.dll"
  Backup-GameFile -Path $dxgiDestination -BackupDirectory $BackupDirectory
  Copy-Item -LiteralPath $optiScalerDll.FullName -Destination $dxgiDestination -Force

  $dllNames = @(
    "amd_fidelityfx_dx12.dll",
    "amd_fidelityfx_upscaler_dx12.dll",
    "amd_fidelityfx_framegeneration_dx12.dll",
    "amd_fidelityfx_vk.dll",
    "libxess.dll",
    "libxess_dx11.dll",
    "nvngx.dll",
    "nvapi64.dll",
    "d3dcompiler_47.dll"
  )
  foreach ($dllName in $dllNames) {
    $sourcePath = Join-Path $optiScalerRoot $dllName
    if (-not (Test-Path -LiteralPath $sourcePath)) {
      continue
    }

    $destinationPath = Join-Path $GameDirectory $dllName
    Backup-GameFile -Path $destinationPath -BackupDirectory $BackupDirectory
    Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Force
  }

  $d3d12Source = Join-Path $optiScalerRoot "D3D12_Optiscaler"
  if (Test-Path -LiteralPath $d3d12Source) {
    $d3d12Destination = Join-Path $GameDirectory "D3D12_Optiscaler"
    if (Test-Path -LiteralPath $d3d12Destination) {
      Remove-Item -LiteralPath $d3d12Destination -Recurse -Force
    }
    Copy-Item -LiteralPath $d3d12Source -Destination $GameDirectory -Recurse -Force
  }
}

function Install-CybomanFsr {
  param(
    [string]$GameDirectory,
    [string]$CacheDirectory,
    [string]$StateDirectory,
    [string]$FsrArchiveName
  )

  Write-Log "Installing cyboman FSR 4.1.2 Lite Lossy override ($FsrArchiveName)"
  $extractDirectory = Join-Path $StateDirectory "cyboman"
  Expand-SevenZip -ArchivePath (Join-Path $CacheDirectory $FsrArchiveName) -Destination $extractDirectory

  $lossyDll = Get-ChildItem -LiteralPath $extractDirectory -Recurse -Filter "amd_fidelityfx_upscaler_dx12.dll" |
    Where-Object { $_.FullName -match "4\.1\.2l-lossy" } |
    Select-Object -First 1
  if (-not $lossyDll) {
    Stop-WithError "4.1.2l-lossy upscaler DLL missing from downloaded cyboman archive"
  }

  $destinationPath = Join-Path $GameDirectory "amd_fidelityfx_upscaler_dx12.dll"
  Copy-Item -LiteralPath $lossyDll.FullName -Destination $destinationPath -Force
}

function Write-OptiScalerIni {
  param(
    [string]$ProjectRoot,
    [string]$GameDirectory,
    [string]$Upscaler,
    [string]$BackupDirectory
  )

  Write-Log "Writing Windows OptiScaler.ini"
  $templatePath = Join-Path $ProjectRoot "config\OptiScaler.ini"
  $iniText = [System.IO.File]::ReadAllText($templatePath, [System.Text.Encoding]::UTF8)

  $iniText = [regex]::Replace($iniText, "(?m)^FfxDx12Path[ \t]*=[^\r\n]*", "FfxDx12Path = auto")
  $iniText = [regex]::Replace($iniText, "(?m)^FfxDx12SRPath[ \t]*=[^\r\n]*", "FfxDx12SRPath = auto")
  $iniText = [regex]::Replace($iniText, "(?m)^FfxDx12FGPath[ \t]*=[^\r\n]*", "FfxDx12FGPath = auto")
  $iniText = [regex]::Replace($iniText, "(?m)^Dxgi[ \t]*=[^\r\n]*", "Dxgi = false")
  $iniText = [regex]::Replace($iniText, "(?m)^Dx12Upscaler[ \t]*=[^\r\n]*", "Dx12Upscaler = $Upscaler")

  $destinationPath = Join-Path $GameDirectory "OptiScaler.ini"
  Backup-GameFile -Path $destinationPath -BackupDirectory $BackupDirectory
  Write-Utf8NoBomFile -Path $destinationPath -Text $iniText
}

function Install-ModFiles {
  param(
    [string]$ProjectRoot,
    [string]$GameDirectory,
    [string]$BackupDirectory
  )

  Write-Log "Installing REFramework mod scripts"
  $autorunDirectory = Join-Path $GameDirectory "reframework\autorun"
  $dataDirectory = Join-Path $GameDirectory "reframework\data"
  New-Item -ItemType Directory -Force -Path $autorunDirectory | Out-Null
  New-Item -ItemType Directory -Force -Path $dataDirectory | Out-Null

  foreach ($scriptName in @(
    "SteamDeckEnhancement.lua",
    "DensityCulling.lua",
    "MakoFrameGeneration.lua",
    "OverlayLayout.lua",
    "DeckResolution.lua",
    "DeckRender.lua",
    "DeckCulling.lua",
    "DeckLights.lua",
    "DeckEnemies.lua",
    "DeckDither.lua",
    "DeckOverlay.lua",
    "DeckDecals.lua",
    "Switch2Cuts.lua"
  )) {
    $sourcePath = Join-Path $ProjectRoot ("autorun\" + $scriptName)
    Copy-Item -LiteralPath $sourcePath -Destination (Join-Path $autorunDirectory $scriptName) -Force
  }

  Write-Log "Installing Switch 2 CPU preset overrides"
  foreach ($relativePath in @(
    "STM\GameDesign\Common\Option\OptionCPUPresetData.user.3",
    "STM\System\SystemSetting\ThermalConductorManagerSetting.user.3"
  )) {
    $sourcePath = Join-Path $ProjectRoot ("natives\" + $relativePath)
    $destinationPath = Join-Path (Join-Path $GameDirectory "natives") $relativePath
    $destinationDirectory = Split-Path -Parent $destinationPath
    New-Item -ItemType Directory -Force -Path $destinationDirectory | Out-Null
    Backup-GameFile -Path $destinationPath -BackupDirectory $BackupDirectory
    Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Force
  }

  $settingsTemplatePath = Join-Path $ProjectRoot "config\SteamDeckEnhancement.json"
  $settingsText = [System.IO.File]::ReadAllText($settingsTemplatePath, [System.Text.Encoding]::UTF8)
  $settingsText = [regex]::Replace($settingsText, '"FrameGenerationProvider"\s*:\s*"[^"]*"',
    '"FrameGenerationProvider": "none"')
  $null = $settingsText | ConvertFrom-Json
  $settingsDestination = Join-Path $dataDirectory "SteamDeckEnhancement.json"
  Backup-GameFile -Path $settingsDestination -BackupDirectory $BackupDirectory
  Write-Utf8NoBomFile -Path $settingsDestination -Text $settingsText

  Write-Log "Installing fur texture pak"
  $pakDirectory = Join-Path $GameDirectory "pak_mods"
  New-Item -ItemType Directory -Force -Path $pakDirectory | Out-Null
  $furPakSource = Join-Path $ProjectRoot "config\FurAlpha.pak"
  $furPakDestination = Join-Path $pakDirectory "zz-fur-alpha.pak"
  Copy-Item -LiteralPath $furPakSource -Destination $furPakDestination -Force
}

$gameDirectory = Get-GameDirectory -GameDirectory $GameDir
if (-not $gameDirectory) {
  Stop-WithError "Game directory not found. Pass -GameDir PATH (the folder containing MonsterHunterWilds.exe)."
}
if (-not (Test-Path -LiteralPath (Join-Path $gameDirectory "MonsterHunterWilds.exe"))) {
  Stop-WithError "Not a Monster Hunter Wilds directory: $gameDirectory"
}
if (Get-Process -Name "MonsterHunterWilds" -ErrorAction SilentlyContinue) {
  Stop-WithError "Close Monster Hunter Wilds before installing"
}

$stateDirectory = Get-StateDirectory
$cacheDirectory = Get-CacheDirectory
$backupDirectory = Join-Path $stateDirectory ("backups\" + (Get-Date -Format "yyyyMMdd-HHmmss"))
New-Item -ItemType Directory -Force -Path $cacheDirectory | Out-Null
New-Item -ItemType Directory -Force -Path $backupDirectory | Out-Null

$gpuSelection = Get-GpuSelection -GpuOverride $Gpu
Write-Log "Game: $gameDirectory"
Write-Log "Backup: $backupDirectory"
if ($gpuSelection.Name) {
  Write-Log "GPU: $($gpuSelection.Name) ($($gpuSelection.Vendor))"
} else {
  Write-Log "GPU: $($gpuSelection.Vendor)"
}
Write-Log "Upscaler output: $($gpuSelection.Upscaler)"

$downloads = @(
  [pscustomobject]@{
    Name = "REFramework.zip"
    Url = "https://github.com/praydog/REFramework-nightly/releases/latest/download/REFramework.zip"
  },
  [pscustomobject]@{
    Name = "REFramework-D2D.zip"
    Url = "https://github.com/cursey/reframework-d2d/releases/latest/download/REFramework-D2D.zip"
  },
  [pscustomobject]@{
    Name = "OptiScaler.7z"
    Url = "https://github.com/optiscaler/OptiScaler/releases/download/v0.9.5/Optiscaler_0.9.5-final.20261116.7z"
  }
)
if ($gpuSelection.FsrArchiveName) {
  $downloads += [pscustomobject]@{
    Name = $gpuSelection.FsrArchiveName
    Url = "https://github.com/zgauthier2000/fsr4-shader-performance-overrides/releases/download/dll-2026-11-22/" + $gpuSelection.FsrArchiveName
  }
}

foreach ($download in $downloads) {
  $cachedPath = Join-Path $cacheDirectory $download.Name
  if ((Test-Path -LiteralPath $cachedPath) -and ((Get-Item -LiteralPath $cachedPath).Length -gt 0)) {
    Write-Log "Cached: $($download.Name)"

    continue
  }
  if ($Offline) {
    Stop-WithError "Offline install is missing cached file: $cachedPath"
  }

  Write-Log "Downloading $($download.Name)"
  Download-File -Uri $download.Url -Destination $cachedPath
}

Install-Reframework -GameDirectory $gameDirectory -CacheDirectory $cacheDirectory -StateDirectory $stateDirectory -BackupDirectory $backupDirectory
Install-ReframeworkD2D -GameDirectory $gameDirectory -CacheDirectory $cacheDirectory -BackupDirectory $backupDirectory
Install-OptiScaler -GameDirectory $gameDirectory -CacheDirectory $cacheDirectory -StateDirectory $stateDirectory -BackupDirectory $backupDirectory
if ($gpuSelection.FsrArchiveName) {
  Install-CybomanFsr -GameDirectory $gameDirectory -CacheDirectory $cacheDirectory -StateDirectory $stateDirectory -FsrArchiveName $gpuSelection.FsrArchiveName
}
Write-OptiScalerIni -ProjectRoot $projectRoot -GameDirectory $gameDirectory -Upscaler $gpuSelection.Upscaler -BackupDirectory $backupDirectory
Install-ModFiles -ProjectRoot $projectRoot -GameDirectory $gameDirectory -BackupDirectory $backupDirectory

Write-Log "Done."
if ($gpuSelection.Vendor -eq "nvidia") {
  Write-Log "Set the in-game Upscaling option to DLSS."
} elseif ($gpuSelection.Vendor -eq "amd" -or $gpuSelection.Vendor -eq "intel") {
  Write-Log "Set the in-game Upscaling option to FSR 3.1."
} else {
  Write-Log "Select an Upscaling option in the game settings."
}
if ($gpuSelection.Vendor -eq "amd" -and -not $gpuSelection.FsrArchiveName) {
  Write-Log "No cyboman FSR4 override was installed for this AMD GPU; OptiScaler will use its bundled FSR files."
}
Write-Log "Frame generation is off. MAKO and LSFG-VK are Linux-only; use the OptiScaler overlay or Lossless Scaling if wanted."
Write-Log "config.ini was left unchanged. Set display and graphics options in game."
Write-Log "No Steam launch options are needed on Windows."
Write-Log "REFramework and OptiScaler both default to Insert; change one of them to avoid the menu conflict."
Write-Log "Run uninstall.ps1 in this folder to remove the installed files."
