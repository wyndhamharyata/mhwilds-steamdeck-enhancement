# Open issue investigation

Deck is offline. Findings on this page come from the issue text, the repository, git history, public trackers, and an independent review pass.

## Issue #3: Steam Deck LCD black screen after intro

Report: black screen after the CAPCOM logo and warning screens. REFramework still opens, OptiScaler opens, and the pointer moves with heavy lag.

### Lead suspect: OLED config values applied to LCD

`install.sh` copies `config/config.ini` unchanged to every Deck and makes the file read-only. That file contains values from an OLED unit:

- `[Graphics] FullScreenDisplayModeIndex=37` line 40.
- `[RenderConfig] FullScreenDisplayMode=37` line 374. This is a second key.
- `DisplayMode37` is 1280x800 at 90 Hz. `DisplayMode36` is 1280x800 at 60 Hz.
- `[CPU] CPU=AMD Custom APU 0932` line 2 is the OLED APU. LCD reports `AMD Custom APU 0405`.
- `[Render/Adapter]` lists `DeviceId=5173` with `AMD Custom GPU 0932` line 187. LCD reports `DeviceId=5695` (`0x163F`) with `AMD Custom GPU 0405`. A device match fail can push the game onto a software adapter, which fits a black 3D image with working overlays and a slow pointer.
- The display mode table lists 90 Hz entries.
- Shader cache keys come from the test unit: `ShaderRevision=25120400`, `TightFitShaderCache=Enable`, `EcoShaderCache=True`.

Caveats:

- `WindowMode=Borderless` line 131 and 426, plus `FullScreenMode=false` line 375. An exclusive mode index may have little effect in borderless mode. Test full config removal too.
- `DisplayName=ANX7530 U` line 347 needs a model check. Web snippets tie it to a Steam Deck display, but I could not confirm LCD or OLED.
- The capcom logo and warnings already render through the same device. The lead assumes the title-screen display re-init applies these values.

### Other suspects

- First-boot shader compilation stall with frame generation. The pinned cache keys come from another unit. A slow first boot can look like a hang when frame generation multiplies a low base rate.
- MAKO or LSFG frame generation on LCD. `install.sh` selects LSFG when Decky LSFG-VK exists and selects MAKO otherwise. The reporter may have a different path than the test Deck.
- REFramework nightly and OptiScaler interaction. `install.sh` uses an unpinned nightly. Both tools share the Insert key on Linux.
- GPU clock pin. `clock-profile.sh` is not installed by `install.sh`, and no installer commit ever installed it. This suspect has little weight for an installer user.

### Tests for the reporter, one variable per boot

1. T0: wait 10 minutes at the black screen. Check title audio and pointer lag. A slow first boot that resolves points at shader compilation.
2. Back up `config.ini`, run `chmod u+w config.ini`, and stay unlocked for the remaining tests.
3. T1: delete `FullScreenDisplayModeIndex` line 40 and `FullScreenDisplayMode` line 374 only. Under borderless this may show no effect. Continue the bisect either way.
4. T2: also strip `[Render/Adapter]` lines 186-191.
5. T3: also strip `[CPU]` lines 1-3 and `[Render/Display]` lines 192-348. This file matches the proposed installer output. A clean boot here identifies the fix.
6. T4: delete `config.ini` and let the game regenerate it. A clean boot here with a failed T3 points at one tuned key. A black screen at T4 exonerates config. Continue with frame generation and DLL layers.
7. Reinstall with `--framegen none`. Test `--framegen mako` and `--framegen lsfg` after that.
8. Bisect layers: clean vanilla baseline, then REFramework only, OptiScaler only, frame generation only, bundled config only.
9. Ask for `re2_framework_log.txt` from a hanging boot and the current Steam launch options.

### Installer fix direction

Read `/sys/class/dmi/id/product_name`. `Jupiter` is LCD, `Galileo` is OLED. A candidate fix strips these lines for Jupiter:

| Lines | Content | Reason |
|---|---|---|
| 1-3 | whole `[CPU]` section | OLED APU identity |
| 40 | `FullScreenDisplayModeIndex=37` | cached mode selection |
| 186-191 | whole `[Render/Adapter]` | OLED device identity |
| 192-348 | whole `[Render/Display]` | 90 Hz cache and panel name |
| 374 | `FullScreenDisplayMode=37` | second mode key |

Keep `[Render]`, `[RenderDeviceDirectX12]`, and all tuned `[Graphics]` and `[RenderConfig]` values.

The display table has 38 entries (19 resolutions at 2 refresh rates). An LCD table would have fewer entries. Do not hardcode index 36 for Jupiter. Strip the keys and let the game enumerate modes again.

Install the stripped file unlocked on Jupiter. Let the first boot regenerate hardware sections, then lock the file if needed. Test the same stripped file on OLED once to confirm the game tolerates missing sections.

Wait for the reporter tests before an installer change.

## Issue #2: Infinite load after quest complete

Report: infinite loading screen after optional Chatacabra and Doshaguma quests. It happens after rewards and the save step. Main story hunts Nu Udra and Rey Dau did not hang. Reporter tried with and without mods and saw the same result.

Timing note: the reporter filed this issue before the targeted per-map limits work. The per-map limits exist only as local uncommitted changes. HEAD has percent-only thinning with an `isQuestTarget` exemption.

### Current facts

- The public code only removes small monsters and wildlife through `requestRemove`.
- `thinSmallMonster` skips quest targets through `isQuestTarget`.
- The issue report predates the targeted per-map limits work.
- The owner clock pin paths never entered `install.sh`. The reporter almost certainly used the SteamOS install path.

### Leading hypotheses

1. Online session resync at optional quest exit. Optional quests return to the prior world and online state. Story hunts use cutscenes or scripted flow. This split fits the hang set. Test offline first.
2. The "without mods" test left persistent files. The list below covers these.
3. Texture pak streaming at quest exit. `zz-fur-alpha.pak` covers Doshaguma but not Chatacabra, Rey Dau, or Nu Udra. Test by moving the pak out.
4. Read-only `config.ini` at the save step. The hang happens at the save step. The test is `chmod u+w config.ini`.
5. Option write during load. `refreshFog` calls `applySimplifiedClouds` every 5 seconds. That call writes option 243 with `setOptionValue2` and `applyOptionValue2`. It runs during quests and loading. One log check for option errors at the hang time covers this path.
6. Update-skip freeze in `EnemyCharacter.update` hook. This path is near dead. Load screens still render. `re.on_frame` likely keeps `enemyFrameCount` moving. Check whether the load icon animates during the hang to kill this path.
7. REFramework nightly regression around scene and save hooks. Nightly is unpinned. Test with `dinput8.dll` removed.

`onSceneLoadFadeIn` runs at fade-in after the load completes and only resets Lua tables. It cannot hold the preceding load.

While scripts run, three script paths can affect the return load: the update-skip hook, the option write, and the ground streaming throttles at `SteamDeckEnhancement.lua` lines 865-866. The throttles can stretch a load. They do not stop it without a cycle that waits on them.

### Persistent files and state

- `dinput8.dll` and REFramework.
- `dxgi.dll` and OptiScaler files, plus `OptiScaler.ini`.
- `pak_mods/zz-fur-alpha.pak`.
- `config.ini` with its read-only property. `uninstall.sh` only unlocks it. It does not restore the backup.
- `reframework/autorun/DensityCulling.lua`. `uninstall.sh` does not remove it, while `uninstall.ps1` does.
- Steam launch options. `steam-launch-options.py` replaces prior custom options.
- Any loose files under `natives/STM`.
- `shader.cache2` and Steam shader cache.
- Save-persisted options. `applySimplifiedClouds` writes cloud option 243 into the profile save and repeats every 5 seconds. Script removal does not revert that save data.

### Public references

- [REFramework #1890](https://github.com/praydog/REFramework/issues/1890): permanent loading screen with loose `.tex` files.
- [REFramework #1412](https://github.com/praydog/REFramework/issues/1412): black screen at startup with REFramework only on some Linux/Proton setups.

The OptiScaler wiki notes that OptiScaler depends on REFramework and that game updates can break the combination.

### Checks for the reporter

1. Repeat the optional quest offline.
2. Run `uninstall.sh`. Then delete `shader.cache2` and `config.ini`, let the game regenerate them, confirm `DensityCulling.lua` is gone, and confirm launch options are empty. Repeat the quest.
3. Run `chmod u+w config.ini` with the mod stack and repeat a quest.
4. Set both keep sliders to 100 and clear `Distant animation decimation`, then repeat the quest.
5. If it still hangs, test a new save file.
6. Send platform, install date, online mode, exact meaning of "without mods", and `re2_framework_log.txt` from a hang.

Order by information gain: offline test, clean uninstall baseline, unlock test, slider test, log.

No code change for this issue is justified yet.

## Reporter comment drafts

### Issue #3

On the black screen, wait 10 minutes and check title audio and pointer lag. Paste the output of these lines:

- `cat ~/.local/share/mhwilds-enhancement/launch-options.txt`
- `ls -l config.ini`
- `grep -n 'DeviceId=5173\|FullScreenDisplayModeIndex=37' config.ini`
- `tail -1 reframework/re2_framework_log.txt` twice, 30 seconds apart

Then back up `config.ini`, delete it, and boot once. If it still fails, reinstall with `--framegen none` and retry.

### Issue #2

Try the Chatacabra optional quest in offline mode. Run `uninstall.sh`, delete `shader.cache2` and `config.ini`, and retry. If it still hangs, reinstall, run `chmod u+w config.ini`, and retry. Also set both keep sliders to 100 and clear `Distant animation decimation`, then retry. Attach `re2_framework_log.txt` from a hang and say whether the loading icon animates.

## Small cleanup items

- Applied: `uninstall.sh` now removes `reframework/autorun/DensityCulling.lua`, with a matching assert in `tests/validate.sh`.
- Deferred: restoring the newest `config.ini` backup during uninstall discards later user settings. The owner can decide on this later.
- Deferred: the LCD config strip in `install.sh` waits for reporter results.

## Other Lua code issues found during review

These do not explain either issue.

- `restoreScene` reads `state.fogStartDistanceMeters` and `state.fogDensityRatio`, but scan stores `state.fogStartDistanceMetersDistanceMeters` and `state.fogDensityRatioRatio`.
- `updateCloudSteps` passes `cloudSteps` (undefined global). The local value is `cloudRaymarchStepCount`.
- `markCameraMoved` reads `state.lastCameraPosition`, but the code writes `state.lastCameraPositionPosition`.
- `restoreUpscalingLevel` and `synchronizeUpscalingContext` write `upscaling.commandedLevelLevel = nil`. The field is `upscaling.commandedLevel`.
- `config/OptiScaler.ini` has `FramerateLimit = 87.599998`, a 90 Hz value shipped to every platform.
- `config/OptiScaler.ini` has hardcoded `Z:\home\deck\...` cyboman paths. `link-cyboman-paths.py` rewrites them on normal install.
