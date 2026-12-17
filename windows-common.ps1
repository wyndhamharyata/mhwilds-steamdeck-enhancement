# Shared helpers for the Windows installer and uninstaller.

$script:FsrArchiveByFamily = @{
  rx6000 = "fsr4.1.2-cyboman-rx6000-2026-11-22.7z"
  rx7000 = "fsr4.1.2-cyboman-rx7000-2026-11-22.7z"
  rdna2 = "fsr4.1.2-igpu-cyboman-rdna2-2026-11-22.7z"
  rdna3 = "fsr4.1.2-igpu-cyboman-rdna3-2026-11-22.7z"
}

function Write-Log {
  param([string]$Message)

  Write-Host "[mhwilds-enhancement] $Message"
}

function Stop-WithError {
  param([string]$Message)

  throw $Message
}

function Get-StateDirectory {
  return (Join-Path $env:LOCALAPPDATA "mhwilds-enhancement")
}

function Get-CacheDirectory {
  return (Join-Path (Get-StateDirectory) "cache")
}

function Download-File {
  param(
    [string]$Uri,
    [string]$Destination
  )

  $parentDirectory = Split-Path -Parent $Destination
  if (-not (Test-Path -LiteralPath $parentDirectory)) {
    New-Item -ItemType Directory -Force -Path $parentDirectory | Out-Null
  }

  $partialPath = "$Destination.part"
  if (Test-Path -LiteralPath $partialPath) {
    Remove-Item -LiteralPath $partialPath -Force
  }

  [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
  $webClient = New-Object System.Net.WebClient
  try {
    $webClient.DownloadFile($Uri, $partialPath)
  } finally {
    $webClient.Dispose()
  }

  Move-Item -LiteralPath $partialPath -Destination $Destination -Force
}

function Expand-SevenZip {
  param(
    [string]$ArchivePath,
    [string]$Destination
  )

  if (Test-Path -LiteralPath $Destination) {
    Remove-Item -LiteralPath $Destination -Recurse -Force
  }
  New-Item -ItemType Directory -Force -Path $Destination | Out-Null

  $tarCommand = Get-Command "tar.exe" -ErrorAction SilentlyContinue
  if ($tarCommand) {
    $tarArguments = @("-xf", ('"' + $ArchivePath + '"'), "-C", ('"' + $Destination + '"'))
    $tarProcess = Start-Process -FilePath $tarCommand.Source -ArgumentList $tarArguments -Wait -PassThru -NoNewWindow
    if ($tarProcess.ExitCode -eq 0) {
      return
    }
  }

  $sevenZipPath = $null
  $sevenZipCommand = Get-Command "7z.exe" -ErrorAction SilentlyContinue
  if ($sevenZipCommand) {
    $sevenZipPath = $sevenZipCommand.Source
  }
  foreach ($candidate in @("C:\Program Files\7-Zip\7z.exe", "C:\Program Files (x86)\7-Zip\7z.exe")) {
    if (-not $sevenZipPath -and (Test-Path -LiteralPath $candidate)) {
      $sevenZipPath = $candidate
    }
  }
  if (-not $sevenZipPath) {
    Stop-WithError "Could not extract $ArchivePath. Install 7-Zip and run again."
  }

  & $sevenZipPath x -y ("-o" + $Destination) $ArchivePath | Out-Null
  if ($LASTEXITCODE -ne 0) {
    Stop-WithError "Could not extract $ArchivePath with 7-Zip."
  }
}

function Get-GameDirectory {
  param([string]$GameDirectory)

  if ($GameDirectory -and (Test-Path -LiteralPath (Join-Path $GameDirectory "MonsterHunterWilds.exe"))) {
    return $GameDirectory
  }

  $steamPath = $null
  try {
    $steamPath = (Get-ItemProperty -Path "HKCU:\Software\Valve\Steam" -Name "SteamPath" -ErrorAction Stop).SteamPath
  } catch {
    $steamPath = $null
  }
  if (-not $steamPath) {
    $steamPath = "C:\Program Files (x86)\Steam"
  }

  $libraries = New-Object System.Collections.Generic.List[string]
  if (Test-Path -LiteralPath $steamPath) {
    $libraries.Add($steamPath)
  }

  foreach ($vdfRelativePath in @("steamapps\libraryfolders.vdf", "config\libraryfolders.vdf")) {
    $vdfPath = Join-Path $steamPath $vdfRelativePath
    if (-not (Test-Path -LiteralPath $vdfPath)) {
      continue
    }

    $vdfText = [System.IO.File]::ReadAllText($vdfPath)
    foreach ($match in [regex]::Matches($vdfText, '"path"\s+"([^"]+)"')) {
      $libraryPath = $match.Groups[1].Value -replace '\\\\', '\'
      if (-not $libraries.Contains($libraryPath)) {
        $libraries.Add($libraryPath)
      }
    }
  }

  foreach ($library in $libraries) {
    $folderName = "MonsterHunterWilds"
    $manifestPath = Join-Path $library "steamapps\appmanifest_2246340.acf"
    if (Test-Path -LiteralPath $manifestPath) {
      $manifestText = [System.IO.File]::ReadAllText($manifestPath)
      $folderMatch = [regex]::Match($manifestText, '"installdir"\s+"([^"]+)"')
      if ($folderMatch.Success) {
        $folderName = $folderMatch.Groups[1].Value
      }
    }

    $candidate = Join-Path $library ("steamapps\common\" + $folderName)
    if (Test-Path -LiteralPath (Join-Path $candidate "MonsterHunterWilds.exe")) {
      return $candidate
    }
  }

  return $null
}

function Get-GpuSelection {
  param([string]$GpuOverride = "auto")

  $adapters = @()
  try {
    $adapters = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
  } catch {
    try {
      $adapters = @(Get-WmiObject -Class Win32_VideoController -ErrorAction Stop)
    } catch {
      $adapters = @()
    }
  }

  $candidates = @()
  foreach ($adapter in $adapters) {
    $name = [string]$adapter.Name
    if ($name -match "Microsoft Basic Display|Microsoft Remote Display|Virtual Display|Parsec") {
      continue
    }

    $vendor = "unknown"
    if ($name -match "NVIDIA|GeForce|RTX|GTX|Quadro") {
      $vendor = "nvidia"
    } elseif ($name -match "AMD|Radeon|ATI") {
      $vendor = "amd"
    } elseif ($name -match "Intel") {
      $vendor = "intel"
    }

    $score = 1
    if ($name -match "RTX|GTX|GeForce|RX\s*\d{3,4}|Arc") {
      $score = 2
    }
    $candidates += [pscustomobject]@{ Vendor = $vendor; Name = $name; Score = $score }
  }

  $selected = $null
  if ($GpuOverride -ne "auto") {
    $matchingAdapters = @($candidates | Where-Object { $_.Vendor -eq $GpuOverride } | Sort-Object Score -Descending)
    if ($matchingAdapters.Count -gt 0) {
      $selected = $matchingAdapters[0]
    } else {
      $selected = [pscustomobject]@{ Vendor = $GpuOverride; Name = ""; Score = 0 }
    }
  } else {
    $sortedCandidates = @($candidates | Sort-Object Score -Descending)
    if ($sortedCandidates.Count -gt 0) {
      $selected = $sortedCandidates[0]
    } else {
      $selected = [pscustomobject]@{ Vendor = "unknown"; Name = ""; Score = 0 }
    }
  }

  $vendor = $selected.Vendor
  $name = $selected.Name
  $upscaler = "auto"
  $fsrFamily = $null

  if ($vendor -eq "amd") {
    $upscaler = "fsr31"
    if ($name -match "RX\s*9\d{3}") {
      $fsrFamily = $null
    } elseif ($name -match "RX\s*7\d{3}") {
      $fsrFamily = "rx7000"
    } elseif ($name -match "RX\s*6\d{3}") {
      $fsrFamily = "rx6000"
    } elseif ($name -match "RX\s*5\d{3}|Vega|Radeon\s+VII") {
      $fsrFamily = $null
    } elseif ($name -match "680M|660M|610M|Vangogh|Steam Deck") {
      $fsrFamily = "rdna2"
    } else {
      $fsrFamily = "rdna3"
    }
  } elseif ($vendor -eq "nvidia") {
    $upscaler = "dlss"
  } elseif ($vendor -eq "intel") {
    $upscaler = "xess"
  }

  $fsrArchiveName = $null
  if ($fsrFamily) {
    $fsrArchiveName = $script:FsrArchiveByFamily[$fsrFamily]
  }

  return [pscustomobject]@{
    Vendor = $vendor
    Name = $name
    Upscaler = $upscaler
    FsrFamily = $fsrFamily
    FsrArchiveName = $fsrArchiveName
  }
}
