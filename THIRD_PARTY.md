# Third-party components

The installer downloads these components from their official GitHub releases. Their binaries are not stored in this repository.

| Component | Source | License |
|---|---|---|
| REFramework | https://github.com/praydog/REFramework-nightly | MIT |
| REFramework D2D | https://github.com/cursey/reframework-d2d | MIT |
| OptiScaler | https://github.com/optiscaler/OptiScaler | See upstream license. Used as an upscaler only. |
| MAKO Renderer / MAKO FG | https://github.com/eugeniosegala/MAKO | GPL-3.0-or-later |
| Decky LSFG-VK (optional) | https://github.com/PancakeTAS/lsfg-vk | User-installed and not distributed. Lossless Scaling is a paid Steam app. |
| cyboman FSR 4.1.2 Lite Lossy | https://github.com/zgauthier2000/fsr4-shader-performance-overrides | See upstream license and NOTICE.md. Modified upscaler DLL, single-player use only. |
| Switch 2 CPU preset resources | https://github.com/dzxrly/MHWS-NS2-Graphics-Preset-for-PC | MIT. `OptionCPUPresetData.user.3` and `ThermalConductorManagerSetting.user.3` come from this project. |

The game graphics preset and all game-side effects are contained in `config/config.ini`, the consolidated Lua mod and the two `natives` resources. No other mod files are installed or required.
