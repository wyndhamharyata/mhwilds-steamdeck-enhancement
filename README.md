# Monster Hunter Wilds: Steam Deck Enhancement

A REFramework Lua mod and a shell installer for Monster Hunter Wilds on the Steam Deck. The mod targets 30 FPS.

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

The script installs REFramework, REFramework D2D, OptiScaler, the cyboman FSR 4.1.2 Lite Lossy upscaler, and MAKO FG. It uses your existing Decky LSFG-VK when it finds one. It closes Steam to set the Steam launch option. That is expected.

4. Return to Game Mode.
5. Launch the game.

The script reads Steam's library folders, so it finds the game on a microSD card. If it cannot find the game, pass the path:

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/install.sh | bash -s -- --game-dir /run/media/deck/CARD/steamapps/common/MonsterHunterWilds
```

To pick the frame generator yourself, add `--framegen mako`, `--framegen lsfg` or `--framegen none`.

## What changes

| Area | Default | What you see |
|---|---|---|
| Frame rate | 30 FPS target | Steady frames, not swings between 20 and 40 |
| Dynamic resolution | On | A softer image in heavy fights, sharp again after |
| Upscaler | FSR 4.1.2 Lite Lossy | Sharper than stock FSR 3 |
| Frame generation | MAKO, or LSFG-VK when installed | Smoother motion. The game still runs at 30 |
| Scenery culling | On | Less grass, fewer repeated props. Unique props stay |
| Small monsters and wildlife | 25% kept | Fewer background creatures. Quest targets stay |
| Fog and sky | Simplified | Softer fog, simpler sky, same colors |
| Resolution readout | Off | Shows the preset, the pixels and the scale |

## Controls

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

Each change saves at once. Quest targets and useful endemic life never go.

`Show render resolution` draws a small readout under the item bar. It shows the preset, the internal render resolution and the scale, like `Quality 853×480 67%`. It follows dynamic resolution as it moves.

## Frame generation

| Provider | What it needs | How you control it |
|---|---|---|
| MAKO | This script installs it | The REFramework toggle |
| LSFG-VK | Decky LSFG-VK and Lossless Scaling, which you install | The Decky plugin. REFramework only shows the status |

Frame generation adds frames between the real ones. Motion looks smoother. It does not raise real FPS and it does not cut input delay.

## Options

- `--game-dir PATH` - use a non-default game install path.
- `--framegen mako\|lsfg\|none` - pick the frame generator. The default is auto-detect.
- `--offline` - reuse files from the cache of a previous install.

## Uninstall

Close the game, then run:

```sh
./uninstall.sh
```

If you have no repository:

```sh
curl -fsSL https://github.com/wyndhamharyata/mhwilds-steamdeck-enhancement/raw/refs/heads/main/uninstall.sh | bash
```

The script clears the Steam launch option, removes the mod and its DLLs, unlocks `config.ini` and uninstalls MAKO. Decky LSFG-VK stays. Your timestamped backups stay in `~/.local/share/mhwilds-enhancement/backups`.

Pass `--game-dir PATH` if the script cannot find the game. Add `--dry-run` to see the list of removals.

## How it works

![What the mod does: the mod draws less, holds 30 FPS, upscales the image and generates frames](docs/what-the-mod-does.png)

<details>
<summary>Dynamic resolution</summary>

The mod reads the live upscaler level each frame and moves it to stay inside a frame-time budget.

- It takes frame times from a rolling 24-frame window and judges them by the median. One spike cannot trigger a change.
- It ignores samples taken while the camera turns.
- In a quest the budget is about 34 ms and the ceiling is `Balanced`. In the field the ceiling is `Max Quality` and it drops later.
- After each change it measures the real cost of that step. It reverts the step when the cost did not help, then it waits before the next try.
- It writes every window, drop and climb to `reframework/data/ResolutionLog-v5.csv`, with the medians before and after.

| Setting | Value |
|---|---|
| Quest floor and ceiling | Ultra Performance and Balanced |
| Field floor and ceiling | Max Performance and Max Quality |
| Drop threshold | 34 ms in a quest, 37 ms in the field |
| Climb bar | 31 ms in a quest, 35 ms in the field |

</details>

<details>
<summary>Renderer profile</summary>

The mod applies these once per area to engine-wide singletons, not to single objects.

| Target | Change |
|---|---|
| Mesh LOD | Bias 1 |
| SpeedTree LOD | Bias 2, streaming minimum LOD 5 |
| Shadows | Shadow map 218, filter 0 |
| Small objects | Culling ratio 24 |
| Sampling | Texture sampler bias 1.016 |
| Global illumination | Point cloud minimum LOD 0, base distance 8 m, probes at reduced voxel and radiance resolution |
| Ground streaming | At most 2 clipmap bakes and 12 page uploads per frame. This spreads the work across frames |
| Post-processing | Sharpness 0.431, vignette 2, temporal AA 5, film grain off |
| Fog | Start 30 m, density 0.65 |
| Sky | Simplified cloud quality, fewer cloud steps while the camera turns |

</details>

<details>
<summary>Scene culling</summary>

On each area load the mod walks the scene and thins what is far away or repeated.

- Grass and foliage: density 0.5 against stock 0.8, no grass shadow casting, and only a few foliage passes stay on. Grass beyond 100 m from the camera stays hidden.
- Repeated props: the mod groups copies of one prop family into clusters. A cluster needs 5 copies within 15 m. At `CullAmount: 10` each cluster hides up to 50% of its copies and always keeps 2 visible.
- Exempt: `sm13_` (climbable path vines), `Vine`, `Liana`, grass, the player, and anything within 1 m of the world origin.
- Lights: the mod turns off time-of-day lights at zero intensity and turns off fill-light shadows. It does not touch monster or effect lights.

`CullAmount` goes from `1` (hide 5% of a cluster) to `10` (hide 50%). `0` turns culling off. The mod restores every changed draw flag on area change or script reset. With `LogCulledNames` on, the next map load writes the names to `reframework/data/CulledNames.txt`.

</details>

<details>
<summary>Characters and effects</summary>

- The mod keeps a percentage of small monsters and wildlife, per area.
- It never removes quest targets. It tracks the boss by distance, so the boss survives over background creatures.
- It thins particle effects: it multiplies the spawn volume ratio of each effect by 0.465.

</details>

<details>
<summary>Frame generation</summary>

The mod toggles MAKO by rewriting its TOML config at `~/.config/mako-render/conf.toml`. It puts the old value back when the write fails. LSFG-VK has no Lua handle, so the mod only reports its state and the Decky plugin does the switching.

</details>

<details>
<summary>Resolution readout</summary>

The overlay reads the upscaling level and the window width. It maps the level to its preset name and scale, then draws the result with REFramework Direct2D: 14 px `Noto Sans Medium`, right-aligned under the item bar, 1 px outline. It sits inside the 16:9 picture, not the letterbox bar, so LSFG still detects the content area.

</details>

## Support

Run `tests/validate.sh` to check the package files.

Third-party licenses and credits: [THIRD_PARTY.md](THIRD_PARTY.md).