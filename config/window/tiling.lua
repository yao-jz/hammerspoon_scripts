-- File: config/window/tiling.lua
-- Move/resize the currently focused window with a hotkey chord.
--
-- Chord: LEFT Control + LEFT Option + <key>
--   Left / Right          -> left / right half of the screen
--   Up / Down             -> top / bottom half of the screen
--   D / F / G             -> left / middle / right third of the screen
--   U / I / J / K         -> upper-left / upper-right / lower-left / lower-right
--                            quarter of the screen
--   Return (Enter)        -> maximize to fill the screen
--   Delete (Backspace)    -> return the window to its last un-structured
--                            position (where the user left it before tiling)
--
-- Only the focused (topmost) window is ever touched; other windows are left
-- alone. Like config/hotkeys/apps.lua, this uses an hs.eventtap so it can
-- require the LEFT modifier keys specifically (the normal hotkey API cannot
-- tell left and right modifiers apart).

local M = {}

----------------------------------------------------------------------
-- Device-dependent modifier flag masks (Apple NX_DEVICE*KEYMASK constants),
-- used to require the *left* Control and *left* Option keys specifically.
----------------------------------------------------------------------

local LEFT_CTRL_MASK = 0x1    -- NX_DEVICELCTLKEYMASK
local LEFT_OPTION_MASK = 0x20 -- NX_DEVICELALTKEYMASK

----------------------------------------------------------------------
-- Per-window frame tracking (keyed by window id) so Backspace can return the
-- window to the last *un-structured* position -- i.e. where the user left it
-- before our script tiled it.
--   baselineFrame[id]: the window's frame just before we first tiled it. This
--     is what Backspace restores to.
--   scriptedFrame[id]: the exact frame we last applied via this script, used to
--     detect whether the window is still where we put it, or the user has moved
--     it manually since (in which case the baseline is refreshed).
----------------------------------------------------------------------

local baselineFrame = {}
local scriptedFrame = {}

local keyTap = nil

-- keyCode -> action(). Populated in M.bind().
local bindings = {}

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------

-- Test a single-bit mask without Lua bitwise operators (version-agnostic).
local function hasBit(value, mask)
  if not value or not mask or mask == 0 then return false end
  return math.floor(value / mask) % 2 == 1
end

-- True only when BOTH left Control and left Option are physically held.
local function isLeftCtrlOptionChord(event)
  local raw = event:getRawEventData()
  local cgFlags = raw and raw.CGEventData and raw.CGEventData.flags
  return hasBit(cgFlags, LEFT_CTRL_MASK) and hasBit(cgFlags, LEFT_OPTION_MASK)
end

-- Compare two frames with a small tolerance (setFrame results can be off by a
-- pixel, and apps may clamp to a minimum size).
local function framesEqual(a, b)
  if not a or not b then return false end
  local function close(x, y) return math.abs((x or 0) - (y or 0)) <= 2 end
  return close(a.x, b.x) and close(a.y, b.y) and close(a.w, b.w) and close(a.h, b.h)
end

-- Move/resize a window reliably, even for Chromium/Electron apps (Cursor,
-- VS Code, Chrome, Slack, ...). Those apps expose the AXEnhancedUserInterface
-- accessibility attribute, and while it is enabled macOS ignores or mangles
-- programmatic setFrame calls. We turn it off around the move, then restore it.
local function setFrameRobust(win, rect)
  local app = win:application()
  local axApp = nil
  pcall(function()
    axApp = app and hs.axuielement and hs.axuielement.applicationElement(app)
  end)

  local enhanced = nil
  if axApp then
    pcall(function()
      enhanced = axApp:attributeValue("AXEnhancedUserInterface")
      if enhanced then
        axApp:setAttributeValue("AXEnhancedUserInterface", false)
      end
    end)
  end

  win:setFrame(rect, 0)

  if axApp and enhanced then
    pcall(function()
      axApp:setAttributeValue("AXEnhancedUserInterface", true)
    end)
  end
end

-- Apply a frame computed from the focused window's screen usable area.
-- `computeFn(screenFrame)` returns the target rect.
local function place(computeFn)
  local win = hs.window.focusedWindow()
  if not win then return end
  local screen = win:screen()
  if not screen then return end
  local id = win:id()

  -- Capture the "un-structured" baseline: if the window is NOT currently in the
  -- frame we last set, the user has moved/resized it themselves, so remember
  -- this as the position Backspace should return to.
  local current = win:frame()
  if id and not framesEqual(current, scriptedFrame[id]) then
    baselineFrame[id] = current
  end

  local sf = screen:frame() -- usable area (excludes menu bar / dock)
  setFrameRobust(win, computeFn(sf))

  -- Record what we actually ended up at, to compare against next time.
  if id then scriptedFrame[id] = win:frame() end
end

-- Return the window to the last un-structured position (before our tiling).
local function undo()
  local win = hs.window.focusedWindow()
  if not win then return end
  local id = win:id()
  local baseline = id and baselineFrame[id]
  if not baseline then return end

  setFrameRobust(win, baseline)

  -- The window is now back at the baseline; treat that as the current scripted
  -- position so a subsequent tiling keeps this same baseline.
  if id then scriptedFrame[id] = win:frame() end
end

----------------------------------------------------------------------
-- Frame geometry (all derived from the screen's usable frame `f`)
----------------------------------------------------------------------

local layouts = {
  leftHalf   = function(f) return { x = f.x, y = f.y, w = f.w / 2, h = f.h } end,
  rightHalf  = function(f) return { x = f.x + f.w / 2, y = f.y, w = f.w / 2, h = f.h } end,
  topHalf    = function(f) return { x = f.x, y = f.y, w = f.w, h = f.h / 2 } end,
  bottomHalf = function(f) return { x = f.x, y = f.y + f.h / 2, w = f.w, h = f.h / 2 } end,
  leftThird  = function(f) return { x = f.x, y = f.y, w = f.w / 3, h = f.h } end,
  midThird   = function(f) return { x = f.x + f.w / 3, y = f.y, w = f.w / 3, h = f.h } end,
  rightThird = function(f) return { x = f.x + 2 * f.w / 3, y = f.y, w = f.w / 3, h = f.h } end,
  maximize   = function(f) return { x = f.x, y = f.y, w = f.w, h = f.h } end,
  topLeft     = function(f) return { x = f.x, y = f.y, w = f.w / 2, h = f.h / 2 } end,
  topRight    = function(f) return { x = f.x + f.w / 2, y = f.y, w = f.w / 2, h = f.h / 2 } end,
  bottomLeft  = function(f) return { x = f.x, y = f.y + f.h / 2, w = f.w / 2, h = f.h / 2 } end,
  bottomRight = function(f) return { x = f.x + f.w / 2, y = f.y + f.h / 2, w = f.w / 2, h = f.h / 2 } end,
}

-- Key name (hs.keycodes.map) -> action().
local KEY_ACTIONS = {
  left   = function() place(layouts.leftHalf) end,
  right  = function() place(layouts.rightHalf) end,
  up     = function() place(layouts.topHalf) end,
  down   = function() place(layouts.bottomHalf) end,
  d      = function() place(layouts.leftThird) end,
  f      = function() place(layouts.midThird) end,
  g      = function() place(layouts.rightThird) end,
  u      = function() place(layouts.topLeft) end,
  i      = function() place(layouts.topRight) end,
  j      = function() place(layouts.bottomLeft) end,
  k      = function() place(layouts.bottomRight) end,
  ["return"] = function() place(layouts.maximize) end,
  delete = undo, -- Backspace key
}

----------------------------------------------------------------------
-- Event handling
----------------------------------------------------------------------

local function handleKeyDown(event)
  local action = bindings[event:getKeyCode()]
  if not action then
    return false -- Not one of our keys: let it through untouched.
  end

  -- Modifiers must be Control + Option, with no Command/Shift. We do NOT use
  -- containExactly here because macOS sets the secondary-function ("fn") flag
  -- on the arrow keys, which would otherwise make the arrows fail this check.
  local flags = event:getFlags()
  if not (flags.ctrl and flags.alt) or flags.cmd or flags.shift then
    return false
  end

  -- ...and both must be the LEFT-hand keys specifically.
  if not isLeftCtrlOptionChord(event) then
    return false
  end

  -- Swallow auto-repeat so holding the chord does not fire repeatedly.
  if event:getProperty(hs.eventtap.event.properties.keyboardEventAutorepeat) ~= 0 then
    return true
  end

  action()
  return true -- Consume so the chord does not leak to the app / Mission Control.
end

----------------------------------------------------------------------
-- Public API
----------------------------------------------------------------------

function M.bind()
  bindings = {}
  for keyName, action in pairs(KEY_ACTIONS) do
    local keyCode = hs.keycodes.map[keyName]
    if keyCode then
      bindings[keyCode] = action
    else
      hs.printf("[HS] tiling.lua: unknown key '%s'", keyName)
    end
  end

  if keyTap then keyTap:stop() end
  keyTap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, handleKeyDown)
  keyTap:start()
end

-- Uniform entry point used by init.lua's module loader.
M.start = M.bind

return M
