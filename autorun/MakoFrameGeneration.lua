-- Pure helpers for reading and changing MAKO's Monster Hunter Wilds profile.
local MakoFrameGeneration = {}

local function findWildsProfile(content)
  local profileStart = 1
  while true do
    local startIndex = content:find("%[%[profile%]%]", profileStart)
    if not startIndex then return nil end

    local nextIndex = content:find("%[%[profile%]%]", startIndex + 1) or (#content + 1)
    local profile = content:sub(startIndex, nextIndex - 1)
    if profile:find("MonsterHunterWilds.exe", 1, true) then return profile, startIndex, nextIndex end

    profileStart = nextIndex
  end
end

function MakoFrameGeneration.readEnabled(content)
  local profile = findWildsProfile(content)
  if not profile then return nil end

  local value = profile:match("frame_generation_enabled%s*=%s*(%a+)")
  if value == "true" then return true end
  if value == "false" then return false end

  return nil
end

function MakoFrameGeneration.setEnabled(content, enabled)
  local profile, startIndex, nextIndex = findWildsProfile(content)
  if not profile then return nil end

  local value = enabled and "true" or "false"
  local updated, count = profile:gsub("frame_generation_enabled%s*=%s*%a+",
    "frame_generation_enabled = " .. value, 1)
  if count == 0 then return nil end

  return content:sub(1, startIndex - 1) .. updated .. content:sub(nextIndex)
end

return MakoFrameGeneration
