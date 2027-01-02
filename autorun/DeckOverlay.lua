-- Render resolution overlay, drawn through REFramework D2D with the shared layout module.
local deck
local hasOverlayLayout, OverlayLayout = pcall(require, "OverlayLayout")
OverlayLayout = hasOverlayLayout and OverlayLayout or nil

local OVERLAY_FONT_FAMILIES = { "Noto Sans Medium", "Segoe UI" }
local OVERLAY_TEXT_COLOR = 0xF2FFFFFF
local OVERLAY_SHADOW_COLOR = 0xB3000000
local OVERLAY_CHARACTER_WIDTH_RATIO = 0.55
-- The game's HUD text carries a dark outline, which a single offset copy does not read as.
local OVERLAY_SHADOW_OFFSETS_PIXELS = {
  { -1, -1 }, { 0, -1 }, { 1, -1 },
  { -1, 0 },             { 1, 0 },
  { -1, 1 },  { 0, 1 },  { 1, 1 },
}

local overlay = {
  fonts = {},
  renderer = sdk.get_native_singleton("via.render.Renderer"),
  rendererType = sdk.find_type_definition("via.render.Renderer"),
}

local function readOutputSizePixels()
  if not overlay.renderer then return nil, nil end

  local isReadable, resolution = pcall(sdk.call_native_func, overlay.renderer, overlay.rendererType, "get_NormalWindowResolution")
  if not isReadable or not resolution then return nil, nil end

  local widthPixels = tonumber(resolution.x)
  local heightPixels = tonumber(resolution.y)
  if not widthPixels or not heightPixels then return nil, nil end

  return widthPixels, heightPixels
end

local function findOverlayFont(fontHeightPixels)
  local font = overlay.fonts[fontHeightPixels]
  if font then return font end

  for _, fontFamily in ipairs(OVERLAY_FONT_FAMILIES) do
    local isFontLoaded, loadedFont = pcall(d2d.Font.new, fontFamily, fontHeightPixels, false, false)
    if isFontLoaded and loadedFont then
      overlay.fonts[fontHeightPixels] = loadedFont

      return loadedFont
    end
  end

  return nil
end

local function drawRenderResolution()
  if not deck.settings.ShowRenderResolution or not OverlayLayout then return end

  local level = deck.resolution.readLevel()
  local scale = level and deck.resolution.scaleByLevel[level]
  local label = level and deck.resolution.labelByLevel[level]
  local outputWidthPixels, outputHeightPixels = readOutputSizePixels()
  local canDraw = scale and label and outputWidthPixels and outputHeightPixels
  if not canDraw then return end

  local layout = OverlayLayout.calculate(outputWidthPixels, outputHeightPixels)
  local renderWidthPixels = math.floor(layout.pictureWidthPixels * scale + 0.5)
  local renderHeightPixels = math.floor(layout.pictureHeightPixels * scale + 0.5)
  local text = string.format("%s  %d×%d  %d%%", label, renderWidthPixels, renderHeightPixels, math.floor(scale * 100 + 0.5))

  local font = findOverlayFont(layout.fontHeightPixels)
  if not font then return end

  local isMeasured, textWidthPixels = pcall(function() return font:measure(text) end)
  if not isMeasured or not textWidthPixels then
    textWidthPixels = (utf8.len(text) or #text) * layout.fontHeightPixels * OVERLAY_CHARACTER_WIDTH_RATIO
  end

  local xPixels = math.floor(layout.rightEdgePixels - textWidthPixels)
  local shadowOffsetPixels = layout.shadowOffsetPixels

  for _, offset in ipairs(OVERLAY_SHADOW_OFFSETS_PIXELS) do
    d2d.text(font, text, xPixels + offset[1] * shadowOffsetPixels,
      layout.topYPixels + offset[2] * shadowOffsetPixels, OVERLAY_SHADOW_COLOR)
  end

  d2d.text(font, text, xPixels, layout.topYPixels, OVERLAY_TEXT_COLOR)
end



local Overlay = {}

function Overlay.init(context)
  deck = context
  if d2d and d2d.register then
    d2d.register(function() end, drawRenderResolution)
  end
end

return Overlay
