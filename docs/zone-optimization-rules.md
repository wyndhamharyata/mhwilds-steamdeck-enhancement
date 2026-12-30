# Zone optimization rules

Rules for adding performance tuning for one Monster Hunter Wilds map in this repository. Read this before touching any zone.

## Hard rules

1. Scope every zone change to one stage.
   - Resolve the raw stage value once from the `app.FieldDef.STAGE` static field for the stage name, for example `ST103`.
   - Compare that raw value with `app.EnvironmentManager._CurrentStage`.
   - Refresh the cached boolean on scene load and every 0.5 to 1 second.
   - Treat an unreadable stage as unknown. Keep the current state and do not apply or restore zone settings from an unknown read.

2. Restore every zone change when the player exits the zone, on scene change, and on script reset.
   - Save the original component values before changing them.
   - Restore those values in `re.on_script_reset` and on stage exit.
   - Hot reload has no automatic restore for old Lua state. The restore path must run on reset.

3. Do not change dynamic resolution for one zone unless the user asks for it directly.
   - Keep the upscaling ceilings, floors, drop thresholds, climb thresholds, quest behavior, context resets, and resolution log behavior unchanged.
   - The earlier Oilwell Basin attempt changed the field floor and made non-hunt play drop to Ultra Performance. That change was rejected.

4. Do not disable lighting, atmosphere, shadows, or post-effect systems for a zone.
   - Leave these alone: directional light shadows, GI radiance volume, volumetric fog control, SSAO, geometry AO, cloudscape, atmosphere, motion blur, lens flare, and light shaft filters.
   - The earlier Oilwell Basin attempt disabled several of these. The map looked flat, bright, and broken.

5. Do not hide structural geometry for performance.
   - Never hide all meshes beyond a distance.
   - Never raise the repeated-prop culling fraction or lower the cluster size for a zone with large structures.
   - Disable the shared prop culling scan on a zone when its names overlap with floors, walls, ceilings, or rock layers.
   - The earlier Oilwell Basin attempt hid upper-floor geometry, leaked sunlight into lower strata, and opened a void behind the map.

6. Do not override geometry selection knobs without a visual check at every stratum.
   - Mesh LOD bias, small-object culling ratio, and streaming protection rows caused structural regressions in Oilwell Basin.
   - Keep these at the shared defaults for a new zone until a map-specific visual pass proves the values.

7. Keep runtime safety when calling the game.
   - Wrap scene component queries in a shared helper with `pcall` for both `findComponents` and `get_size`.
   - Scene transitions can return invalid component objects. An unchecked `get_size` call caused the reported Lua error in `scanFog`.
   - Use `state.findSceneComponents(scene, typeName)` from `SteamDeckEnhancement.lua`.
   - Wrap optional component setters in `pcall` when the engine may not expose a setter.
   - Watch the Lua 200 local variable limit. Store persistent helpers and state on the `state` table or another table field.

8. Keep validation and measurement clear.
   - Run `bash tests/validate.sh` before and after edits.
   - Test on the Deck with frame generation off when checking pre-frame-generation FPS, or confirm the log counts real frames.
   - Use at least two 30-second `ResolutionLog-v5.csv` windows while standing still.
   - Capture screenshots at upper and lower strata, looking up and across, and inspect the menu for `No Script Errors... yet!`.
   - Do not claim the FPS target when the setting that reached it breaks visuals.

## Safe tuning order for a new zone

Apply one group at a time. Measure after each group. Capture a screenshot after each group.

1. Verify stage detection and restoration with a harmless marker.
2. Apply light point-cloud GI tuning.
   - Raise GI minimum LOD modestly.
   - Lower GI streaming distance and probe ray count.
   - Move the probe start distance.
3. Reduce grass density on zones with low foliage value.
4. Reduce cloud raymarch steps.
5. Remove extra foliage passes only on zones with sparse foliage.
6. Reduce effect spawn ratio, one time per quality settings object. Do not multiply the ratio on every request.
7. Cap shadow map resolution at a sane minimum. Keep shadows enabled.
8. Tune sampler bias only if texture bandwidth is the bottleneck.
9. Stop there. Recheck upper and lower strata before testing any geometry or lighting change.

## Known failed changes

These were tested in Oilwell Basin and reverted.

- ST103 dynamic resolution ceiling, floor, thresholds, and climb cost changes. Rejected by the user.
- Directional light shadows disabled. Lighting broke.
- GI radiance volume disabled. Lighting broke.
- Volumetric fog, SSAO, geometry AO, cloudscape, atmosphere, motion blur, and lens flare disabled. Visuals broke.
- Far prop hiding at 32 m or 50 m. Upper floors disappeared from lower strata.
- Stronger repeated-prop culling at 80 percent and groups of 3 or more. Structural pieces could disappear.
- Mesh LOD bias 4, small-object culling 80, and coarser streaming protection. Structural regressions appeared.

## Zone stage pattern

Use one cached stage value per script.

```lua
local STAGE_NAME = "ST103"

local stageValue = nil
local isStageResolved = false
local cachedIsActive = false
local nextCheckSeconds = -1

local function resolveStageValue()
  if isStageResolved then return stageValue end

  local isTypeFound, stageType = pcall(sdk.find_type_definition, "app.FieldDef.STAGE")
  if not isTypeFound or not stageType then return nil end

  local isFieldsFound, stageFields = pcall(function() return stageType:get_fields() end)
  if not isFieldsFound or not stageFields then return nil end

  for _, field in ipairs(stageFields) do
    if field:is_static() and field:get_name() == STAGE_NAME then
      local isReadable, value = pcall(function() return field:get_data(nil) end)
      if isReadable then stageValue = value end
      break
    end
  end

  if stageValue ~= nil then isStageResolved = true end

  return stageValue
end
```

Compare with strict equality against the raw `_CurrentStage` field. Do not compare stringified values.

## Deck workflow

Game path: `/home/deck/.steam/steam/steamapps/common/MonsterHunterWilds`

Useful files under the game directory:

- `reframework/autorun/SteamDeckEnhancement.lua`
- `reframework/autorun/OilwellBasinLite.lua`
- `reframework/data/ResolutionLog-v5.csv`
- `reframework/data/SteamDeckEnhancement.json`
- `reframework/data/ClockMode.txt`
- `re2_framework_log.txt`

First game boot opens the REFramework menu. Close it before sending game input.

For hot reload without closing the game:

1. Copy updated Lua files to `reframework/autorun/`.
2. Send the REFramework menu key `F13` to display `:1`. Map keycode 191 to `F13` with `xmodmap -e "keycode 191 = F13"` after an Xwayland restart.
3. Capture a screenshot with the desktop portal `org.freedesktop.portal.Screenshot.Screenshot` to read the menu position from `ref_ui.ini`.
4. Click `Reset scripts`, wait for `Running script ...SteamDeckEnhancement.lua` in the log, then close the menu.
5. Capture a screenshot and check the ScriptRunner `Last Script Error` field.

For visual checks, save screenshots with the portal and inspect them directly. Compare with the unmodified `HEAD` scripts when a structural bug appears. If the bug remains with all repository scripts removed, stop blaming the repository mod.

For `config.ini` changes, confirm the game is closed, back up the file, `chmod u+w`, edit, then restore read-only mode. The game ignores edits to a locked file.

## Definition of done

A zone change is complete when all of these hold:

- The change applies only on the target stage.
- Shared resolution scaling and lighting behavior stay unchanged.
- No structural geometry disappears at any stratum.
- No Lua error appears in ScriptRunner or the log after a scene load and script reset.
- `bash tests/validate.sh` passes.
- Screenshots at upper and lower strata look correct.
- `ResolutionLog-v5.csv` shows the claimed FPS result with the final settings.
- The summary states what was measured, what was not measured, and the remaining visual risk.
