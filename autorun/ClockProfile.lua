-- Writes the clock mode for the current map. clock-profile.sh on the Deck applies it.
local MODE_FILE_PATH = "ClockMode.txt"
local CHECK_INTERVAL_SECONDS = 2

local MODE_BY_STAGE = {
  ST101 = "gpu",  -- Windward Plains
  ST102 = "gpu",  -- Scarlet Forest
  ST103 = "auto", -- Oilwell Basin
  ST104 = "auto", -- Iceshard Cliffs
  ST105 = "auto", -- Ruins of Wyveria
  ST401 = "gpu",  -- Wounded Hollow
}

local stageNames = {}
local stageType = sdk.find_type_definition("app.FieldDef.STAGE")
local stageFields = stageType and stageType:get_fields() or {}
for _, field in ipairs(stageFields) do
  if field:is_static() then
    stageNames[field:get_data(nil)] = field:get_name()
  end
end

local lastCheckTimestampSeconds = -CHECK_INTERVAL_SECONDS
local lastModeLine = nil

local function readStageName()
  local environment = sdk.get_managed_singleton("app.EnvironmentManager")
  if not environment then return nil end

  local stage = environment:get_field("_CurrentStage")

  return stageNames[stage] or tostring(stage)
end

local function writeClockMode(modeLine)
  local file = io.open(MODE_FILE_PATH, "w")
  if not file then return end

  file:write(modeLine, "\n")
  file:close()
  lastModeLine = modeLine
end

re.on_frame(function()
  local timestampSeconds = os.time()
  local secondsSinceCheck = timestampSeconds - lastCheckTimestampSeconds
  if secondsSinceCheck < CHECK_INTERVAL_SECONDS then return end

  lastCheckTimestampSeconds = timestampSeconds
  local isReadable, stageName = pcall(readStageName)
  if not isReadable or not stageName then return end

  local modeLine = (MODE_BY_STAGE[stageName] or "auto") .. " " .. stageName
  if modeLine ~= lastModeLine then writeClockMode(modeLine) end
end)

re.on_script_reset(function()
  writeClockMode("auto reset")
end)
