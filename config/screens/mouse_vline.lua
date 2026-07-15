-- File: config/screens/mouse_vline.lua
-- A vertical line at the mouse position (spanning the full screen height),
-- which follows the mouse as it moves.

local M = {}

-- How long the line stays visible (seconds). 0 or nil means it stays on
-- until the hotkey is pressed again.
local MOUSE_VLINE_DURATION = 0

-- Line style
local MOUSE_VLINE_STYLE = {
  color = { red = 1, green = 0.25, blue = 0.25, alpha = 0.85 },
  width = 2,
}

-- Refresh interval while following the mouse (seconds): 0.03 ~= 33ms (~30Hz)
local MOUSE_VLINE_FOLLOW_INTERVAL = 0.03

local mouseVLine = {
  drawing = nil,
  timer = nil,
  followTimer = nil,
  lastX = nil,
  lastScreenId = nil,
}

local function clearMouseVLine()
  if mouseVLine.followTimer then
    mouseVLine.followTimer:stop()
    mouseVLine.followTimer = nil
  end
  if mouseVLine.timer then
    mouseVLine.timer:stop()
    mouseVLine.timer = nil
  end
  if mouseVLine.drawing then
    mouseVLine.drawing:delete()
    mouseVLine.drawing = nil
  end
  mouseVLine.lastX = nil
  mouseVLine.lastScreenId = nil
end

local function applyCommonSettings(d)
  d:setFill(true)
  d:setStroke(false)
  d:setFillColor(MOUSE_VLINE_STYLE.color)

  -- Be tolerant of differences across Hammerspoon versions:
  -- level / behavior APIs may vary.
  pcall(function()
    if hs.drawing and hs.drawing.windowLevels and hs.drawing.windowLevels.overlay then
      d:setLevel(hs.drawing.windowLevels.overlay)
    end
  end)
  pcall(function()
    if d.setBehaviorByLabels then
      d:setBehaviorByLabels({ "canJoinAllSpaces", "ignoresMouseEvents" })
    elseif hs.drawing and hs.drawing.windowBehaviors then
      local behaviors = 0
      if hs.drawing.windowBehaviors.canJoinAllSpaces then
        behaviors = behaviors + hs.drawing.windowBehaviors.canJoinAllSpaces
      end
      if hs.drawing.windowBehaviors.ignoresMouseEvents then
        behaviors = behaviors + hs.drawing.windowBehaviors.ignoresMouseEvents
      end
      if behaviors ~= 0 and d.setBehavior then
        d:setBehavior(behaviors)
      end
    end
  end)
end

local function computeRect()
  local pos = hs.mouse.getAbsolutePosition()
  local screen = hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
  if not screen then return nil, nil end

  local f = screen:fullFrame()
  local w = math.max(1, tonumber(MOUSE_VLINE_STYLE.width) or 2)
  local x = pos.x

  local rect = {
    x = x - (w / 2),
    y = f.y,
    w = w,
    h = f.h,
  }
  return rect, screen
end

local function ensureBar()
  if mouseVLine.drawing then
    return mouseVLine.drawing
  end

  local rect = computeRect()
  if not rect then return nil end

  local bar = hs.drawing.rectangle(rect)
  applyCommonSettings(bar)
  bar:show()
  mouseVLine.drawing = bar
  return bar
end

local function updateBar()
  local rect, screen = computeRect()
  if not rect or not screen then return end

  local sid = (screen.id and screen:id()) or tostring(screen)
  local x = rect.x

  if mouseVLine.lastX and mouseVLine.lastScreenId
    and math.abs(mouseVLine.lastX - x) < 0.5
    and mouseVLine.lastScreenId == sid
  then
    return
  end

  local bar = ensureBar()
  if not bar then return end
  bar:setFrame(rect)

  mouseVLine.lastX = x
  mouseVLine.lastScreenId = sid
end

local function startFollow()
  clearMouseVLine()
  ensureBar()
  updateBar()

  mouseVLine.followTimer = hs.timer.doEvery(MOUSE_VLINE_FOLLOW_INTERVAL, updateBar)

  if MOUSE_VLINE_DURATION and MOUSE_VLINE_DURATION > 0 then
    mouseVLine.timer = hs.timer.doAfter(MOUSE_VLINE_DURATION, clearMouseVLine)
  end
end

function M.toggle()
  if mouseVLine.drawing or mouseVLine.followTimer then
    clearMouseVLine()
    return
  end
  startFollow()
end

function M.bindHotkeys()
  hs.hotkey.bind({ "cmd", "alt", "ctrl" }, "V", M.toggle)
end

-- Uniform entry point used by init.lua's module loader.
M.start = M.bindHotkeys

return M
