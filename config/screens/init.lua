-- File: config/screens/init.lua
-- screens category entry point: aggregates and registers sub-features.

local M = {}

local function safeRequire(name)
  local ok, mod = pcall(require, name)
  if not ok then
    hs.printf("[Hammerspoon] Failed to load module: %s\nError: %s", name, mod)
    return nil
  end
  return mod
end

local invert = safeRequire("config.screens.invert")
local mouseVLine = safeRequire("config.screens.mouse_vline")

function M.bindHotkeys()
  if invert and invert.bindHotkeys then invert.bindHotkeys() end
  if mouseVLine and mouseVLine.bindHotkeys then mouseVLine.bindHotkeys() end
end

-- Backwards-compatible aliases in case these function names are called elsewhere.
function M.toggleInvertScreen()
  if invert and invert.toggle then invert.toggle() end
end

function M.toggleMouseVerticalLine()
  if mouseVLine and mouseVLine.toggle then mouseVLine.toggle() end
end

return M
