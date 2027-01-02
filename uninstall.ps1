#requires -Version 5.1
# Remove the Monster Hunter Wilds Enhancement and its managed components on Windows.

[CmdletBinding()]
param(
  [string]$GameDir,
  [switch]$DryRun,
  [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($Help) {
  Write-Host @"
Usage: uninstall.ps1 [options]

  -GameDir DIR  MonsterHunterWilds directory
  -DryRun       Print the files that would be removed
  -Help         Show this help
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

function Remove-ManagedPath {
  param([string]$Path)

  if (-not (Test-Path -LiteralPath $Path)) {
    return
  }

  if ($DryRun) {
    Write-Log "Would remove: $Path"

    return
  }

  Remove-Item -LiteralPath $Path -Recurse -Force
  Write-Log "Removed: $Path"
}

$gameDirectory = Get-GameDirectory -GameDirectory $GameDir
if (-not $gameDirectory) {
  Stop-WithError "Game directory not found. Pass -GameDir PATH (the folder containing MonsterHunterWilds.exe)."
}
if (Get-Process -Name "MonsterHunterWilds" -ErrorAction SilentlyContinue) {
  Stop-WithError "Close Monster Hunter Wilds before uninstalling"
}

$stateDirectory = Get-StateDirectory
Write-Log "Game: $gameDirectory"

$relativePaths = @(
  "reframework\autorun\SteamDeckEnhancement.lua",
  "reframework\autorun\MakoFrameGeneration.lua",
  "reframework\autorun\DensityCulling.lua",
  "reframework\autorun\OverlayLayout.lua",
  "reframework\autorun\DeckResolution.lua",
  "reframework\autorun\DeckRender.lua",
  "reframework\autorun\DeckCulling.lua",
  "reframework\autorun\DeckLights.lua",
  "reframework\autorun\DeckEnemies.lua",
  "reframework\autorun\DeckDither.lua",
  "reframework\autorun\DeckOverlay.lua",
  "reframework\autorun\DeckDecals.lua",
  "reframework\autorun\OilwellBasinLite.lua",
  "reframework\autorun\Switch2Cuts.lua",
  "reframework\autorun\reframework-d2d.lua",
  "reframework\plugins\reframework-d2d.dll",
  "reframework\data\SteamDeckEnhancement.json",
  "reframework\data\reframework-d2d.json",
  "reframework\data\mako-render-conf.toml",
  "reframework\data\CulledNames.txt",
  "reframework\data\Switch2Cuts.txt",
  "pak_mods\zz-fur-alpha.pak",
  "natives\STM\GameDesign\Common\Option\OptionCPUPresetData.user.3",
  "natives\STM\System\SystemSetting\ThermalConductorManagerSetting.user.3",
  "dinput8.dll",
  "dxgi.dll",
  "OptiScaler.ini",
  "amd_fidelityfx_dx12.dll",
  "amd_fidelityfx_upscaler_dx12.dll",
  "amd_fidelityfx_framegeneration_dx12.dll",
  "amd_fidelityfx_vk.dll",
  "libxess.dll",
  "libxess_dx11.dll",
  "nvngx.dll",
  "nvapi64.dll",
  "d3dcompiler_47.dll",
  "D3D12_Optiscaler"
)
foreach ($relativePath in $relativePaths) {
  Remove-ManagedPath -Path (Join-Path $gameDirectory $relativePath)
}

$resolutionLogs = @(Get-ChildItem -Path (Join-Path $gameDirectory "reframework\data\ResolutionLog-v*") -ErrorAction SilentlyContinue)
foreach ($resolutionLog in $resolutionLogs) {
  Remove-ManagedPath -Path $resolutionLog.FullName
}

foreach ($stateSubdirectory in @("cache", "repo", "reframework", "optiscaler", "cyboman")) {
  Remove-ManagedPath -Path (Join-Path $stateDirectory $stateSubdirectory)
}

if ($DryRun) {
  Write-Log "Dry run complete. Nothing was changed."

  return
}

Write-Log "Uninstall complete. Backups were kept in: $(Join-Path $stateDirectory 'backups')"
