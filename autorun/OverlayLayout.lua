-- Places the render-resolution overlay inside the 16:9 picture for any output size.
local OverlayLayout = {}

local REFERENCE_PICTURE_WIDTH_PIXELS = 1280
local REFERENCE_PICTURE_HEIGHT_PIXELS = 720
local RIGHT_MARGIN_AT_REFERENCE_PIXELS = 40
local BOTTOM_MARGIN_AT_REFERENCE_PIXELS = 22
local FONT_SIZE_AT_REFERENCE_PIXELS = 14
local MINIMUM_FONT_SIZE_PIXELS = 10

function OverlayLayout.calculate(widthPixels, heightPixels)
  local pictureWidthPixels = math.min(widthPixels, heightPixels * 16 / 9)
  local pictureHeightPixels = pictureWidthPixels * 9 / 16
  local pictureLeftPixels = (widthPixels - pictureWidthPixels) / 2
  local pictureTopPixels = (heightPixels - pictureHeightPixels) / 2
  local widthScale = pictureWidthPixels / REFERENCE_PICTURE_WIDTH_PIXELS
  local heightScale = pictureHeightPixels / REFERENCE_PICTURE_HEIGHT_PIXELS
  local fontHeightPixels = math.max(MINIMUM_FONT_SIZE_PIXELS,
    math.floor(FONT_SIZE_AT_REFERENCE_PIXELS * heightScale + 0.5))

  return {
    pictureWidthPixels = pictureWidthPixels,
    pictureHeightPixels = pictureHeightPixels,
    rightEdgePixels = pictureLeftPixels + pictureWidthPixels
      - math.floor(RIGHT_MARGIN_AT_REFERENCE_PIXELS * widthScale + 0.5),
    topYPixels = math.floor(pictureTopPixels + pictureHeightPixels
      - BOTTOM_MARGIN_AT_REFERENCE_PIXELS * heightScale + 0.5),
    fontHeightPixels = fontHeightPixels,
    shadowOffsetPixels = math.max(1, math.floor(fontHeightPixels / FONT_SIZE_AT_REFERENCE_PIXELS + 0.5)),
  }
end

return OverlayLayout
