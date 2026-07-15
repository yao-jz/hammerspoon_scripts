-- File: config/screens/invert.lua
-- Toggle screen color inversion and keep the desired state.

local M = {}

-- Desired inversion state (true = inverted on, false = off, nil = never set).
local desiredInvertState = nil

-- Window focus watcher (used to keep the inversion state in multi-monitor setups).
local windowWatcher = nil

-- Re-apply the inversion state if it was reset unexpectedly.
local function maintainInvertState()
  if desiredInvertState == nil then
    return -- User never set it explicitly, do not interfere.
  end

  local currentState = hs.screen.getInvertedPolarity()
  if currentState ~= desiredInvertState then
    hs.screen.setInvertedPolarity(desiredInvertState)
  end
end

function M.toggle()
  local currentState = hs.screen.getInvertedPolarity()
  local newState = not currentState

  hs.screen.setInvertedPolarity(newState)
  desiredInvertState = newState

  -- Check once shortly after to make sure the change took effect.
  hs.timer.doAfter(0.1, maintainInvertState)
end

local function onWindowFocused(_, _, event)
  if event == hs.window.filter.windowFocused then
    hs.timer.doAfter(0.2, maintainInvertState)
  end
end

function M.bindHotkeys()
  hs.hotkey.bind({ "cmd", "alt", "ctrl" }, "I", M.toggle)

  windowWatcher = hs.window.filter.new()
  windowWatcher:subscribe({ hs.window.filter.windowFocused }, onWindowFocused)
end

-- Uniform entry point used by init.lua's module loader.
M.start = M.bindHotkeys

return M
