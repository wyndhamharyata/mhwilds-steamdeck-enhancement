#!/usr/bin/env bash
# Remove the Steam Deck Enhancement and its managed components.
set -euo pipefail

SOURCE="${BASH_SOURCE[0]:-$0}"
ROOT="$(cd -- "$(dirname -- "$SOURCE")" && pwd -P)"
STATE="${HOME}/.local/share/mhwilds-enhancement"
GAME_DIR="${MHWILDS_DIR:-${HOME}/.steam/steam/steamapps/common/MonsterHunterWilds}"
FSR_DIR="${HOME}/.local/share/fsr-switch/cyboman"
IS_DRY_RUN=0

print_usage() {
  cat <<'EOF'
Usage: uninstall.sh [options]

  --game-dir DIR  MonsterHunterWilds directory
  --dry-run       Print the files that would be removed
  --help          Show this help
EOF
}

log() { printf '[mhwilds-enhancement] %s\n' "$*"; }
die() { printf '[mhwilds-enhancement] ERROR: %s\n' "$*" >&2; exit 1; }

ensure_helpers() {
  if [ -f "$ROOT/find-game-dir.py" ] && [ -f "$ROOT/steam-launch-options.py" ]; then

    return
  fi

  command -v curl >/dev/null 2>&1 || die "Missing helper scripts and curl"
  HELPER_DIR="$(mktemp -d)"
  trap 'rm -rf "$HELPER_DIR"' EXIT
  curl -fsSL "https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/find-game-dir.py" \
    -o "$HELPER_DIR/find-game-dir.py"
  curl -fsSL "https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/steam-launch-options.py" \
    -o "$HELPER_DIR/steam-launch-options.py"
  ROOT="$HELPER_DIR"
}

parse_arguments() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --game-dir)
        GAME_DIR="$2"
        shift 2
        ;;
      --dry-run)
        IS_DRY_RUN=1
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

  die "Game directory not found: $GAME_DIR. Use --game-dir PATH."
}

check_game_closed() {
  if ps -eo comm 2>/dev/null | grep -qi '^MonsterHunter'; then
    die "Close Monster Hunter Wilds before uninstalling"
  fi
}

remove_path() {
  local path="$1"
  [ -e "$path" ] || [ -L "$path" ] || return 0

  if [ "$IS_DRY_RUN" -eq 1 ]; then
    log "Would remove: $path"

    return
  fi

  rm -rf -- "$path"
  log "Removed: $path"
}

is_steam_running() {
  pgrep -x steam >/dev/null 2>&1
}

stop_steam() {
  if ! is_steam_running; then

    return
  fi

  if [ "$IS_DRY_RUN" -eq 1 ]; then
    log "Would close Steam to clear the launch option"

    return
  fi

  log "Closing Steam so the launch option can be cleared"
  steam -shutdown >/dev/null 2>&1 || true

  local wait_seconds
  for wait_seconds in $(seq 1 30); do
    is_steam_running || return 0
    sleep 1
  done

  die "Steam did not close. Exit Steam and run the uninstaller again."
}

clear_launch_options() {
  stop_steam

  local vdf_file
  for vdf_file in "$HOME"/.local/share/Steam/userdata/*/config/localconfig.vdf; do
    [ -f "$vdf_file" ] || continue

    if [ "$IS_DRY_RUN" -eq 1 ]; then
      log "Would clear launch options in: $vdf_file"
      continue
    fi

    python3 "$ROOT/steam-launch-options.py" "$vdf_file" "" || true
  done
}

remove_game_files() {
  local autorun="$GAME_DIR/reframework/autorun"
  local data="$GAME_DIR/reframework/data"
  local plugins="$GAME_DIR/reframework/plugins"

  remove_path "$autorun/SteamDeckEnhancement.lua"
  remove_path "$autorun/MakoFrameGeneration.lua"
  remove_path "$autorun/More graphics options.lua"
  remove_path "$autorun/reframework-d2d.lua"
  remove_path "$plugins/object_culling.dll"
  remove_path "$plugins/reframework-d2d.dll"
  remove_path "$data/SteamDeckEnhancement.json"
  remove_path "$data/reframework-d2d.json"
  remove_path "$data/detail_config.json"
  remove_path "$data/culling_plugin_config.txt"
  remove_path "$data/mako-render-conf.toml"

  local log_file
  for log_file in "$data"/ResolutionLog-v*.csv "$data"/ResolutionLog-v*.csv.old; do
    remove_path "$log_file"
  done

  local dll
  for dll in dinput8.dll dxgi.dll OptiScaler.ini amd_fidelityfx_dx12.dll \
    amd_fidelityfx_upscaler_dx12.dll amd_fidelityfx_framegeneration_dx12.dll \
    amd_fidelityfx_vk.dll libxess.dll libxess_dx11.dll nvngx.dll nvapi64.dll \
    d3dcompiler_47.dll; do
    remove_path "$GAME_DIR/$dll"
  done

  if [ -f "$GAME_DIR/config.ini" ]; then
    if [ "$IS_DRY_RUN" -eq 1 ]; then
      log "Would unlock: $GAME_DIR/config.ini"
    else
      chmod u+w "$GAME_DIR/config.ini"
      log "Unlocked: $GAME_DIR/config.ini"
    fi
  fi

  remove_path "$FSR_DIR"
}

remove_mako() {
  local installer="$HOME/.local/bin/mako-installer"
  if [ -x "$installer" ]; then
    if [ "$IS_DRY_RUN" -eq 1 ]; then
      log "Would uninstall MAKO Renderer"
    else
      log "Uninstalling MAKO Renderer"
      "$installer" --uninstall || log "MAKO uninstaller failed; remove it from its app menu"
    fi
  fi

  remove_path "$HOME/.local/bin/mako-launch"
  remove_path "$HOME/.config/mako-render/runtime-state"
  remove_path "$HOME/.config/mako-render/conf.toml"
}

remove_state() {
  local directory
  for directory in cache mako optiscaler cyboman more-graphics; do
    remove_path "$STATE/$directory"
  done

  remove_path "$STATE/launch-options.txt"
}

main() {
  parse_arguments "$@"
  ensure_helpers
  find_game_directory
  check_game_closed

  log "Game: $GAME_DIR"
  clear_launch_options
  remove_game_files
  remove_mako
  remove_state

  if [ "$IS_DRY_RUN" -eq 1 ]; then
    log "Dry run complete. Nothing was changed."

    return
  fi

  log "Uninstall complete. Backups were kept in: $STATE/backups"
  log "The game's config.ini was kept and unlocked."
}

main "$@"
