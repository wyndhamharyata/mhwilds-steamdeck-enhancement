# Monster Hunter Wilds: Steam Deck Enhancement

Holds a steady 30 FPS on the Steam Deck with a sharper image and fewer stutters, without hiding the world you came to see.

| | | |
|---|---|---|
| [![Monster Hunter Wilds on Steam Deck](https://img.youtube.com/vi/24CGbJpu82Y/maxresdefault.jpg)](https://www.youtube.com/watch?v=24CGbJpu82Y) | [![Monster Hunter Wilds on Steam Deck vs Lowest preset](https://img.youtube.com/vi/A4y6qX04epY/maxresdefault.jpg)](https://www.youtube.com/watch?v=A4y6qX04epY) | [![Dynamic resolution demo](https://img.youtube.com/vi/sERTwI-hfk8/maxresdefault.jpg)](https://youtu.be/sERTwI-hfk8) |

## Install

Switch to Desktop Mode, open Konsole, and run:

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/install.sh | bash
```

The installer:

- Downloads REFramework, REFramework D2D, OptiScaler, the cyboman FSR 4.1.2 Lite Lossy upscaler, and MAKO if LSFG-VK is not found.
- Sets the Steam launch option, closing Steam so the change sticks.
- Finds the game through Steam's library folders, including a microSD card.

When it says done, return to Game Mode and launch the game.

If the game is not found, pass its path:

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/install.sh | bash -s -- --game-dir /run/media/deck/CARD/steamapps/common/MonsterHunterWilds
```

## What changes

| Area | Default | What you notice |
|---|---|---|
| Target frame rate | 30 FPS | A steady frame rate instead of swings between 20 and 40 |
| Dynamic resolution | On | The image softens a little in heavy fights, sharpens when they end |
| Upscaler | FSR 4.1.2 Lite Lossy | Stronger, cleaner upscaling than the stock FSR 3 |
| Frame generation | MAKO, or LSFG-VK if installed | Smoother motion on screen; the game itself still runs at 30 |
| Scenery culling | On | Fewer repeated props, distant meshes and hidden lights; nothing near you disappears |
| Small monsters and wildlife | 25% kept | Fewer background creatures; quest targets are never removed |
| Fog and sky | Simplified | Softer fog and a simpler sky that keeps its colour |
| Render resolution readout | Off | Shows the current preset, pixel size and scale |

## In-game controls

Open `Steam Deck Performance` in the REFramework menu.

| Setting | Default |
|---|---:|
| Small monsters kept (%) | 25 |
| Wildlife kept (%) | 25 |
| Thin grass | On |
| Cull repeated props | On |
| Dynamic resolution | On |
| Show render resolution | Off |
| Frame generation | MAKO toggle when MAKO is used |

Changes save immediately. Quest targets and useful endemic life are never removed.

`Show render resolution` draws a small readout under the item bar with the active preset, the internal render resolution and the render scale, for example `Quality  853×480  67%`. It follows dynamic resolution as it changes.

## Frame generation

The mod auto-detects LSFG-VK and otherwise installs MAKO. Force a choice with `--framegen mako`, `--framegen lsfg`, or `--framegen none`.

| Provider | What it needs | How to control it |
|---|---|---|
| MAKO | Installed by this script | The in-game REFramework toggle |
| LSFG-VK | Decky LSFG-VK and Lossless Scaling, installed by you | The Decky plugin; the REFramework menu only shows its status |

Frame generation adds interpolated frames between real ones. It makes motion look smoother but does not raise the game's real FPS or reduce input delay.

## Options

- `--game-dir PATH` - use a non-default game install path.
- `--framegen mako\|lsfg\|none` - choose frame generation; default is auto-detect.
- `--offline` - reuse files already cached by a previous install.

## Uninstall

Close the game, then run:

```sh
./uninstall.sh
```

Without the repository:

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/uninstall.sh | bash
```

It clears the Steam launch option, removes the mod and its DLLs, unlocks `config.ini`, and uninstalls MAKO. Decky LSFG-VK is left installed, and your timestamped backups stay in `~/.local/share/mhwilds-enhancement/backups`.

If the game is not found, pass `--game-dir PATH`. Use `--dry-run` to see what it would remove.

## How it works

![What the mod does: dynamic resolution every frame, scenery trimming per area load, graphics settings on scene change, creature thinning, and frame generation before display](docs/what-the-mod-does.png)

<details>
<summary>Dynamic resolution</summary>

The mod reads the live upscaler level every frame and raises or lowers it to stay inside a frame-time budget.

- Frame times come from a rolling 24-frame window, judged by the median so one spike does not trigger a change.
- Samples taken while the camera turns are ignored, because turning is not representative.
- In a quest the budget is roughly 34 ms with a `Balanced` ceiling; in the field the ceiling is `Max Quality` and the drop point is later.
- After each change it measures the real cost of that step, reverts it if it did not help, and then pauses before trying again.
- Every window, drop and climb is written to `reframework/data/ResolutionLog-v5.csv` with the medians before and after.

| Setting | Value |
|---|---|
| Quest floor / ceiling | Ultra Performance / Balanced |
| Field floor / ceiling | Max Performance / Max Quality |
| Drop threshold | 34 ms in a quest, 37 ms in the field |
| Climb threshold | 35 ms in the field, 31 ms bar in a quest |

</details>

<details>
<summary>Renderer profile</summary>

Applied once per area to engine-wide singletons, not to individual objects.

| Target | Change |
|---|---|
| Mesh LOD | Bias 1 |
| SpeedTree LOD | Bias 2, streaming minimum LOD 5 |
| Shadows | Shadow map 218, filter 0 |
| Small objects | Culling ratio 24 |
| Sampling | Texture sampler bias 1.016 |
| Global illumination | Point cloud minimum LOD 0, base distance 8 m; probes at reduced voxel and radiance resolution |
| Ground streaming | At most 2 clipmap bakes and 12 physical page uploads per frame, so they never land in one frame |
| Post-processing | Sharpness 0.431, vignette 2, temporal AA 5, film grain off |
| Fog | Start distance 30 m, density 0.65 |
| Sky | Simplified cloud quality; fewer cloud steps while the camera turns |

</details>

<details>
<summary>Scene culling</summary>

On each area load the mod walks the scene and thins work that is far away or repeated.

- Grass and foliage: density is halved, grass shadow casting is turned off, and only a handful of foliage passes stay enabled.
- Repeated props: copies of one prop family are grouped into clusters. A cluster needs at least five copies within 15 m. Each cluster hides up to 50% of its copies at `CullAmount: 10`, and always keeps two visible.
- Exempt: names containing `sm13_` (climbable path vines), `Vine` or `Liana`, grass, the player, and anything within 1 m of the world origin.
- Lights: only a small set of nearby, non-essential lights stays on.

`CullAmount` runs from `1` (hide 5% of a cluster) to `10` (hide 50%), and `0` turns culling off. Every changed draw flag is restored on area change or script reset. With `LogCulledNames` on, the next map load writes the culled names to `reframework/data/CulledNames.txt`.

</details>

<details>
<summary>Characters and effects</summary>

- Small monsters and wildlife are kept at a percentage, chosen per area.
- Quest targets are never removed, and the boss is tracked by distance so it is kept over background creatures.
- Particle effects are thinned by lowering effect density on their containers.

</details>

<details>
<summary>Frame generation</summary>

MAKO is toggled by rewriting its TOML config (`~/.config/mako-render/conf.toml`) and restoring the previous value on failure. LSFG-VK has no Lua handle, so the mod only reports its state; the Decky plugin does the switching.

</details>

<details>
<summary>Renderer resolution readout</summary>

The overlay reads the current upscaling level and the window width, maps the level to its preset name and scale, and draws the result with REFramework Direct2D at 14 px `Noto Sans Medium`, right-aligned under the item bar with a 1 px outline. It sits inside the 16:9 picture rather than the letterbox bar, so LSFG still detects the content area.

</details>

## Support

Run `tests/validate.sh` to check the package files.

Third-party licenses and credits are in [THIRD_PARTY.md](THIRD_PARTY.md).
