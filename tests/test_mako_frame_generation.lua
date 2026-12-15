package.path = "./autorun/?.lua;" .. package.path

local MakoFrameGeneration = require("MakoFrameGeneration")

local sample = [=[
version = 2

[[profile]]
name = "Other Game"
active_in = ["OtherGame.exe"]
frame_generation_enabled = true

[[profile]]
name = "Monster Hunter Wilds"
active_in = ["MonsterHunterWilds.exe"]
frame_generation_enabled = true
multiplier = 2
]=]

assert(MakoFrameGeneration.readEnabled(sample) == true)
local disabled_content = MakoFrameGeneration.setEnabled(sample, false)
assert(disabled_content)
assert(disabled_content:find("OtherGame.exe", 1, true))
assert(disabled_content:find("frame_generation_enabled = false", 1, true))
assert(MakoFrameGeneration.readEnabled(disabled_content) == false)
assert(MakoFrameGeneration.setEnabled("version = 2\n", true) == nil)
assert(MakoFrameGeneration.readEnabled("version = 2\n") == nil)

print("mako frame generation ok")
