package.path = "./autorun/?.lua;" .. package.path

local OverlayLayout = require("OverlayLayout")

local deckLayout = OverlayLayout.calculate(1280, 800)
assert(deckLayout.pictureWidthPixels == 1280)
assert(deckLayout.pictureHeightPixels == 720)
assert(deckLayout.rightEdgePixels == 1240)
assert(deckLayout.topYPixels == 738)
assert(deckLayout.fontHeightPixels == 14)
assert(deckLayout.shadowOffsetPixels == 1)

local fullHdLayout = OverlayLayout.calculate(1920, 1080)
assert(fullHdLayout.pictureWidthPixels == 1920)
assert(fullHdLayout.pictureHeightPixels == 1080)
assert(fullHdLayout.rightEdgePixels == 1860)
assert(fullHdLayout.topYPixels == 1047)
assert(fullHdLayout.fontHeightPixels == 21)
assert(fullHdLayout.shadowOffsetPixels == 2)

local ultrawideLayout = OverlayLayout.calculate(2560, 1080)
assert(ultrawideLayout.pictureWidthPixels == 1920)
assert(ultrawideLayout.pictureHeightPixels == 1080)
assert(ultrawideLayout.rightEdgePixels == 2180)
assert(ultrawideLayout.topYPixels == 1047)

print("overlay layout ok")
