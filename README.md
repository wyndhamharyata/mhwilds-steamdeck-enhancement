# Monster Hunter Wilds: Steam Deck Enhancement

A REFramework Lua mod with installers for Monster Hunter Wilds on the Steam Deck and Windows. The goal is to both improve perceptive visual and stability of the FPS, targetting 30 FPS and framegen-ed to 60 FPS.
| | | |
|---|---|---|
| [![Monster Hunter Wilds on Steam Deck](https://img.youtube.com/vi/24CGbJpu82Y/maxresdefault.jpg)](https://www.youtube.com/watch?v=24CGbJpu82Y) | [![Monster Hunter Wilds on Steam Deck vs Lowest preset](https://img.youtube.com/vi/A4y6qX04epY/maxresdefault.jpg)](https://www.youtube.com/watch?v=A4y6qX04epY) | [![Dynamic resolution demo](https://img.youtube.com/vi/sERTwI-hfk8/maxresdefault.jpg)](https://youtu.be/sERTwI-hfk8) |

## Install

1. Switch to Desktop Mode.
2. Open Konsole.
3. Run this:

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/install.sh | bash
```

The script installs REFramework, REFramework D2D, OptiScaler, the cyboman FSR 4.1.2 Lite Lossy upscaler, and MAKO FG, though it uses your existing Decky LSFG-VK when it already installed instead of MAKO.

4. Return to Game Mode.
5. Launch the game.

The script reads Steam's library folders, so it should be able to find the game anywhere in the system, even if the game installed on a microSD card. If it cannot find the game, pass the path like this:

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/install.sh | bash -s -- --game-dir /run/media/deck/CARD/steamapps/common/MonsterHunterWilds
```

To pick the frame generator yourself, add `--framegen mako`, `--framegen lsfg` or `--framegen none`.

### Windows

Windows uses the same REFramework scripts and fur pak with a native installer. It needs PowerShell 5.1 and either `tar.exe` from Windows 10 1803 / Windows 11 or 7-Zip for the `.7z` archives.

1. Close Monster Hunter Wilds.
2. Open PowerShell.
3. Run this:

```powershell
powershell -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/install.ps1').Content))"
```

The script installs REFramework, REFramework D2D, OptiScaler, the matching cyboman FSR 4.1.2 Lite Lossy upscaler on supporting AMD cards, the mod scripts, and the fur texture pak. It detects the GPU, sets `Dxgi = false` and `Fsr4Preset = 4` in `OptiScaler.ini`, and sets `FrameGenerationProvider` to `none`. MAKO and LSFG-VK are Linux-only, so frame generation is left to the OptiScaler overlay or external tools such as Lossless Scaling.

4. Launch the game. On Nvidia set the in-game Upscaling option to DLSS; on AMD and Intel set it to FSR 3.1. Re-apply the CPU preset in the graphics options so the Switch 2 CPU values load.

If the game is not in the default Steam library, pass the path like this:

```powershell
powershell -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/install.ps1').Content)) -GameDir 'D:\SteamLibrary\steamapps\common\MonsterHunterWilds'"
```

Use `-Gpu amd`, `-Gpu nvidia` or `-Gpu intel` to override GPU detection, and `-Offline` to reuse cached downloads. If you downloaded this repository, `powershell -ExecutionPolicy Bypass -File .\install.ps1` works too.

The Windows installer does not overwrite `config.ini`, because the bundled one contains Steam Deck display and GPU values. Set display and graphics options in game, including the Upscaling option. No Steam launch options are needed on Windows. REFramework and OptiScaler both use Insert by default, so change one in its settings.

To remove the installed Windows files:

```powershell
powershell -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((Invoke-WebRequest -UseBasicParsing 'https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/uninstall.ps1').Content))"
```

Add `-DryRun` to see what would be removed. Backups are kept in `%LOCALAPPDATA%\mhwilds-enhancement\backups`.

## What changes

| Area | Default | 
|---|---|
| Frame rate | 30 FPS target | 
| Dynamic resolution | On | 
| Upscaler | FSR 4.1.2 Lite Lossy | 
| Frame generation | MAKO, or LSFG-VK when installed | 
| Scenery culling | On | 
| Endemic life | kept by default. Can be reduced in game |
| Fur and hair | Thicker hair and fur card alpha on Arkveld, Uth Duna, Doshaguma, Blangonga and Congalala |
| Switch 2 reductions | Fur physics off with thinner fur shells, ground tessellation and wetness off, CPU preset matched to Switch 2 |
| Fog and sky | Simplified View |

## Controls

Open `Wilds Performance` in the REFramework menu.

| Setting | Default |
|---|---:|
| Wildlife kept (%) | 100 |
| Thin grass | On |
| Cull repeated props | On |
| Distant animation decimation | On |
| Dynamic resolution | On |
| Show render resolution | Off |
| Frame generation | Toggle-able when use MAKO, if you use LSFG, control it via the Decky Plugin |

`Show render resolution` is an option to draws a small text that contains the preset, internal render resolution and scale of the Upscaling, Ex. `Quality 853×480 67%`. 

## Frame generation

| Provider | Behavior | How to control it |
|---|---|---|
| MAKO | Default options, installed by default | The REFramework toggle |
| LSFG-VK | Decky LSFG-VK and Lossless Scaling, will be used if it was found during install | The Decky plugin. REFramework only shows the status |

Framegen ONLY smooths the motion. It does not raise real FPS and it does not cut input delay.

## Options

- `--game-dir PATH` - use a non-default game install path.
- `--framegen mako\|lsfg\|none` - pick the frame generator. The default is auto-detect.
- `--offline` - reuse files from the cache of a previous install.

## Uninstall

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/uninstall.sh | bash
```

The script reset the Steam launch option, deletes the mod and its related DLLs, allows `config.ini` to be modified (this mod makes config to be read only) and uninstalls MAKO. Decky LSFG-VK doesn't get uninstalled.

Pass `--game-dir PATH` if the script cannot find the game. Add `--dry-run` to see the list of removals.

## How it works

<details>
<summary>Dynamic resolution</summary>

The mod checks frame time every frame and changes the upscaler level to stay near 30 FPS.

- It uses the last 24 frames and looks at the median, so one spike doesn't change anything.
- Frames taken while the camera is turning are ignored.
- In a quest, the budget is around 34 ms and the highest level is `Balanced`. In the field, it can go up to `Max Quality` and drops later.
- After a change, it checks if that step actually helped. If it didn't, it goes back and waits before trying again.
- Every window, drop and climb is written to `reframework/data/ResolutionLog-v5.csv`, with the medians before and after.

| | Quest | Field |
|---|---|---|
| Lowest level | Ultra Performance | Max Performance |
| Highest level | Balanced | Max Quality |
| Drops resolution at | 34 ms | 40 ms |
| Raises resolution below | 33.8 ms | 36 ms |

Leaving Ultra Performance in a quest allows up to 38 ms projected frame time instead of 33.8 ms. Returning to Ultra Performance still needs frame time over 40 ms.

</details>

<details>
<summary>Renderer profile</summary>

These are applied once when an area loads. They are engine-wide settings, not per object.

| Target | Change |
|---|---|
| Mesh LOD | Bias 1 |
| SpeedTree LOD | Bias 2, streaming minimum LOD 5 |
| Shadows | Shadow map 218, filter 0, contact shadows off |
| Small objects | Culling ratio 24 |
| Sampling | Texture sampler bias 1.016 |
| Texture streaming protection | Switch 2 rows: finer mips and LODs near the camera (mip 1 / LOD 1 to 10 m) |
| Global illumination | Point cloud minimum LOD 0, base distance 8 m, probes use lower voxel and radiance resolution |
| Ground streaming | At most 2 clipmap bakes and 12 page uploads per frame, so the work is spread across frames |
| Post-processing | Sharpness 0.431, TAA manual with jitter, vignette off, film grain off, bloom off |
| Fog | Start 30 m, density 0.65 |
| Sky | Simplified clouds, fewer cloud steps while the camera turns |

</details>

<details>
<summary>Scene culling</summary>

When an area loads, the mod goes through the scene and thins out things that are far away or repeated a lot.

- Grass and foliage: density is 0.24 instead of stock 0.8. Grass doesn't cast shadows and only a few foliage passes stay on. Grass farther than 100 m from the camera stays hidden.
- Repeated props: copies of the same prop are grouped together. A group needs 5 copies within 15 m. At `CullAmount: 14`, up to 70% of the group is hidden and at least 2 copies always stay visible.
- Never culled: `sm13_` (climbable path vines), `Vine`, `Liana`, grass, the player, and anything within 1 m of the world origin.
- Lights: time-of-day lights with zero intensity are turned off, and fill lights don't cast shadows. Monster and effect lights are not touched.

`CullAmount` goes from `1` (hide 5% of a group) to `14` (hide 70%). `0` turns it off. Everything is restored when the area changes or the script resets. If `LogCulledNames` is on, the names are written to `reframework/data/CulledNames.txt` on the next map load.

</details>

<details>
<summary>Characters and effects</summary>

- Wildlife is reduced to a percentage, per area.
- Quest targets are never removed. Every enemy is tracked by distance: past 60 m it updates every third frame, past 100 m every eighth frame. Quest targets are exempt.
- The boss is tracked by distance, so it stays over background creatures.
- Particle effects are thinned by multiplying the spawn volume ratio by 0.465.
- Monster fur and hair materials turn off temporal dithering when they awake, so strand tips do not stipple at low resolution.
- A pak mod replaces the fur and hair card ATOS textures for Arkveld, Uth Duna, Doshaguma, Blangonga and Congalala with a slightly dilated alpha mask, for thicker strands at low render resolution.

</details>

<details>
<summary>Switch 2 reductions</summary>

Two `.user.3` resources load through REFramework Loose File Loader. Turn Loose File Loader on in the REFramework menu if it is off.

- CPU preset: `OptionCPUPresetData.user.3` gives all five CPU preset tiers the Switch 2 values for animation quality, facial animation, effect count, water wetness, monster frame timing, handler frame timing and creature display count.
- Thermal conductor: `ThermalConductorManagerSetting.user.3` uses the Switch 2 grid of 15 x 4 x 15 voxels instead of 64 x 16 x 64, with lower per-frame counts.
- `Switch2Cuts.lua` scans every 90 frames and turns off ground tessellation, displacement and wetness, zeroes fur gravity and wind forces, and caps the fur shell count scale at 0.25.
- Active fur forces reset between scans, so the scan writes them again.

</details>

<details>
<summary>Frame generation</summary>

MAKO is toggled by editing its config at `~/.config/mako-render/conf.toml`. If the write fails, the old value is put back. LSFG-VK can't be controlled from Lua, so the mod only shows its state and the switching is done in the Decky plugin. MAKO and LSFG-VK are Linux-only, so on Windows frame generation starts off and is controlled by OptiScaler or an external tool.

</details>

<details>
<summary>Resolution readout</summary>

This reads the upscaling level and the window size, turns it into the preset name and scale, and draws it with REFramework Direct2D. It scales with the 16:9 picture and uses `Noto Sans Medium`, falling back to `Segoe UI` on Windows, right-aligned under the item bar, with an outline. It stays inside the 16:9 picture instead of the letterbox bar, so LSFG can still detect the game area.

</details>

## Support

Run `tests/validate.sh` to check the package files.

Third-party licenses and credits: [THIRD_PARTY.md](THIRD_PARTY.md).
