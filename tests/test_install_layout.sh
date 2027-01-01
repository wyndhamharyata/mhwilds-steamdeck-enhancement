#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
WORK_DIRECTORY="$(mktemp -d)"
trap 'rm -rf "$WORK_DIRECTORY"' EXIT

cp -a "$PROJECT_ROOT/." "$WORK_DIRECTORY/repo"
FAKE_GAME_DIRECTORY="$WORK_DIRECTORY/game"
mkdir -p "$FAKE_GAME_DIRECTORY/reframework/autorun" "$FAKE_GAME_DIRECTORY/reframework/data" \
  "$FAKE_GAME_DIRECTORY/pak_mods" "$FAKE_GAME_DIRECTORY/natives/STM/Existing" \
  "$WORK_DIRECTORY/backups" "$WORK_DIRECTORY/state"
printf 'existing unrelated\n' > "$FAKE_GAME_DIRECTORY/natives/STM/Existing/Keep.file"
printf 'old config\n' > "$FAKE_GAME_DIRECTORY/config.ini"

python3 - "$WORK_DIRECTORY/repo/install.sh" "$FAKE_GAME_DIRECTORY" "$WORK_DIRECTORY" <<'PY'
import sys

path, fake_game, work = sys.argv[1], sys.argv[2], sys.argv[3]
source = open(path).read()
assert source.rstrip().endswith('main "$@"')
test_body = f'''
is_lcd_deck() {{ return 1; }}
AUTORUN_DIRECTORY="{fake_game}/reframework/autorun"
DATA_DIRECTORY="{fake_game}/reframework/data"
PLUGINS_DIRECTORY="{fake_game}/reframework/plugins"
GAME_DIRECTORY="{fake_game}"
BACKUP_DIRECTORY="{work}/backups"
STATE_DIRECTORY="{work}/state"
FSR_DIRECTORY="{work}/fsr"
install_consolidated_mod
install_fur_textures
install_native_overrides
install_measured_config
'''
source = source.rstrip()[: -len('main "$@"')] + test_body
open(path, "w").write(source)
PY

bash "$WORK_DIRECTORY/repo/install.sh" > /dev/null

test -f "$FAKE_GAME_DIRECTORY/reframework/autorun/Switch2Cuts.lua"
test -f "$FAKE_GAME_DIRECTORY/reframework/autorun/SteamDeckEnhancement.lua"
test -f "$FAKE_GAME_DIRECTORY/reframework/data/SteamDeckEnhancement.json"
test -f "$FAKE_GAME_DIRECTORY/pak_mods/zz-fur-alpha.pak"
test -f "$FAKE_GAME_DIRECTORY/natives/STM/GameDesign/Common/Option/OptionCPUPresetData.user.3"
test -f "$FAKE_GAME_DIRECTORY/natives/STM/System/SystemSetting/ThermalConductorManagerSetting.user.3"
test -f "$FAKE_GAME_DIRECTORY/natives/STM/Existing/Keep.file"
cmp "$PROJECT_ROOT/autorun/Switch2Cuts.lua" "$FAKE_GAME_DIRECTORY/reframework/autorun/Switch2Cuts.lua"
cmp "$PROJECT_ROOT/natives/STM/GameDesign/Common/Option/OptionCPUPresetData.user.3" "$FAKE_GAME_DIRECTORY/natives/STM/GameDesign/Common/Option/OptionCPUPresetData.user.3"
cmp "$PROJECT_ROOT/natives/STM/System/SystemSetting/ThermalConductorManagerSetting.user.3" "$FAKE_GAME_DIRECTORY/natives/STM/System/SystemSetting/ThermalConductorManagerSetting.user.3"
grep -q '^MonsterFrame=0' "$FAKE_GAME_DIRECTORY/config.ini"
grep -q '^HandlerFrame=0' "$FAKE_GAME_DIRECTORY/config.ini"
test -f "$WORK_DIRECTORY/backups/config.ini"

bash "$WORK_DIRECTORY/repo/install.sh" > /dev/null
cmp "$PROJECT_ROOT/autorun/Switch2Cuts.lua" "$FAKE_GAME_DIRECTORY/reframework/autorun/Switch2Cuts.lua"
printf 'log\n' > "$FAKE_GAME_DIRECTORY/reframework/data/Switch2Cuts.txt"
printf 'unrelated\n' > "$FAKE_GAME_DIRECTORY/reframework/autorun/Unrelated.lua"

python3 - "$WORK_DIRECTORY/repo/uninstall.sh" "$FAKE_GAME_DIRECTORY" "$WORK_DIRECTORY" <<'PY'
import sys

path, fake_game, work = sys.argv[1], sys.argv[2], sys.argv[3]
source = open(path).read()
assert source.rstrip().endswith('main "$@"')
test_body = f'''
GAME_DIRECTORY="{fake_game}"
FSR_DIRECTORY="{work}/fsr"
IS_DRY_RUN=0
remove_game_files
'''
source = source.rstrip()[: -len('main "$@"')] + test_body
open(path, "w").write(source)
PY

bash "$WORK_DIRECTORY/repo/uninstall.sh" > /dev/null

test ! -e "$FAKE_GAME_DIRECTORY/reframework/autorun/Switch2Cuts.lua"
test ! -e "$FAKE_GAME_DIRECTORY/reframework/data/Switch2Cuts.txt"
test ! -e "$FAKE_GAME_DIRECTORY/natives/STM/GameDesign/Common/Option/OptionCPUPresetData.user.3"
test ! -e "$FAKE_GAME_DIRECTORY/natives/STM/System/SystemSetting/ThermalConductorManagerSetting.user.3"
test -f "$FAKE_GAME_DIRECTORY/natives/STM/Existing/Keep.file"
test -f "$FAKE_GAME_DIRECTORY/reframework/autorun/Unrelated.lua"

echo "install layout ok"
