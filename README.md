# Monster Hunter Wilds: Steam Deck Enhancement

All-in-One solution for best experience with Monster Hunter Wilds on Steam Deck. It is not only for the sake of frame rate, but also the best visual while targeting stable 30 FPS. 

| | | |
|---|---|---|
| [![Monster Hunter Wilds on Steam Deck](https://img.youtube.com/vi/24CGbJpu82Y/maxresdefault.jpg)](https://www.youtube.com/watch?v=24CGbJpu82Y) | [![Monster Hunter Wilds on Steam Deck vs Lowest preset](https://img.youtube.com/vi/A4y6qX04epY/maxresdefault.jpg)](https://www.youtube.com/watch?v=A4y6qX04epY) | [![Dynamic resolution demo](https://img.youtube.com/vi/sERTwI-hfk8/maxresdefault.jpg)](https://youtu.be/sERTwI-hfk8) |


## Install

Switch to desktop mode, then open terminal (Konsole) and run the following script:

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/install.sh | bash
```

It will download and install all of the necessary components for the mod to work. Including:
- REFramework
- OptiScaler
- MAKO FG, or your existing Decky LSFG-VK
- cyboman FSR 4.1.2 Lite Lossy upscaler

It will also set the Steam launch option, closing Steam so the change sticks.

The installer reads Steam's library folders, so it finds the game on a microSD card. If it still cannot find the game, pass the path with `--game-dir PATH`, for example `--game-dir /run/media/deck/CARD/steamapps/common/MonsterHunterWilds`.

When it says done, return to Game Mode and launch the game.

The installer auto-detects LSFG-VK. If it is installed, your existing LSFG-VK setup is used. Otherwise MAKO is installed. Force a choice with `--framegen mako`, `--framegen lsfg`, or `--framegen none`.

## Strongly recommended: Nexus object culling

One of the key features of this mod is aggressive selective culling. Using the Nexus DLL culler is strongly recommended for more selective culling and better visual coverage. The built-in culler remains available as a fallback. 

During installation of the script above, it asks for the **More graphics options** ZIP. Drag and drop the zip to the Konsole. Alternatively, you can leave it blank only if you want the built-in fallback (though not very good). 

To install it manually instead:

1. Download **More graphics options** manually from [Nexus Mods](https://www.nexusmods.com/monsterhunterwilds/mods/816).
2. From the ZIP, copy `reframework/plugins/object_culling.dll` and `reframework/autorun/More graphics options.lua` into the matching folders in the game directory. Create `plugins` if needed.
3. Launch the game. In the **More graphics options** REFramework menu, set environmental object culling to **7**. Leave its other graphics overrides disabled so they do not fight this preset.

When `object_culling.dll` is present, the built-in mesh culler turns itself off. 

## In-game controls

Open `Steam Deck Performance` in the REFramework menu.

| Setting | Default |
|---|---:|
| Small monsters kept (%) | 25 |
| Wildlife kept (%) | 25 |
| Dynamic resolution | On |
| Frame generation | MAKO toggle when MAKO is used |

Quest targets and useful endemic life are never removed. Changes save immediately. With LSFG-VK, use the Decky plugin to control frame generation; the REFramework menu only shows its status.

## What the preset does

- Target certain render resolution, texture quality and volumetric fog.
- Applies the tested sharpness, vignette, shadow resolution and mesh/SpeedTree LOD values.
- Reduces distant foliage, grass, mesh, light and shadow work.
- Keeps nearby savannah grass visible.
- Uses MAKO FG or LSFG-VK for smooth displayed motion. It does not raise the game's real FPS.
- Targets 30 FPS in quests with dynamic resolution. It uses Balanced through Ultra Performance as needed.
- Also uses dynamic resolution outside quests, but stays between Max Quality and Max Performance. It drops later and recovers sooner than in a quest.
- OptiScaler is used for the upscaling, with the cyboman FSR 4.1.2 Lite Lossy DLL.

## Options

-`--game-dir PATH` — use a non-default game install path.
-`--more-graphics ZIP` — install the strongly recommended Nexus object culler without prompting.
-`--framegen mako|lsfg|none` — choose frame generation; default is auto-detect.
-`--offline` — reuse files already cached by a previous install.

## Uninstall

Close the game, then run the uninstaller from the repository:

```sh
./uninstall.sh
```

If you installed with the one-line installer and do not have the repository, run:

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/uninstall.sh | bash
```

It clears the Steam launch option, removes the mod and its DLLs, unlocks `config.ini`, and uninstalls MAKO. Decky LSFG-VK is left installed. Your timestamped backups stay in `~/.local/share/mhwilds-enhancement/backups`.

If the uninstaller cannot find the game, pass `--game-dir PATH`. Use `--dry-run` to see what it would remove.

## Support

Run `tests/validate.sh` to check the package files.

Third-party licenses and credits are in [THIRD_PARTY.md](THIRD_PARTY.md).
