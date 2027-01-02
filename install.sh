#!/usr/bin/env bash
# Turnkey installer for Monster Hunter Wilds on SteamOS/Steam Deck.
set -euo pipefail

SCRIPT_SOURCE="${BASH_SOURCE[0]:-$0}"
PROJECT_ROOT="$(cd -- "$(dirname -- "$SCRIPT_SOURCE")" && pwd -P)"
STATE_DIRECTORY="${HOME}/.local/share/mhwilds-enhancement"
GAME_DIRECTORY="${MHWILDS_DIR:-${HOME}/.steam/steam/steamapps/common/MonsterHunterWilds}"
FSR_DIRECTORY="${HOME}/.local/share/fsr-switch/cyboman"
WINEDLL_OVERRIDES='WINEDLLOVERRIDES="amdxc64=n,b;dinput8=n,b;dxgi=n,b"'
LAUNCH_OPTIONS=""

IS_DOWNLOAD_ENABLED=1
FRAME_GENERATION_MODE="auto"

print_usage() {
  cat <<'EOF'
Usage: install.sh [options]

  --game-dir DIR       MonsterHunterWilds directory
  --framegen MODE      mako, lsfg, or none (default: auto)
  --offline            Skip GitHub downloads; use cached files in ~/.local/share/mhwilds-enhancement/cache
  --help               Show this help

LSFG requires Decky LSFG-VK and Lossless Scaling already installed.
MAKO is installed automatically when selected.
EOF
}

log() { printf '[mhwilds-enhancement] %s\n' "$*"; }
die() { printf '[mhwilds-enhancement] ERROR: %s\n' "$*" >&2; exit 1; }

parse_arguments() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --game-dir)
        GAME_DIRECTORY="$2"
        shift 2
        ;;
      --framegen)
        FRAME_GENERATION_MODE="$2"
        shift 2
        ;;
      --offline)
        IS_DOWNLOAD_ENABLED=0
        shift
        ;;
      --help)
        print_usage
        exit 0
        ;;
      *)
        die "Unknown option: $1"
        ;;
    esac
  done
}

find_game_directory() {
  if [ -n "${MHWILDS_DIR:-}" ] || [ -f "$GAME_DIRECTORY/MonsterHunterWilds.exe" ]; then

    return
  fi

  local candidate
  candidate="$(python3 "$PROJECT_ROOT/find-game-dir.py" "$HOME")"
  if [ -n "$candidate" ]; then
    GAME_DIRECTORY="$candidate"

    return
  fi

  for candidate in /run/media/*/steamapps/common/MonsterHunterWilds \
                   /run/media/*/*/steamapps/common/MonsterHunterWilds \
                   /run/media/*/*/*/steamapps/common/MonsterHunterWilds; do
    if [ -f "$candidate/MonsterHunterWilds.exe" ]; then
      GAME_DIRECTORY="$candidate"

      return
    fi
  done
}

# A piped curl install has no local checkout. Fetch the packaged files once.
fetch_packaged_files() {
  if [ -f "$PROJECT_ROOT/autorun/SteamDeckEnhancement.lua" ] && [ -f "$PROJECT_ROOT/config/config.ini" ]; then

    return
  fi

  mkdir -p "$STATE_DIRECTORY/repo"
  curl -fsSL -o "$STATE_DIRECTORY/repo/main.tar.gz" \
    https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/archive/refs/heads/main.tar.gz
  tar -xzf "$STATE_DIRECTORY/repo/main.tar.gz" -C "$STATE_DIRECTORY/repo"
  PROJECT_ROOT="$STATE_DIRECTORY/repo/mhwilds-steamdeck-enhancement-main"
}

check_requirements() {
  for tool in curl tar unzip 7z python3; do
    command -v "$tool" >/dev/null 2>&1 || die "Missing required tool: $tool"
  done

  [ -d "$GAME_DIRECTORY" ] || die "Game directory not found: $GAME_DIRECTORY. Use --game-dir PATH."
  [ -f "$GAME_DIRECTORY/MonsterHunterWilds.exe" ] || die "Not a Monster Hunter Wilds directory: $GAME_DIRECTORY. Use --game-dir PATH."

  if ps -eo comm 2>/dev/null | grep -qi '^MonsterHunter'; then
    die "Close Monster Hunter Wilds before installing"
  fi
}

setup_directories() {
  AUTORUN_DIRECTORY="$GAME_DIRECTORY/reframework/autorun"
  DATA_DIRECTORY="$GAME_DIRECTORY/reframework/data"
  PLUGINS_DIRECTORY="$GAME_DIRECTORY/reframework/plugins"
  CACHE_DIRECTORY="$STATE_DIRECTORY/cache"
  BACKUP_DIRECTORY="$STATE_DIRECTORY/backups/$(date +%Y%m%d-%H%M%S)"

  mkdir -p "$AUTORUN_DIRECTORY" "$DATA_DIRECTORY" "$PLUGINS_DIRECTORY" "$CACHE_DIRECTORY" "$BACKUP_DIRECTORY"
  log "Game: $GAME_DIRECTORY"
  log "Backup: $BACKUP_DIRECTORY"
}

find_release_asset_url() {
  local repository="$1"
  local asset_name="$2"
  local release_tag="$3"
  local release_json download_url

  if [ "$release_tag" = latest ]; then
    release_json="$(curl -fsSL "https://api.github.com/repos/${repository}/releases/latest")"
  else
    release_json="$(curl -fsSL "https://api.github.com/repos/${repository}/releases/tags/${release_tag}")"
  fi

  download_url="$(printf '%s' "$release_json" | python3 "$PROJECT_ROOT/release-asset-url.py" "$asset_name")"
  [ -n "$download_url" ] || die "Could not find release asset $asset_name in $repository"

  printf '%s' "$download_url"
}

download_file() {
  local download_url="$1"
  local file_name="$2"

  if [ -s "$CACHE_DIRECTORY/$file_name" ]; then
    log "Cached: $file_name"

    return
  fi

  log "Downloading $file_name"
  curl -fL --retry 3 -o "$CACHE_DIRECTORY/$file_name.part" "$download_url"
  mv "$CACHE_DIRECTORY/$file_name.part" "$CACHE_DIRECTORY/$file_name"
}

backup_if_present() {
  local file_path="$1"

  if [ -e "$file_path" ]; then
    cp -a "$file_path" "$BACKUP_DIRECTORY/$(basename "$file_path")"
  fi
}

download_assets() {
  if [ "$IS_DOWNLOAD_ENABLED" -ne 1 ]; then

    return
  fi

  local reframework_url optiscaler_url cyboman_url d2d_url
  reframework_url="$(find_release_asset_url praydog/REFramework-nightly REFramework.zip latest)"
  optiscaler_url="$(find_release_asset_url optiscaler/OptiScaler Optiscaler_0.9.5-final.20261116.7z v0.9.5)"
  cyboman_url="$(find_release_asset_url zgauthier2000/fsr4-shader-performance-overrides fsr4.1.2-igpu-cyboman-rdna2-2026-11-22.7z dll-2026-11-22)"
  d2d_url="$(find_release_asset_url cursey/reframework-d2d REFramework-D2D.zip latest)"

  download_file "$reframework_url" REFramework.zip
  download_file "$d2d_url" REFramework-D2D.zip
  if [ "$FRAME_GENERATION_MODE" = mako ]; then
    download_file "https://github.com/eugeniosegala/MAKO/releases/download/render-v5.5.0/MAKO-Renderer-v5.5.0-linux.tar.xz" MAKO-Renderer-v5.5.0-linux.tar.xz
  fi
  download_file "$optiscaler_url" OptiScaler.7z
  download_file "$cyboman_url" CybomanFSR.7z
}

remove_nexus_culler() {
  rm -f "$PLUGINS_DIRECTORY/object_culling.dll" "$AUTORUN_DIRECTORY/More graphics options.lua"
  rm -f "$DATA_DIRECTORY/detail_config.json" "$DATA_DIRECTORY/culling_plugin_config.txt"
}

install_reframework() {
  log "Installing REFramework"
  unzip -p "$CACHE_DIRECTORY/REFramework.zip" dinput8.dll > "$GAME_DIRECTORY/dinput8.dll.tmp"
  mv "$GAME_DIRECTORY/dinput8.dll.tmp" "$GAME_DIRECTORY/dinput8.dll"
}

# The render-resolution overlay uses REFramework's Direct2D drawing, which is a separate plugin.
install_reframework_d2d() {
  log "Installing REFramework D2D"
  unzip -o -q "$CACHE_DIRECTORY/REFramework-D2D.zip" -d "$GAME_DIRECTORY"
  [ -f "$PLUGINS_DIRECTORY/reframework-d2d.dll" ] || die "reframework-d2d.dll missing from downloaded archive"
}

install_optiscaler() {
  if ! command -v 7z >/dev/null 2>&1; then
    log "7z not found; keeping existing OptiScaler files. Install 7z to update them."

    return
  fi

  log "Installing OptiScaler as upscaler only"
  rm -rf "$STATE_DIRECTORY/optiscaler"
  mkdir -p "$STATE_DIRECTORY/optiscaler"
  7z x -y -o"$STATE_DIRECTORY/optiscaler" "$CACHE_DIRECTORY/OptiScaler.7z" >/dev/null

  local optiscaler_dll optiscaler_root
  optiscaler_dll="$(find "$STATE_DIRECTORY/optiscaler" -name OptiScaler.dll -print -quit)"
  optiscaler_root="$(dirname "$optiscaler_dll")"

  [ -n "$optiscaler_dll" ] || die "OptiScaler.dll missing from downloaded archive"

  cp -f "$optiscaler_root/OptiScaler.dll" "$GAME_DIRECTORY/dxgi.dll"
  for dll_name in amd_fidelityfx_dx12.dll amd_fidelityfx_upscaler_dx12.dll amd_fidelityfx_framegeneration_dx12.dll amd_fidelityfx_vk.dll libxess.dll libxess_dx11.dll nvngx.dll nvapi64.dll d3dcompiler_47.dll; do
    if [ -f "$optiscaler_root/$dll_name" ]; then
      cp -f "$optiscaler_root/$dll_name" "$GAME_DIRECTORY/$dll_name"
    fi
  done
}

install_cyboman_fsr() {
  log "Installing cyboman FSR 4.1.2 Lite Lossy upscaler"
  rm -rf "$STATE_DIRECTORY/cyboman"
  mkdir -p "$STATE_DIRECTORY/cyboman" "$FSR_DIRECTORY"
  7z x -y -o"$STATE_DIRECTORY/cyboman" "$CACHE_DIRECTORY/CybomanFSR.7z" >/dev/null

  local lossy_dll="$STATE_DIRECTORY/cyboman/4.1.2l-lossy/amd_fidelityfx_upscaler_dx12.dll"

  [ -f "$lossy_dll" ] || die "4.1.2l-lossy upscaler DLL missing from cyboman archive"

  backup_if_present "$FSR_DIRECTORY/amd_fidelityfx_upscaler_dx12.dll"
  cp -f "$lossy_dll" "$FSR_DIRECTORY/amd_fidelityfx_upscaler_dx12.dll"
  for dll_name in amd_fidelityfx_dx12.dll amd_fidelityfx_framegeneration_dx12.dll; do
    if [ ! -e "$FSR_DIRECTORY/$dll_name" ] && [ -f "$GAME_DIRECTORY/$dll_name" ]; then
      cp -f "$GAME_DIRECTORY/$dll_name" "$FSR_DIRECTORY/$dll_name"
    fi
  done
}

install_mako() {
  log "Installing MAKO Renderer 5.5.0"
  rm -rf "$STATE_DIRECTORY/mako"
  mkdir -p "$STATE_DIRECTORY/mako"
  tar -xJf "$CACHE_DIRECTORY/MAKO-Renderer-v5.5.0-linux.tar.xz" -C "$STATE_DIRECTORY/mako"
  MAKO_INSTALLER_ASSUME_YES=1 MAKO_INSTALLER_NO_LAUNCH=1 "$STATE_DIRECTORY/mako/Install MAKO Renderer"
}

write_mako_config() {
  mkdir -p "$HOME/.config/mako-render"
  cat > "$HOME/.config/mako-render/conf.toml" <<'EOF'
version = 2

[global]
allow_fp16 = true

[[profile]]
name = "Monster Hunter Wilds"
active_in = ["MonsterHunterWilds.exe"]
frame_generation_provisioned = true
frame_generation_enabled = true
frame_generation_model = "mako-fg"
mako_fg_mode = "performance"
multiplier = 2
flow_scale = 0.5
scaling_enabled = false
adaptive = false
base_fps_cap = 0
EOF
  ln -sfn "$HOME/.config/mako-render/conf.toml" "$DATA_DIRECTORY/mako-render-conf.toml"
}

install_consolidated_mod() {
  log "Installing consolidated REFramework mod"
  for retired_script in TurnTrim.lua GrassTrim.lua FarThrottle.lua LightTrim.lua ReduceZako.lua OilwellBasinLite.lua; do
    if [ -e "$AUTORUN_DIRECTORY/$retired_script" ]; then
      mv -f "$AUTORUN_DIRECTORY/$retired_script" "$BACKUP_DIRECTORY/$retired_script"
      log "Retired merged script: $retired_script"
    fi
  done

  cp -f "$PROJECT_ROOT/autorun/SteamDeckEnhancement.lua" "$AUTORUN_DIRECTORY/SteamDeckEnhancement.lua"
  cp -f "$PROJECT_ROOT/autorun/MakoFrameGeneration.lua" "$AUTORUN_DIRECTORY/MakoFrameGeneration.lua"
  cp -f "$PROJECT_ROOT/autorun/DensityCulling.lua" "$AUTORUN_DIRECTORY/DensityCulling.lua"
  cp -f "$PROJECT_ROOT/autorun/OverlayLayout.lua" "$AUTORUN_DIRECTORY/OverlayLayout.lua"
  cp -f "$PROJECT_ROOT/autorun/DeckResolution.lua" "$AUTORUN_DIRECTORY/DeckResolution.lua"
  cp -f "$PROJECT_ROOT/autorun/DeckRender.lua" "$AUTORUN_DIRECTORY/DeckRender.lua"
  cp -f "$PROJECT_ROOT/autorun/DeckCulling.lua" "$AUTORUN_DIRECTORY/DeckCulling.lua"
  cp -f "$PROJECT_ROOT/autorun/DeckLights.lua" "$AUTORUN_DIRECTORY/DeckLights.lua"
  cp -f "$PROJECT_ROOT/autorun/DeckEnemies.lua" "$AUTORUN_DIRECTORY/DeckEnemies.lua"
  cp -f "$PROJECT_ROOT/autorun/DeckDither.lua" "$AUTORUN_DIRECTORY/DeckDither.lua"
  cp -f "$PROJECT_ROOT/autorun/DeckOverlay.lua" "$AUTORUN_DIRECTORY/DeckOverlay.lua"
  cp -f "$PROJECT_ROOT/autorun/DeckDecals.lua" "$AUTORUN_DIRECTORY/DeckDecals.lua"
  cp -f "$PROJECT_ROOT/autorun/Switch2Cuts.lua" "$AUTORUN_DIRECTORY/Switch2Cuts.lua"
}

install_native_overrides() {
  log "Installing Switch 2 CPU preset overrides"
  local relative_path destination
  for relative_path in \
    "GameDesign/Common/Option/OptionCPUPresetData.user.3" \
    "System/SystemSetting/ThermalConductorManagerSetting.user.3"; do
    destination="$GAME_DIRECTORY/natives/STM/$relative_path"
    mkdir -p "$(dirname "$destination")"
    backup_if_present "$destination"
    cp -f "$PROJECT_ROOT/natives/STM/$relative_path" "$destination"
  done
}

install_fur_textures() {
  log "Installing thickened fur and hair textures"
  mkdir -p "$GAME_DIRECTORY/pak_mods"
  cp -f "$PROJECT_ROOT/config/FurAlpha.pak" "$GAME_DIRECTORY/pak_mods/zz-fur-alpha.pak"
}

install_measured_config() {
  log "Installing measured configuration"
  backup_if_present "$GAME_DIRECTORY/config.ini"
  backup_if_present "$GAME_DIRECTORY/OptiScaler.ini"
  [ -e "$GAME_DIRECTORY/config.ini" ] && chmod u+w "$GAME_DIRECTORY/config.ini"
  if is_lcd_deck; then
    local config_temp="$GAME_DIRECTORY/config.ini.lcd.tmp"
    local optiscaler_temp="$GAME_DIRECTORY/OptiScaler.ini.lcd.tmp"
    log "Steam Deck LCD detected: removing OLED hardware values from config"
    cp -f "$PROJECT_ROOT/config/config.ini" "$config_temp"
    cp -f "$PROJECT_ROOT/config/OptiScaler.ini" "$optiscaler_temp"
    if ! python3 "$PROJECT_ROOT/strip-lcd-config.py" "$config_temp" "$optiscaler_temp"; then
      rm -f "$config_temp" "$optiscaler_temp"
      die "Could not prepare Steam Deck LCD configuration"
    fi
    mv -f "$config_temp" "$GAME_DIRECTORY/config.ini"
    mv -f "$optiscaler_temp" "$GAME_DIRECTORY/OptiScaler.ini"
    chmod u+w "$GAME_DIRECTORY/config.ini"
  else
    cp -f "$PROJECT_ROOT/config/config.ini" "$GAME_DIRECTORY/config.ini"
    cp -f "$PROJECT_ROOT/config/OptiScaler.ini" "$GAME_DIRECTORY/OptiScaler.ini"
    # The game rewrites config.ini on exit from the settings in the synced profile save.
    chmod a-w "$GAME_DIRECTORY/config.ini"
  fi

  backup_if_present "$DATA_DIRECTORY/SteamDeckEnhancement.json"
  cp -f "$PROJECT_ROOT/config/SteamDeckEnhancement.json" "$DATA_DIRECTORY/SteamDeckEnhancement.json"
}

link_cyboman_paths() {
  if [ ! -f "$FSR_DIRECTORY/amd_fidelityfx_upscaler_dx12.dll" ]; then
    log "cyboman FSR files not found; OptiScaler will use its bundled FFX files"

    return
  fi

  python3 "$PROJECT_ROOT/link-cyboman-paths.py" "$FSR_DIRECTORY" "$GAME_DIRECTORY/OptiScaler.ini"
  log "Linked cyboman FSR 4.1.2 Lite Lossy files"
}

configure_frame_generation() {
  case "$FRAME_GENERATION_MODE" in
    auto)
      if [ -x "$HOME/lsfg" ] && [ -f "$HOME/.local/lib/liblsfg-vk.so" ]; then
        FRAME_GENERATION_MODE=lsfg
      else
        FRAME_GENERATION_MODE=mako
      fi
      ;;
    mako|lsfg|none) ;;
    *) die "Unknown frame generator: $FRAME_GENERATION_MODE" ;;
  esac

  if [ "$FRAME_GENERATION_MODE" = lsfg ] && { [ ! -x "$HOME/lsfg" ] || [ ! -f "$HOME/.local/lib/liblsfg-vk.so" ]; }; then
    die "LSFG not found. Install Decky LSFG-VK and Lossless Scaling first."
  fi

  case "$FRAME_GENERATION_MODE" in
    mako) LAUNCH_OPTIONS="$WINEDLL_OVERRIDES ~/.local/bin/mako-launch %command%" ;;
    lsfg) LAUNCH_OPTIONS="$WINEDLL_OVERRIDES ~/lsfg %command%" ;;
    none) LAUNCH_OPTIONS="$WINEDLL_OVERRIDES %command%" ;;
  esac
}

set_frame_generation_provider() {
  python3 - "$DATA_DIRECTORY/SteamDeckEnhancement.json" "$FRAME_GENERATION_MODE" <<'PY'
import json
import sys
path, provider = sys.argv[1], sys.argv[2]
with open(path) as stream:
    config = json.load(stream)
config["FrameGenerationProvider"] = provider
with open(path, "w") as stream:
    json.dump(config, stream, indent=2)
    stream.write("\n")
PY
}

report_frame_generation() {
  case "$FRAME_GENERATION_MODE" in
    mako) log "Frame generation: MAKO" ;;
    lsfg) log "Frame generation: existing Decky LSFG-VK" ;;
    none) log "Frame generation: disabled" ;;
  esac
}

is_lcd_deck() {
  local product_name="" product_name_file
  for product_name_file in /sys/class/dmi/id/product_name /sys/devices/virtual/dmi/id/product_name; do
    if [ -r "$product_name_file" ]; then
      product_name="$(tr -d '\n\r' < "$product_name_file")"
      [ -n "$product_name" ] && break
    fi
  done
  [ "$product_name" = "Jupiter" ]
}

is_steam_running() {
  pgrep -x steam >/dev/null 2>&1
}

# Steam writes localconfig.vdf from memory when it exits, so an edit made while it runs is lost.
stop_steam() {
  if ! is_steam_running; then

    return
  fi

  log "Closing Steam so the launch option sticks"
  steam -shutdown >/dev/null 2>&1 || true

  local attempt
  for attempt in $(seq 1 30); do
    is_steam_running || return 0
    sleep 1
  done

  die "Steam did not close. Exit Steam and run the installer again."
}

patch_launch_options() {
  printf '%s\n' "$LAUNCH_OPTIONS" > "$STATE_DIRECTORY/launch-options.txt"
  stop_steam

  local is_launch_option_patched=0 vdf_file

  for vdf_file in "$HOME"/.local/share/Steam/userdata/*/config/localconfig.vdf; do
    [ -f "$vdf_file" ] || continue
    backup_if_present "$vdf_file"
    if python3 "$PROJECT_ROOT/steam-launch-options.py" "$vdf_file" "$LAUNCH_OPTIONS"; then
      is_launch_option_patched=1
    fi
  done

  if [ "$is_launch_option_patched" -eq 0 ]; then
    log "Could not edit Steam launch options automatically. Set them manually to: $LAUNCH_OPTIONS"
  fi
}

main() {
  parse_arguments "$@"
  configure_frame_generation
  fetch_packaged_files
  find_game_directory
  check_requirements
  setup_directories

  remove_nexus_culler
  download_assets

  install_reframework
  install_reframework_d2d
  install_optiscaler
  install_cyboman_fsr
  if [ "$FRAME_GENERATION_MODE" = mako ]; then
    install_mako
    write_mako_config
  fi

  install_consolidated_mod
  install_fur_textures
  install_native_overrides
  install_measured_config
  set_frame_generation_provider
  link_cyboman_paths
  report_frame_generation
  patch_launch_options

  log "Done. Return to Game Mode and launch the game."
}

main "$@"
