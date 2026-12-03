-- Read-only reflection probe. Writes lod_probe.json next to the game's reframework/data folder.
-- Delete this script after one run; it is a diagnostic, not part of the enhancement.

local TYPE_NAMES = {
  "via.speedtree.SpeedTreeMasterInstance",
  "via.speedtree.SpeedTreeComponent",
  "via.speedtree.SpeedTreeObject",
  "via.landscape.FoliageManager",
  "via.landscape.Foliage",
  "via.landscape.FoliageComponent",
  "via.render.MeshRenderer",
  "via.hid.GamePad",
  "via.hid.GamePadDevice",
  "via.hid.Gamepad",
}

local KEYWORDS = {
  "lod", "distance", "bias", "anim", "wind", "fade", "dither",
  "stream", "cull", "budget", "impostor", "billboard", "blend",
  "quality", "priority", "rate", "shadow", "density",
  "stick", "axis", "analog", "pad",
}

local report = {}

local function collect(definition)
  local found = {}
  local groups = {
    { "methods", definition:get_methods() },
    { "fields", definition:get_fields() },
  }

  for _, group in ipairs(groups) do
    local names = {}
    for _, member in ipairs(group[2]) do
      local ok, name = pcall(function() return member:get_name() end)
      if ok then names[#names + 1] = name end
    end
    table.sort(names)
    found[group[1]] = names
  end

  return found
end

local function matches(name)
  local lower = name:lower()
  for _, keyword in ipairs(KEYWORDS) do
    if lower:find(keyword, 1, true) then return true end
  end

  return false
end

for _, typeName in ipairs(TYPE_NAMES) do
  local ok, definition = pcall(sdk.find_type_definition, typeName)
  local collected, found = false, nil
  if ok and definition then collected, found = pcall(collect, definition) end
  if not collected then
    report[typeName] = { missing = true }
  else
    local members = { methods = {}, fields = {} }
    for _, group in ipairs({ "methods", "fields" }) do
      for _, name in ipairs(found[group]) do
        if matches(name) then members[group][#members[group] + 1] = name end
      end
    end
    report[typeName] = members
  end
end

json.dump_file("lod_probe.json", report)
log.info("[LodProbe] wrote lod_probe.json")
