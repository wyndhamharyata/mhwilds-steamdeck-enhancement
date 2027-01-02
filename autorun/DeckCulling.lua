-- Mesh and foliage visibility: one registry, staged scene passes, density thinning.
local deck
local settings
local DensityCulling

local state = {
  foliage = {},
  culledMeshes = {},
  hidden = {},
  pass = { phase = "idle", queue = {}, meshIndex = 0, foliageQueue = {},
    foliageIndex = 0, entries = {}, known = {}, frameCount = 0 },
  isScanPending = true,
}

local FOLIAGE_FLAGS = {
  "DrawShadowCast",
  "DrawFarCascadeShadowCast",
  "DrawSignedDistanceField",
  "DrawVoxelize",
  "DrawEnvmap",
}
local ENABLED_FOLIAGE_PASSES = {
  DrawShadowCast = true,
  DrawFarCascadeShadowCast = false,
  DrawSignedDistanceField = true,
  DrawVoxelize = false,
  DrawEnvmap = false,
}

local function isCullExempt(name)
  for _, pattern in ipairs(settings.CullExempt) do
    if name:find(pattern, 1, true) then return true end
  end

  return false
end

local function isCullEligible(name)
  local prefix = name:sub(1, 2)

  return prefix == "sm" or prefix == "st" or prefix == "Pr"
end

local function isNearOrigin(position)
  return math.abs(position.x) < 1 and math.abs(position.z) < 1
end

state.readParentGameObject = function(gameObject)
  local isTransformReadable, transform = pcall(function() return gameObject:call("get_Transform") end)
  if not isTransformReadable or not transform then return nil end

  local isParentReadable, parent = pcall(function() return transform:call("get_Parent") end)
  if not isParentReadable or not parent then return nil end

  local isObjectReadable, parentObject = pcall(function() return parent:call("get_GameObject") end)
  if not isObjectReadable then return nil end

  return parentObject
end

state.walkAncestorNames = function(gameObject, visitName)
  local currentObject = gameObject
  local depth = 0
  while currentObject and depth < 8 do
    depth = depth + 1
    local isNameReadable, name = pcall(function() return currentObject:call("get_Name") end)
    if not isNameReadable or not name then return false end
    if visitName(name) then return true end

    currentObject = state.readParentGameObject(currentObject)
  end

  return false
end

state.isExemptMesh = function(component, gameObject, ownName)
  if ownName and isCullExempt(ownName) then return true end

  local hasExemptAncestor = state.walkAncestorNames(gameObject, isCullExempt)
  if hasExemptAncestor then return true end

  local isMaterialReadable, material = pcall(function() return component:call("get_MaterialName") end)

  return isMaterialReadable and type(material) == "string" and isCullExempt(material) or false
end

state.classifyMeshOwner = function(gameObject, ownName)
  local isExempt = ownName ~= nil and isCullExempt(ownName) or false
  local isCreature = false
  state.walkAncestorNames(gameObject, function(name)
    if not isExempt and isCullExempt(name) then isExempt = true end
    if not isCreature then
      local lowerName = name:lower()
      isCreature = name == "MasterPlayer" or lowerName:find("seikret", 1, true)
        or lowerName:find("otomo", 1, true) or lowerName:find("palico", 1, true)
        or lowerName:match("^em%d") ~= nil or lowerName:match("^ch%d+_") ~= nil
    end

    return isExempt and isCreature
  end)

  return isExempt, isCreature
end


local culledNames = {}

local function noteCulledName(name, position, component)
  if not settings.LogCulledNames then return end

  local material = select(2, pcall(function() return component:call("get_MaterialName") end))
  if type(material) ~= "string" then material = "" end

  culledNames[#culledNames + 1] = string.format("%s|%s|%.1f,%.1f,%.1f",
    name, material, position.x, position.y, position.z)
end

local function writeCulledNames()
  if not settings.LogCulledNames then return end

  local file = io.open("CulledNames.txt", "w")
  if not file then return end

  for _, name in ipairs(culledNames) do
    file:write(name, "\n")
  end
  file:close()
end

-- One registry owns every visibility change, with the exact original of each flag it touched.
state.hideMesh = function(component)
  if state.hidden[component] then return end

  local isDrawReadable, drawDefault = pcall(function() return component:call("get_DrawDefault") end)
  local isEnabledReadable, isEnabled = pcall(function() return component:call("get_Enabled") end)
  if not isDrawReadable or drawDefault ~= true then return end

  state.hidden[component] = {
    drawDefault = drawDefault,
    enabled = isEnabledReadable and isEnabled or nil,
  }
  pcall(function() component:call("set_DrawDefault", false) end)
  state.culledMeshes[#state.culledMeshes + 1] = component
end

state.showMesh = function(component)
  local record = state.hidden[component]
  if not record then return end

  state.hidden[component] = nil
  pcall(function() component:call("set_DrawDefault", record.drawDefault) end)
  if record.enabled ~= nil then
    pcall(function() component:call("set_Enabled", record.enabled) end)
  end
end

state.restoreHidden = function()
  for component in pairs(state.hidden) do
    state.showMesh(component)
  end
  state.culledMeshes = {}
end

-- Chunked mesh pass feeding density selection; exempt meshes are skipped untouched.
state.buildMeshEntry = function(component)
  local isObjectReadable, gameObject = pcall(function() return component:call("get_GameObject") end)
  if not isObjectReadable or not gameObject then return nil end

  local isNameReadable, name = pcall(function() return gameObject:call("get_Name") end)
  name = isNameReadable and name or ""
  -- Prefix filter first: ineligible names skip the ancestor walk, position read, and material read.
  local isGrass = name:find("Grass") ~= nil or name:find("Inaho") ~= nil
  if not isCullEligible(name) or isGrass then return nil end

  local isExempt, isCreature = state.classifyMeshOwner(gameObject, name)
  if not isExempt then
    local isMaterialReadable, material = pcall(function() return component:call("get_MaterialName") end)
    isExempt = isMaterialReadable and type(material) == "string" and isCullExempt(material) or false
  end
  if isExempt then return nil end

  local isPositionReadable, position = pcall(function()
    return gameObject:call("get_Transform"):call("get_Position")
  end)
  if not isPositionReadable or not position or isNearOrigin(position) then return nil end

  return {
    component = component,
    name = name,
    family = DensityCulling and DensityCulling.findFamilyName(name) or name,
    x = position.x,
    y = position.y,
    z = position.z,
    isEligible = true,
    isCreature = isCreature,
  }
end

state.processMeshChunk = function()
  local pass = state.pass
  -- Refs are copied into the queue within one frame; native lists expire across frames.
  local chunkEndIndex = math.min(pass.meshIndex + 256, #pass.queue)
  for queueIndex = pass.meshIndex + 1, chunkEndIndex do
    local component = pass.queue[queueIndex]
    if component and not pass.known[component] then
      pass.known[component] = true
      local entry = state.buildMeshEntry(component)
      if entry then pass.entries[#pass.entries + 1] = entry end
    end
  end
  pass.meshIndex = chunkEndIndex

  if pass.meshIndex < #pass.queue then return end

  pass.queue = {}
  pass.phase = "idle"
  if not settings.CullEnabled or settings.CullAmount <= 0 or not DensityCulling then return end

  local eligibleEntries = {}
  for _, entry in ipairs(pass.entries) do
    if not entry.isCreature then eligibleEntries[#eligibleEntries + 1] = entry end
  end
  local isSelected, hiddenEntries = pcall(DensityCulling.selectHidden, eligibleEntries, settings.CullAmount)
  if not isSelected then return end

  for _, entry in ipairs(hiddenEntries) do
    state.hideMesh(entry.component)
    noteCulledName(entry.name, entry, entry.component)
  end
  writeCulledNames()
end

state.applyFoliageEntry = function(component)
  local isObjectReadable, gameObject = pcall(function() return component:call("get_GameObject") end)
  if not isObjectReadable or not gameObject then return end

  local isNameReadable, name = pcall(function() return gameObject:call("get_Name") end)
  name = isNameReadable and name or ""
  -- Vine gimmicks decide mesh visibility from foliage voxel/SDF data; touching these flags hides them.
  local isExemptFoliage = isCullExempt(name) or state.walkAncestorNames(gameObject, isCullExempt)
  if isExemptFoliage then return end

  local entry = {
    component = component,
    original = {},
    drawDefault = component:call("get_DrawDefault"),
    isGrassHidden = false,
  }

  for _, flag in ipairs(FOLIAGE_FLAGS) do
    entry.original[flag] = component:call("get_" .. flag)
    local isPassEnabled = ENABLED_FOLIAGE_PASSES[flag] == true and entry.original[flag] == true
    component:call("set_" .. flag, isPassEnabled == true)
  end

  state.foliage[#state.foliage + 1] = entry
  local isGrass = name:find("Grass") ~= nil or name:find("Inaho") ~= nil
  if settings.ThinGrass and isGrass then
    -- Grass is thinned by density only. Hiding whole patches by distance removed all Windward grass.
    component:call("set_AllowDensityCulling", true)
    component:call("set_DrawShadowCast", false)
  end
end

state.processFoliageChunk = function()
  local pass = state.pass
  local chunkEndIndex = math.min(pass.foliageIndex + 128, #pass.foliageQueue)
  for queueIndex = pass.foliageIndex + 1, chunkEndIndex do
    local component = pass.foliageQueue[queueIndex]
    if component then pcall(state.applyFoliageEntry, component) end
  end
  pass.foliageIndex = chunkEndIndex
  if pass.foliageIndex >= #pass.foliageQueue then
    pass.foliageQueue = {}
    pass.phase = "mesh"
    state.startMeshPass()
  end
end

state.startMeshPass = function()
  local pass = state.pass
  local scene = deck.readCurrentScene()
  if not scene then
    pass.phase = "idle"

    return
  end

  local meshList, meshCount = deck.findSceneComponents(scene, "via.render.Mesh")
  pass.queue, pass.meshIndex = {}, 0
  if meshList then
    for meshIndex = 0, meshCount - 1 do
      local isReadable, component = pcall(function() return meshList:get_element(meshIndex) end)
      if isReadable and component then pass.queue[#pass.queue + 1] = component end
    end
  end
  pass.phase = "mesh"
end

state.requestMeshPass = function()
  if state.pass.phase == "idle" then state.startMeshPass() end
end

state.startSceneScan = function()
  local pass = state.pass
  local scene = deck.readCurrentScene()
  if not scene then return false end

  state.restoreHidden(nil)
  pass.entries, pass.known = {}, {}
  state.foliage = {}
  culledNames = {}

  deck.render.scanScene(scene)

  local foliageList, foliageCount = deck.findSceneComponents(scene, "via.landscape.Foliage")
  if foliageList then
    pass.foliageQueue, pass.foliageIndex = {}, 0
    for foliageIndex = 0, foliageCount - 1 do
      local isReadable, component = pcall(function() return foliageList:get_element(foliageIndex) end)
      if isReadable and component then pass.foliageQueue[#pass.foliageQueue + 1] = component end
    end
    pass.phase = "foliage"

    return true
  end

  state.startMeshPass()

  return true
end

local function restoreScene()
  pcall(state.restoreHidden)

  for _, foliage in ipairs(state.foliage) do
    pcall(function()
      for flag, original in pairs(foliage.original) do
        foliage.component:call("set_" .. flag, original)
      end
      foliage.component:call("set_DrawDefault", foliage.drawDefault)
      foliage.component:call("set_AllowDensityCulling", false)
    end)
  end
  state.foliage = {}

end

local function refreshMeshCulling()
  pcall(state.restoreHidden)
  state.culledMeshes = {}
  culledNames = {}
  local pass = state.pass
  if pass.phase ~= "idle" or #pass.entries == 0 then
    state.requestMeshPass()

    return
  end

  if settings.CullEnabled and settings.CullAmount > 0 and DensityCulling then
    local eligibleEntries = {}
    for _, entry in ipairs(pass.entries) do
      if not entry.isCreature then eligibleEntries[#eligibleEntries + 1] = entry end
    end
    for _, entry in ipairs(DensityCulling.selectHidden(eligibleEntries, settings.CullAmount)) do
      state.hideMesh(entry.component)
      noteCulledName(entry.name, entry, entry.component)
    end
    writeCulledNames()
  end
end

re.on_frame(function()
  if not deck then return end

  local pass = state.pass
  if pass.phase == "foliage" then
    state.processFoliageChunk()
  elseif pass.phase == "mesh" then
    pcall(state.processMeshChunk)
  end
end)



local Culling = {}

function Culling.init(context)
  deck = context
  settings = context.settings
  local hasModule, module = pcall(require, "DensityCulling")
  DensityCulling = hasModule and module or nil
end

function Culling.consumeScanRequest()
  if not state.isScanPending then return end

  local isStarted, didStart = pcall(state.startSceneScan)
  state.isScanPending = not (isStarted and didStart == true)
end

function Culling.requestScan()
  state.isScanPending = true
end

function Culling.requestRescan()
  restoreScene()
  state.isScanPending = true
end

Culling.refreshDensity = refreshMeshCulling
Culling.hiddenCount = function() return #state.culledMeshes end

function Culling.reset()
  state.pass.phase = "idle"
  state.isScanPending = true
  pcall(state.restoreHidden)
  pcall(restoreScene)
end

return Culling
