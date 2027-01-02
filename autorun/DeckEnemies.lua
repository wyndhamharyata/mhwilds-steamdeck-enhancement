-- Enemy and wildlife population rules plus distant animation decimation, all on the enemy update hook.
local deck
local settings

local EFFECT_SPAWN_RATIO = 0.465
local FAR_DISTANCE_METERS = 100
local FAR_UPDATE_INTERVAL_FRAMES = 8
local ANIMATION_MID_DISTANCE_METERS = 60
local ANIMATION_MID_UPDATE_INTERVAL_FRAMES = 3

-- Wildlife and distant enemies share one enemy-update hook.
local enemyManager, missionManager
local enemyFrameCount, lastStageType = 0, nil
local decidedEnemies, enemyInfo = {}, {}
local lastLargeQuestTargetFrame = nil
local isQuestActive = false
local NEARBY_ENEMY_HIDE_DISTANCE_METERS = 100
local OUTSIDE_QUEST_KEEP_PERCENT = 75
local WILDLIFE_PROTECTION_MIN_ID = 57
local WILDLIFE_PROTECTION_MAX_ID = 77
-- Small monsters that can damage large monsters or have a large monster counterpart.
local protectedNearbySmallMonsterCount = 3
local largeMonsterCapableSmallMonsterIds = {
  [35] = true, -- Vespoid
  [36] = true, -- Conga
  [37] = true, -- Blango
  [43] = true, -- Bulaqchi
  [44] = true, -- Talioth
  [45] = true, -- Baunos
  [47] = true, -- Piragill
  [49] = true, -- Kranodath
  [50] = true, -- Comaqchi
  [52] = true, -- Rafma
  [54] = true, -- Nerscylla Hatchling
}
local currentStageIndex = nil

local function readCurrentStageIndex()
  local environmentManager = sdk.get_managed_singleton("app.EnvironmentManager")
  if not environmentManager then return nil end

  local isReadable, stageIndex = pcall(function() return environmentManager:get_field("_CurrentStage") end)

  return isReadable and stageIndex or nil
end

local function advanceAccumulator(accumulator, percent)
  local updatedAccumulator = accumulator + percent
  if updatedAccumulator >= 100 then return updatedAccumulator - 100, true end

  return updatedAccumulator, false
end

local smallMonsterAccumulator, wildlifeAccumulator = 0, 0

local function shouldKeepSmallMonster()
  local shouldKeep
  smallMonsterAccumulator, shouldKeep = advanceAccumulator(smallMonsterAccumulator, OUTSIDE_QUEST_KEEP_PERCENT)

  return shouldKeep
end

local function shouldKeepWildlife()
  local shouldKeep
  wildlifeAccumulator, shouldKeep = advanceAccumulator(wildlifeAccumulator, OUTSIDE_QUEST_KEEP_PERCENT)

  return shouldKeep
end

local function isProtectedWildlife(identifier)
  return identifier ~= nil and identifier >= WILDLIFE_PROTECTION_MIN_ID and identifier <= WILDLIFE_PROTECTION_MAX_ID
end

local function readEnemyContext(args)
  local character = sdk.to_managed_object(args[2])
  local context = character and character:get_field("_Context")
  local enemy = context and context:get_field("_Em")

  return character, context, enemy
end

local function isQuestTarget(enemy)
  local browser = enemy:get_Browser()
  local key = browser and browser:get_ThisTargetAccessKey()

  return key ~= nil and missionManager:isQuestTarget(key)
end

local function resetEnemyDecisions(stageType, stageIndex)
  decidedEnemies, enemyInfo = {}, {}
  smallMonsterAccumulator, wildlifeAccumulator = 0, 0
  lastLargeQuestTargetFrame = nil
  lastStageType = stageType
  currentStageIndex = stageIndex
end

local function thinEnemyOutsideQuest(enemy, context)
  if isQuestActive then return end
  if isQuestTarget(enemy) then return end

  local identifier = enemy:get_EmID()
  if enemy:get_IsZako() then
    if identifier == 38 then return end
    if not shouldKeepSmallMonster() then enemyManager:requestRemove(context, 0, true) end

    return
  end

  if enemy:get_IsAnimal() then
    if isProtectedWildlife(identifier) then return end
    if not shouldKeepWildlife() then enemyManager:requestRemove(context, 0, true) end
  end
end

local function trackEnemy(enemy, character, context, address)
  local info = enemyInfo[address]
  if info then return info end

  local isSmallMonster = enemy:get_IsZako()
  local isWildlife = enemy:get_IsAnimal()
  local isLargeMonster = not isSmallMonster and not isWildlife
  info = {
    checkedAtFrameCount = -1000,
    updateIntervalFrames = 1,
    character = character,
    context = context,
    enemy = enemy,
    identifier = enemy:get_EmID(),
    isSmallMonster = isSmallMonster,
    isWildlife = isWildlife,
    isLargeMonster = isLargeMonster,
  }
  enemyInfo[address] = info

  return info
end

local stageCheckedAtFrameCount = -1

local function readCharacterPosition(character)
  return character:call("get_GameObject"):call("get_Transform"):call("get_Position")
end

local function updateEnemyDistance(info)
  if enemyFrameCount - info.checkedAtFrameCount < 30 then return end

  info.checkedAtFrameCount = enemyFrameCount
  info.updateIntervalFrames = 1

  local isChecked, isQuestTargetEnemy = pcall(isQuestTarget, info.enemy)
  local isTrackedQuestTarget = isChecked and isQuestTargetEnemy == true
  info.isQuestTarget = isTrackedQuestTarget
  if isTrackedQuestTarget then return end

  local isReadable, position = pcall(readCharacterPosition, info.character)
  if not isReadable or not position or not deck.player.x then return end

  info.distanceSquared = (position.x - deck.player.x)^2 + (position.y - deck.player.y)^2
    + (position.z - deck.player.z)^2
  if not settings.DistantAnimationDecimation then return end

  if info.distanceSquared > FAR_DISTANCE_METERS^2 then
    info.updateIntervalFrames = FAR_UPDATE_INTERVAL_FRAMES
  elseif info.distanceSquared > ANIMATION_MID_DISTANCE_METERS^2 then
    info.updateIntervalFrames = ANIMATION_MID_UPDATE_INTERVAL_FRAMES
  end
end

local function findEnemyInfo(address, args)
  local character, context, enemy = readEnemyContext(args)
  if not enemy then return nil end

  if not decidedEnemies[address] then
    decidedEnemies[address] = true
    thinEnemyOutsideQuest(enemy, context)
  end

  return trackEnemy(enemy, character, context, address)
end

local function refreshStageDecisions()
  if enemyFrameCount - stageCheckedAtFrameCount < 30 then return end

  stageCheckedAtFrameCount = enemyFrameCount
  local stageType = missionManager:getActiveStageType()
  local stageIndex = readCurrentStageIndex()
  if stageType ~= lastStageType or stageIndex ~= currentStageIndex then
    resetEnemyDecisions(stageType, stageIndex)
  end
end

local function readIsQuestActive()
  if not missionManager then return false end
  local isActiveOk, isActive = pcall(function() return missionManager:call("get_IsActiveQuest") end)
  local isPlayingOk, isPlaying = pcall(function() return missionManager:call("get_IsPlayingQuest") end)

  return (isActiveOk and isActive == true) or (isPlayingOk and isPlaying == true)
end

enforceProtectedSmallMonsterCount = function()
  if not enemyManager or not deck.player.x then return end

  for identifier in pairs(largeMonsterCapableSmallMonsterIds) do
    local isFound, enemyList = pcall(function() return enemyManager:call("findEnemyList_EmID", identifier) end)
    if isFound and enemyList then
      local entries = {}
      for enemyIndex = 0, enemyList:get_size() - 1 do
        pcall(function()
          local manageInfo = enemyList:get_element(enemyIndex)
          if manageInfo:call("get_CharacterValid") ~= true then return end

          local holder = manageInfo:call("get_Context")
          if not holder then return end

          local enemy = holder:call("get_Em")
          if not enemy or isQuestTarget(enemy) then return end

          local position = manageInfo:call("get_Pos")
          if not position then return end

          local distanceSquared = (position.x - deck.player.x)^2 + (position.y - deck.player.y)^2
            + (position.z - deck.player.z)^2
          if distanceSquared > NEARBY_ENEMY_HIDE_DISTANCE_METERS^2 then return end

          local uniqueIndex = 0
          pcall(function()
            uniqueIndex = manageInfo:call("get_Browser"):call("get_UniqueIndex") or 0
          end)
          entries[#entries + 1] = {
            holder = holder,
            distanceSquared = distanceSquared,
            uniqueIndex = uniqueIndex,
          }
        end)
      end
      local protectedCount = protectedNearbySmallMonsterCount
      if #entries > protectedCount then
        table.sort(entries, function(first, second)
          if first.distanceSquared ~= second.distanceSquared then
            return first.distanceSquared < second.distanceSquared
          end

          return first.uniqueIndex < second.uniqueIndex
        end)
        for entryIndex = protectedCount + 1, #entries do
          pcall(function()
            enemyManager:call("requestRemove", entries[entryIndex].holder, 0, true)
          end)
        end
      end
    end
  end
end

enemyRulesFrameCount = 0
re.on_frame(function()
  enemyRulesFrameCount = enemyRulesFrameCount + 1
  if enemyRulesFrameCount % 30 ~= 1 then return end

  if enemyManager and missionManager then
    isQuestActive = readIsQuestActive()
    local hasLargeQuestTarget = lastLargeQuestTargetFrame ~= nil
      and enemyFrameCount - lastLargeQuestTargetFrame <= 120
    if isQuestActive and hasLargeQuestTarget then
      pcall(enforceProtectedSmallMonsterCount)
    end
  end
end)

sdk.hook(sdk.find_type_definition("app.EnemyCharacter"):get_method("update()"), function(args)
  if not deck then return end

  if not deck.player.x or not enemyManager or not missionManager then return end

  refreshStageDecisions()

  -- Known enemies only refresh their distance every 30 frames, then leave.
  local address = sdk.to_int64(args[2])
  local known = enemyInfo[address] or findEnemyInfo(address, args)
  if not known then return end
  local enemy = known.enemy

  updateEnemyDistance(known)
  if known.isLargeMonster and known.isQuestTarget == true then
    lastLargeQuestTargetFrame = enemyFrameCount
  end

  local hasLargeQuestTarget = lastLargeQuestTargetFrame ~= nil
    and enemyFrameCount - lastLargeQuestTargetFrame <= 120
  local isNearbyEnemy = known.distanceSquared ~= nil
    and known.distanceSquared <= NEARBY_ENEMY_HIDE_DISTANCE_METERS^2
  local isProtectedSmallMonster = known.isSmallMonster
    and largeMonsterCapableSmallMonsterIds[known.identifier] == true
  local isProtectedWildlifeEnemy = known.isWildlife and isProtectedWildlife(known.identifier)
  local canCullNearby = (known.isSmallMonster and not isProtectedSmallMonster)
    or (known.isWildlife and not isProtectedWildlifeEnemy)
  if isQuestActive and hasLargeQuestTarget and canCullNearby and isNearbyEnemy then
    local hasRecentRemoveRequest = known.removeRequestedAtFrame ~= nil
      and enemyFrameCount - known.removeRequestedAtFrame < 30
    if not hasRecentRemoveRequest then
      local isChecked, isTargetEnemy = pcall(isQuestTarget, enemy)
      local canRemoveEnemy = not (isChecked and isTargetEnemy)
      if canRemoveEnemy then
        known.removeRequestedAtFrame = enemyFrameCount
        pcall(function() enemyManager:requestRemove(known.context, 0, true) end)
      end
    end
  end

  if known.updateIntervalFrames == 1 then return end

  local updatePhase = (enemyFrameCount + address // 16) % known.updateIntervalFrames
  if updatePhase ~= 0 then return sdk.PreHookResult.SKIP_ORIGINAL end
end, function(retval) return retval end)

local function thinEffectPlayer(item)
  local quality = item:call("get_QualitySettings")
  if not quality then return end

  quality:call("set_SpawnVolumeRatio", quality:call("get_SpawnVolumeRatio") * EFFECT_SPAWN_RATIO)
end

local function thinEffects(effectContainer)
  if not effectContainer then return end

  local isReadable, players = pcall(function() return effectContainer:call("getAllPlayers") end)
  if not isReadable or not players then return end

  local isFound, items = pcall(function() return players:get_field("_items") end)
  if not isFound or not items then return end

  local hasSize, itemCount = pcall(function() return items:get_size() end)
  if not hasSize or not itemCount then return end

  for itemIndex = 0, itemCount - 1 do
    local hasItem, item = pcall(function() return items:get_element(itemIndex) end)
    if hasItem and item then
      pcall(thinEffectPlayer, item)
    end
  end
end

pcall(sdk.hook, sdk.find_type_definition("app.EPVExpertFootLandingCustom"):get_method("playEffect"),
  function() return sdk.PreHookResult.SKIP_ORIGINAL end)
pcall(sdk.hook, sdk.find_type_definition("via.effect.script.EPVStandard"):get_method("requestEffect"),
  nil, function(retval)
    thinEffects(sdk.to_managed_object(retval))

    return retval
  end)


local Enemies = {}

function Enemies.init(context)
  deck = context
  settings = context.settings
  enemyManager = sdk.get_managed_singleton("app.EnemyManager")
  missionManager = sdk.get_managed_singleton("app.MissionManager")
end

function Enemies.resetDecisions()
  enemyManager = enemyManager or sdk.get_managed_singleton("app.EnemyManager")
  missionManager = missionManager or sdk.get_managed_singleton("app.MissionManager")
  decidedEnemies, enemyInfo = {}, {}
  smallMonsterAccumulator, wildlifeAccumulator = 0, 0
  lastLargeQuestTargetFrame = nil
  isQuestActive = false
  lastStageType = nil
  currentStageIndex = readCurrentStageIndex()
end

function Enemies.drawSettings()
  local hasChanged, isDecimationEnabled = imgui.checkbox("Distant animation decimation", settings.DistantAnimationDecimation)
  settings.DistantAnimationDecimation = isDecimationEnabled
  if hasChanged then deck.saveSettings() end
end

return Enemies
