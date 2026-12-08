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
- REFramework D2D, used by the render-resolution readout
- OptiScaler
- MAKO FG, or your existing Decky LSFG-VK
- cyboman FSR 4.1.2 Lite Lossy upscaler

It will also set the Steam launch option, closing Steam so the change sticks.

The installer reads Steam's library folders, so it finds the game on a microSD card. If it still cannot find the game, pass the path with `--game-dir PATH`, for example `--game-dir /run/media/deck/CARD/steamapps/common/MonsterHunterWilds`.

When it says done, return to Game Mode and launch the game.

The installer auto-detects LSFG-VK. If it is installed, your existing LSFG-VK setup is used. Otherwise MAKO is installed. Force a choice with `--framegen mako`, `--framegen lsfg`, or `--framegen none`.

## Object culling

The preset includes a clean-room scenery culler. It needs no third-party plugin and no Nexus download. The installer removes an older Nexus culler if one is present, because two cullers fight over the same objects.

Mesh culling is experimental and off by default (`CullAmount: 0`). While it is off, the mod does not scan meshes or change their draw flags.

To opt in, set `CullAmount` in `reframework/data/SteamDeckEnhancement.json` from `1` (thin 5% of dense clusters) to `10` (thin 50%). Only families with at least five nearby copies are touched, and every cluster keeps at least two copies. Unique props, gimmicks, grass and objects near the world origin are skipped. Names containing `sm13_`, `Vine` or `Liana` are exempt; add more name fragments to `CullExempt` if needed.

To record culled prop names, set `LogCulledNames` to `true`. The next map load writes them to `reframework/data/CulledNames.txt`.

## In-game controls

Open `Steam Deck Performance` in the REFramework menu.

| Setting | Default |
|---|---:|
| Small monsters kept (%) | 25 |
| Wildlife kept (%) | 25 |
| Thin grass | On |
| Cull repeated props | Off |
| Dynamic resolution | On |
| Show render resolution | Off |
| Frame generation | MAKO toggle when MAKO is used |

Quest targets and useful endemic life are never removed. Changes save immediately. With LSFG-VK, use the Decky plugin to control frame generation; the REFramework menu only shows its status.

`Show render resolution` adds a small readout below the item bar with the active upscaling preset, the internal render resolution and the render scale, for example `Quality  853×480  67%`. It follows dynamic resolution as it changes, and it is off by default. The readout is drawn inside the 16:9 picture, not in the letterbox bars, so LSFG still detects the content area correctly.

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
