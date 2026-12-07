#!/usr/bin/env bash
# Turnkey installer for Monster Hunter Wilds on SteamOS/Steam Deck.
set -euo pipefail

SOURCE="${BASH_SOURCE[0]:-$0}"
ROOT="$(cd -- "$(dirname -- "$SOURCE")" && pwd -P)"
STATE="${HOME}/.local/share/mhwilds-enhancement"
GAME_DIR="${MHWILDS_DIR:-${HOME}/.steam/steam/steamapps/common/MonsterHunterWilds}"
FSR_DIR="${HOME}/.local/share/fsr-switch/cyboman"
WINEDLL_OVERRIDES='WINEDLLOVERRIDES="amdxc64=n,b;dinput8=n,b;dxgi=n,b"'
LAUNCH=""

IS_DOWNLOAD_ENABLED=1
MORE_GRAPHICS_ZIP=""
FRAMEGEN="auto"

print_usage() {
  cat <<'EOF'
Usage: install.sh [options]

  --game-dir DIR       MonsterHunterWilds directory
  --more-graphics ZIP  Strongly recommended More graphics options Nexus ZIP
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
        GAME_DIR="$2"
        shift 2
        ;;
      --more-graphics)
        MORE_GRAPHICS_ZIP="$2"
        shift 2
        ;;
      --framegen)
        FRAMEGEN="$2"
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
  if [ -n "${MHWILDS_DIR:-}" ] || [ -f "$GAME_DIR/MonsterHunterWilds.exe" ]; then

    return
  fi

  local candidate
  candidate="$(python3 "$ROOT/find-game-dir.py" "$HOME")"
  if [ -n "$candidate" ]; then
    GAME_DIR="$candidate"

    return
  fi

  for candidate in /run/media/*/steamapps/common/MonsterHunterWilds \
                   /run/media/*/*/steamapps/common/MonsterHunterWilds \
                   /run/media/*/*/*/steamapps/common/MonsterHunterWilds; do
    if [ -f "$candidate/MonsterHunterWilds.exe" ]; then
      GAME_DIR="$candidate"

      return
    fi
  done
}

# A piped curl install has no local checkout. Fetch the packaged files once.
fetch_packaged_files() {
  if [ -f "$ROOT/autorun/SteamDeckEnhancement.lua" ] && [ -f "$ROOT/config/config.ini" ]; then

    return
  fi

  mkdir -p "$STATE/repo"
  curl -fsSL -o "$STATE/repo/main.tar.gz" \
    https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/archive/refs/heads/main.tar.gz
  tar -xzf "$STATE/repo/main.tar.gz" -C "$STATE/repo"
  ROOT="$STATE/repo/mhwilds-steamdeck-enhancement-main"
}

check_requirements() {
  for tool in curl tar unzip 7z python3; do
    command -v "$tool" >/dev/null 2>&1 || die "Missing required tool: $tool"
  done

  [ -d "$GAME_DIR" ] || die "Game directory not found: $GAME_DIR. Use --game-dir PATH."
  [ -f "$GAME_DIR/MonsterHunterWilds.exe" ] || die "Not a Monster Hunter Wilds directory: $GAME_DIR. Use --game-dir PATH."

  if ps -eo comm 2>/dev/null | grep -qi '^MonsterHunter'; then
    die "Close Monster Hunter Wilds before installing"
  fi
}

setup_directories() {
  AUTORUN="$GAME_DIR/reframework/autorun"
  DATA="$GAME_DIR/reframework/data"
  PLUGINS="$GAME_DIR/reframework/plugins"
  CACHE="$STATE/cache"
  BACKUP="$STATE/backups/$(date +%Y%m%d-%H%M%S)"

  mkdir -p "$AUTORUN" "$DATA" "$PLUGINS" "$CACHE" "$BACKUP"
  log "Game: $GAME_DIR"
  log "Backup: $BACKUP"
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

  download_url="$(printf '%s' "$release_json" | python3 "$ROOT/release-asset-url.py" "$asset_name")"
  [ -n "$download_url" ] || die "Could not find release asset $asset_name in $repository"

  printf '%s' "$download_url"
}

download_file() {
  local download_url="$1"
  local file_name="$2"

  if [ -s "$CACHE/$file_name" ]; then
    log "Cached: $file_name"

    return
  fi

  log "Downloading $file_name"
  curl -fL --retry 3 -o "$CACHE/$file_name.part" "$download_url"
  mv "$CACHE/$file_name.part" "$CACHE/$file_name"
}

backup_if_present() {
  local file_path="$1"

  if [ -e "$file_path" ]; then
    cp -a "$file_path" "$BACKUP/$(basename "$file_path")"
  fi
}

download_assets() {
  if [ "$IS_DOWNLOAD_ENABLED" -ne 1 ]; then

    return
  fi

  local reframework_url optiscaler_url cyboman_url
  reframework_url="$(find_release_asset_url praydog/REFramework-nightly REFramework.zip latest)"
  optiscaler_url="$(find_release_asset_url optiscaler/OptiScaler Optiscaler_0.9.5-final.20261116.7z v0.9.5)"
  cyboman_url="$(find_release_asset_url zgauthier2000/fsr4-shader-performance-overrides fsr4.1.2-igpu-cyboman-rdna2-2026-11-22.7z dll-2026-11-22)"

  download_file "$reframework_url" REFramework.zip
  if [ "$FRAMEGEN" = mako ]; then
    download_file "https://github.com/eugeniosegala/MAKO/releases/download/render-v5.0.0/MAKO-Renderer-v5.0.0-linux.tar.xz" MAKO-Renderer-v5.0.0-linux.tar.xz
  fi
  download_file "$optiscaler_url" OptiScaler.7z
  download_file "$cyboman_url" CybomanFSR.7z
}

install_nexus_culler() {
  if [ -z "$MORE_GRAPHICS_ZIP" ] && [ -t 1 ]; then
    printf 'Strongly recommended More graphics options Nexus ZIP (blank to use built-in fallback): ' > /dev/tty
    read -r MORE_GRAPHICS_ZIP < /dev/tty || true
  fi

  MORE_GRAPHICS_ZIP="$(python3 "$ROOT/clean-dropped-path.py" "$MORE_GRAPHICS_ZIP")"

  if [ -z "$MORE_GRAPHICS_ZIP" ]; then

    return
  fi

  [ -f "$MORE_GRAPHICS_ZIP" ] || die "ZIP not found: $MORE_GRAPHICS_ZIP"
  log "Installing strongly recommended More graphics options culler"
  rm -rf "$STATE/more-graphics"
  mkdir -p "$STATE/more-graphics"
  unzip -q -o "$MORE_GRAPHICS_ZIP" -d "$STATE/more-graphics"

  local culling_dll graphics_lua
  culling_dll="$(find "$STATE/more-graphics" -path '*/reframework/plugins/object_culling.dll' -print -quit)"
  graphics_lua="$(find "$STATE/more-graphics" -path '*/reframework/autorun/More graphics options.lua' -print -quit)"

  if [ -z "$culling_dll" ] || [ -z "$graphics_lua" ]; then
    die "ZIP must contain reframework/plugins/object_culling.dll and reframework/autorun/More graphics options.lua"
  fi

  cp -f "$culling_dll" "$PLUGINS/object_culling.dll"
  cp -f "$graphics_lua" "$AUTORUN/More graphics options.lua"
  python3 "$ROOT/more-graphics-config.py" "$DATA/detail_config.json" "$DATA/culling_plugin_config.txt"
}

install_reframework() {
  log "Installing REFramework"
  unzip -p "$CACHE/REFramework.zip" dinput8.dll > "$GAME_DIR/dinput8.dll.tmp"
  mv "$GAME_DIR/dinput8.dll.tmp" "$GAME_DIR/dinput8.dll"
}

install_optiscaler() {
  if ! command -v 7z >/dev/null 2>&1; then
    log "7z not found; keeping existing OptiScaler files. Install 7z to update them."

    return
  fi

  log "Installing OptiScaler as upscaler only"
  rm -rf "$STATE/optiscaler"
  mkdir -p "$STATE/optiscaler"
  7z x -y -o"$STATE/optiscaler" "$CACHE/OptiScaler.7z" >/dev/null

  local optiscaler_dll optiscaler_root
  optiscaler_dll="$(find "$STATE/optiscaler" -name OptiScaler.dll -print -quit)"
  optiscaler_root="$(dirname "$optiscaler_dll")"

  [ -n "$optiscaler_dll" ] || die "OptiScaler.dll missing from downloaded archive"

  cp -f "$optiscaler_root/OptiScaler.dll" "$GAME_DIR/dxgi.dll"
  for dll in amd_fidelityfx_dx12.dll amd_fidelityfx_upscaler_dx12.dll amd_fidelityfx_framegeneration_dx12.dll amd_fidelityfx_vk.dll libxess.dll libxess_dx11.dll nvngx.dll nvapi64.dll d3dcompiler_47.dll; do
    if [ -f "$optiscaler_root/$dll" ]; then
      cp -f "$optiscaler_root/$dll" "$GAME_DIR/$dll"
    fi
  done
}

install_cyboman_fsr() {
  log "Installing cyboman FSR 4.1.2 Lite Lossy upscaler"
  rm -rf "$STATE/cyboman"
  mkdir -p "$STATE/cyboman" "$FSR_DIR"
  7z x -y -o"$STATE/cyboman" "$CACHE/CybomanFSR.7z" >/dev/null

  local lossy_dll="$STATE/cyboman/4.1.2l-lossy/amd_fidelityfx_upscaler_dx12.dll"

  [ -f "$lossy_dll" ] || die "4.1.2l-lossy upscaler DLL missing from cyboman archive"

  backup_if_present "$FSR_DIR/amd_fidelityfx_upscaler_dx12.dll"
  cp -f "$lossy_dll" "$FSR_DIR/amd_fidelityfx_upscaler_dx12.dll"
  for dll in amd_fidelityfx_dx12.dll amd_fidelityfx_framegeneration_dx12.dll; do
    if [ ! -e "$FSR_DIR/$dll" ] && [ -f "$GAME_DIR/$dll" ]; then
      cp -f "$GAME_DIR/$dll" "$FSR_DIR/$dll"
    fi
  done
}

install_mako() {
  log "Installing MAKO Renderer 5.0.0"
  rm -rf "$STATE/mako"
  mkdir -p "$STATE/mako"
  tar -xJf "$CACHE/MAKO-Renderer-v5.0.0-linux.tar.xz" -C "$STATE/mako"
  MAKO_INSTALLER_ASSUME_YES=1 MAKO_INSTALLER_NO_LAUNCH=1 "$STATE/mako/Install MAKO Renderer"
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
  ln -sfn "$HOME/.config/mako-render/conf.toml" "$DATA/mako-render-conf.toml"
}

install_consolidated_mod() {
  log "Installing consolidated REFramework mod"
  for retired_script in TurnTrim.lua GrassTrim.lua FarThrottle.lua LightTrim.lua ReduceZako.lua; do
    if [ -e "$AUTORUN/$retired_script" ]; then
      mv -f "$AUTORUN/$retired_script" "$BACKUP/$retired_script"
      log "Retired merged script: $retired_script"
    fi
  done

  cp -f "$ROOT/autorun/SteamDeckEnhancement.lua" "$AUTORUN/SteamDeckEnhancement.lua"
  cp -f "$ROOT/autorun/MakoFrameGeneration.lua" "$AUTORUN/MakoFrameGeneration.lua"
}

install_measured_config() {
  log "Installing measured configuration"
  backup_if_present "$GAME_DIR/config.ini"
  backup_if_present "$GAME_DIR/OptiScaler.ini"
  [ -e "$GAME_DIR/config.ini" ] && chmod u+w "$GAME_DIR/config.ini"
  cp -f "$ROOT/config/config.ini" "$GAME_DIR/config.ini"
  # The game rewrites config.ini on exit from the settings in the synced profile save.
  chmod a-w "$GAME_DIR/config.ini"
  cp -f "$ROOT/config/OptiScaler.ini" "$GAME_DIR/OptiScaler.ini"

  backup_if_present "$DATA/SteamDeckEnhancement.json"
  cp -f "$ROOT/config/SteamDeckEnhancement.json" "$DATA/SteamDeckEnhancement.json"
}

link_cyboman_paths() {
  if [ ! -f "$FSR_DIR/amd_fidelityfx_upscaler_dx12.dll" ]; then
    log "cyboman FSR files not found; OptiScaler will use its bundled FFX files"

    return
  fi

  python3 "$ROOT/link-cyboman-paths.py" "$FSR_DIR" "$GAME_DIR/OptiScaler.ini"
  log "Linked cyboman FSR 4.1.2 Lite Lossy files"
}

configure_frame_generation() {
  case "$FRAMEGEN" in
    auto)
      if [ -x "$HOME/lsfg" ] && [ -f "$HOME/.local/lib/liblsfg-vk.so" ]; then
        FRAMEGEN=lsfg
      else
        FRAMEGEN=mako
      fi
      ;;
    mako|lsfg|none) ;;
    *) die "Unknown frame generator: $FRAMEGEN" ;;
  esac

  if [ "$FRAMEGEN" = lsfg ] && { [ ! -x "$HOME/lsfg" ] || [ ! -f "$HOME/.local/lib/liblsfg-vk.so" ]; }; then
    die "LSFG not found. Install Decky LSFG-VK and Lossless Scaling first."
  fi

  case "$FRAMEGEN" in
    mako) LAUNCH="$WINEDLL_OVERRIDES ~/.local/bin/mako-launch %command%" ;;
    lsfg) LAUNCH="$WINEDLL_OVERRIDES ~/lsfg %command%" ;;
    none) LAUNCH="$WINEDLL_OVERRIDES %command%" ;;
  esac
}

set_frame_generation_provider() {
  python3 - "$DATA/SteamDeckEnhancement.json" "$FRAMEGEN" <<'PY'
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
  case "$FRAMEGEN" in
    mako) log "Frame generation: MAKO" ;;
    lsfg) log "Frame generation: existing Decky LSFG-VK" ;;
    none) log "Frame generation: disabled" ;;
  esac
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

  local wait_seconds
  for wait_seconds in $(seq 1 30); do
    is_steam_running || return 0
    sleep 1
  done

  die "Steam did not close. Exit Steam and run the installer again."
}

patch_launch_options() {
  printf '%s\n' "$LAUNCH" > "$STATE/launch-options.txt"
  stop_steam

  local was_launch_option_patched=0 vdf_file

  for vdf_file in "$HOME"/.local/share/Steam/userdata/*/config/localconfig.vdf; do
    [ -f "$vdf_file" ] || continue
    backup_if_present "$vdf_file"
    if python3 "$ROOT/steam-launch-options.py" "$vdf_file" "$LAUNCH"; then
      was_launch_option_patched=1
    fi
  done

  if [ "$was_launch_option_patched" -eq 0 ]; then
    log "Could not edit Steam launch options automatically. Set them manually to: $LAUNCH"
  fi
}

main() {
  parse_arguments "$@"
  configure_frame_generation
  fetch_packaged_files
  find_game_directory
  check_requirements
  setup_directories

  install_nexus_culler
  download_assets

  install_reframework
  install_optiscaler
  install_cyboman_fsr
  if [ "$FRAMEGEN" = mako ]; then
    install_mako
    write_mako_config
  fi

  install_consolidated_mod
  install_measured_config
  set_frame_generation_provider
  link_cyboman_paths
  report_frame_generation
  patch_launch_options

  log "Done. Return to Game Mode and launch the game."
}

main "$@"
