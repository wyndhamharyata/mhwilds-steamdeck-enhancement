#!/usr/bin/env bash
set -euo pipefail
PROJECT_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"

bash -n "$PROJECT_ROOT/install.sh"
bash -n "$PROJECT_ROOT/uninstall.sh"
python3 - "$PROJECT_ROOT" <<'PY'
import json, pathlib
project_root = pathlib.Path(__import__('sys').argv[1])
for path in sorted((project_root / 'config').glob('*.json')):
    with path.open() as f:
        json.load(f)
    print(f"json ok: {path.name}")
config_text = (project_root / 'config/SteamDeckEnhancement.json').read_text()
assert '"KeepPercent"' not in config_text
assert '"AnimalKeepPercent": 100' in config_text
assert '"CullAmount": 14' in config_text
assert '"CullEnabled": true' in config_text
assert '"ShowRenderResolution": false' in config_text
assert 'sm13_' in config_text
install_script = (project_root / 'install.sh').read_text()
assert 'culling_dll' not in install_script
assert 'REFramework-D2D.zip' in install_script
assert 'OverlayLayout.lua' in install_script
uninstall_script = (project_root / 'uninstall.sh').read_text()
assert 'reframework-d2d.dll' in uninstall_script
assert 'OverlayLayout.lua' in uninstall_script
assert 'DensityCulling.lua' in uninstall_script
for windows_helper in ('windows-common.ps1', 'install.ps1', 'uninstall.ps1'):
    assert (project_root / windows_helper).exists(), windows_helper
install_ps1 = (project_root / 'install.ps1').read_text()
assert 'Dxgi = false' in install_ps1
assert 'FrameGenerationProvider' in install_ps1
assert 'OverlayLayout.lua' in install_ps1
assert 'MAKO-Renderer' not in install_ps1
assert 'mako-launch' not in install_ps1
uninstall_ps1 = (project_root / 'uninstall.ps1').read_text()
assert 'OverlayLayout.lua' in uninstall_ps1
lua_source = (project_root / 'autorun/SteamDeckEnhancement.lua').read_text()
for module_path in sorted((project_root / 'autorun').glob('Deck*.lua')):
    lua_source += module_path.read_text()
assert 'settings.CullAmount' in lua_source
assert 'settings.CullAmount > 0' in lua_source
assert (project_root / 'autorun/DensityCulling.lua').exists()
assert (project_root / 'autorun/OverlayLayout.lua').exists()
assert (project_root / 'autorun/DeckDecals.lua').exists()
switch2_cuts_source = (project_root / 'autorun/Switch2Cuts.lua').read_text()
assert 'ShellCountScale' in switch2_cuts_source
assert 'GravityForce' in switch2_cuts_source
assert 'DirectWindForce' in switch2_cuts_source
assert 'EnableTessellation' in switch2_cuts_source
assert 'Wetness' in switch2_cuts_source
for native_relative_path in (
    'natives/STM/GameDesign/Common/Option/OptionCPUPresetData.user.3',
    'natives/STM/System/SystemSetting/ThermalConductorManagerSetting.user.3',
):
    assert (project_root / native_relative_path).exists(), native_relative_path
    assert native_relative_path.split('/STM/')[1] in install_script
    assert native_relative_path.split('/STM/')[1] in uninstall_script
    assert native_relative_path.split('/STM/')[1].replace('/', '\\') in install_ps1
    assert native_relative_path.split('/STM/')[1].replace('/', '\\') in uninstall_ps1
assert 'Switch2Cuts.lua' in install_script
assert 'Switch2Cuts.lua' in uninstall_script
assert 'Switch2Cuts.lua' in install_ps1
assert 'Switch2Cuts.lua' in uninstall_ps1
assert 'Switch2Cuts.txt' in uninstall_script
assert 'Switch2Cuts.txt' in uninstall_ps1
config_ini_text = (project_root / 'config/config.ini').read_text()
assert 'HandlerFrame=0' in config_ini_text
assert 'MonsterFrame=0' in config_ini_text
assert 'settings.CullEnabled' in lua_source
assert 'Cull repeated props' in lua_source
assert 'settings.CullExempt' in lua_source
assert 'Show render resolution' in lua_source
assert 'd2d.register' in lua_source
assert 'Wilds Performance' in lua_source
assert 'UseTempDither' in lua_source
assert 'Jupiter' in install_script
assert 'strip-lcd-config.py' in install_script
assert 'config.ini.lcd.tmp' in install_script
assert '/sys/devices/virtual/dmi/id/product_name' in install_script
assert (project_root / 'strip-lcd-config.py').exists()
assert 'fogStartDistanceMetersDistanceMeters' not in lua_source
assert 'fogDensityRatioRatio' not in lua_source
assert 'lastCameraPositionPosition' not in lua_source
assert 'commandedLevelLevel' not in lua_source
assert 'set_CloudRaymarchNum", cloudSteps' not in lua_source
assert 'atmosphere.cloudRaymarchStepCount' in lua_source
fur_pak_path = project_root / 'config/FurAlpha.pak'
assert fur_pak_path.exists() and fur_pak_path.read_bytes()[:4] == b'KPKA'
assert 'zz-fur-alpha.pak' in install_script
assert 'zz-fur-alpha.pak' in uninstall_script
optiscaler_ini = (project_root / 'config/OptiScaler.ini').read_text(errors='surrogateescape')
assert 'FGInput = nofg' in optiscaler_ini
assert 'FGOutput = nofg' in optiscaler_ini
PY

python3 - "$PROJECT_ROOT" <<'PY'
import pathlib, subprocess, tempfile
helper = pathlib.Path(__import__('sys').argv[1]) / 'steam-launch-options.py'
sample = '"Apps"\n{\n\t"2246340"\n\t{\n\t\t"LaunchOptions"\t\t"old"\n\t}\n\t"123"\n\t{\n\t\t"LaunchOptions"\t\t"keep"\n\t}\n}\n'
path = pathlib.Path(tempfile.mkdtemp()) / 'localconfig.vdf'
path.write_text(sample)
result = subprocess.run(['python3', str(helper), str(path), 'MAKO=1 %command%'], capture_output=True, text=True)
assert result.returncode == 0, result.stderr
written = path.read_text()
assert 'MAKO=1 %command%' in written
assert '"keep"' in written
print('steam launch options ok')
PY

if command -v luac >/dev/null 2>&1; then
  for lua_file in "$PROJECT_ROOT"/autorun/*.lua "$PROJECT_ROOT"/tests/*.lua; do
    luac -p "$lua_file"
  done
  echo "lua ok"
else
  echo "luac unavailable; skipped Lua syntax check"
fi

if command -v lua >/dev/null 2>&1; then
  (cd "$PROJECT_ROOT" && lua tests/test_mako_frame_generation.lua && lua tests/test_density_culling.lua && lua tests/test_overlay_layout.lua && lua tests/test_switch2_cuts.lua && lua tests/test_deck_modules.lua "$PROJECT_ROOT")
else
  echo "lua unavailable; skipped Lua module tests"
fi
bash "$PROJECT_ROOT/tests/test_install_layout.sh"
python3 - "$PROJECT_ROOT" <<'PY'
import pathlib, shutil, subprocess, sys, tempfile
root = pathlib.Path(sys.argv[1])
work = pathlib.Path(tempfile.mkdtemp())
config_path = work / 'config.ini'
optiscaler_path = work / 'OptiScaler.ini'
shutil.copyfile(root / 'config/config.ini', config_path)
shutil.copyfile(root / 'config/OptiScaler.ini', optiscaler_path)
subprocess.run(['python3', str(root / 'strip-lcd-config.py'), str(config_path), str(optiscaler_path)], check=True)
text = config_path.read_text()
for marker in ('[CPU]', '[Render/Adapter]', '[Render/Display]', 'FullScreenDisplayModeIndex=', 'FullScreenDisplayMode='):
    assert marker not in text, marker
for marker in ('[Graphics]', 'Algorithm=DLSS', 'GlobalDensity=0.5', '[RenderConfig]', '[RenderDeviceDirectX12]'):
    assert marker in text, marker
assert 'FramerateLimit = 58.400002' in optiscaler_path.read_text()
subprocess.run(['python3', str(root / 'strip-lcd-config.py'), str(config_path), str(optiscaler_path)], check=True)
assert config_path.read_text() == text
print('lcd config strip ok')
PY
echo "validation passed"
