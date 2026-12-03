# Foliage LOD experiments

Branch snapshot of the work done on 2026-12-03. Nothing here is on `main`.

## User objective (verbatim)

Switch to version of the game just been released, I want you to search the internet and see How it performs, how it looks and how we can match them on both fronts particularly on the faraway foliage that I've been repeating myself since earlier. Then I want you to like do brainstorming with several other models including Opus, fable, Kimi, and GLM about this, and again find a way for us to have good asset during static view or like small camera movement but maintain camera performance on quick movement essentially I think we still could pull off the LOD fixes that we did earlier but I want us to control when the LOD actually loads and make the model appear before we decided to stop the camera movement so again proactive measuring whatever I want you to actually deep dive on it and make the experience better with similar quality and looks or even go down the path of custom assets to make sure we have the correct faraway measures that is saving on performance or maybe introduce dithering to faraway objects your call i want to have the best possible looks and maintain current level of performance especially on in-game assets

BTW, for opus and fable, please use the anthropic model, not open code model

## Research finding

The new release is the Switch 2 port (2026-12-04): locked 30 fps with stable frame pacing from about 648p docked and 432p handheld with DLSS; shadows and geometry simplified at distance; distant vegetation stops animating. Our wind is already off, so that lever was spent. The lesson was fixed distance budgets and stable pacing.

## Brainstorm prompt sent to Opus, Fable, Kimi and GLM

Each model received the measured facts (bias 0/0 still 35.2 ms; 0/0 turning 40.1 ms against 1/3 turning 37.4 ms; far shadows causing water shadow pop; wind already off; loose file loader enabled) plus the Switch 2 findings, and was asked for a ranked shortlist with mechanism, knob, frame-time effect, visual risk, patch robustness and a cheap first test, covering: a predictive/preload controller with concrete numbers and logging, distance-gated animation, dithering, custom `.tex` billboards, and the far-cascade shadow pop. Opus and Fable were run with `anthropic/` model IDs; Kimi and GLM with `opencode-go/` after the `opencode/` provider reported insufficient balance.

All four models rejected custom billboards and script-driven dithering. All recommended a static middle bias first, then an instrumented controller.

## Live findings

- `via.speedtree.SpeedTreeMasterInstance` is a **native** singleton. The old script used `get_managed_singleton`, which returned nil, so every earlier bias change silently did nothing. This explains the failed 22° and 35° gate attempts.
- "More graphics options" wrote `speedtree_lod_bias = 3` every 10 s while our mod wrote 2, producing a 5 s billboard flip. Trace: 273 frames at 2, 327 at 3; after both configs agreed on 2: 600/600 at 2.
- `SupportDitheredLodTransition` is already true on all foliage components; there is no missing dither flag.
- `sdk.hook` on `set_LodBias` forced the engine value to 0, not the requested value. The hook was removed; per-frame readback enforcement is used instead.
- The governor rescanned all foliage on camera movement and cost CPU during traversal; it was removed. Cost is now driven by translation plus rotation.
- `via.render.Mesh` has per-object `set_LodLevel` (8 levels on tested meshes), but `via.landscape.Foliage` does not, so per-mesh LOD cannot fix the billboard tree directly.

## Review prompts sent to Opus and Fable

After implementation, each reviewer was asked to check Lua/API errors, nil singletons, state-machine edge cases, cut detection, whether the controller is genuinely proactive, shadow-flag scoping, test quality, and one concrete fix before a Deck test. Their findings produced the native-accessor fix, the forced 10 s refresh, coarsening from any bias, cut detection using instantaneous angular speed, grass shadow scoping, probe `pcall` fixes, and a better state-machine test. Both re-verified the fixes.

## Final state on this branch

Predictive foliage LOD: fine bias 2, turning bias 3, coarsens when rotation exceeds 60°/s **and** translation exceeds 4 units/s, with extreme overrides at 100°/s or 8 units/s. Deceleration predicts a stop within 0.3 s and starts the stepped return before the camera settles. Density 0.4. The other mod's 10 s timer is routed through our controller.

Diagnostic scripts are in `tools/` and `autorun/LodProbe.lua`; they are for a live game session only.
