-- File: config/hotkeys/init.lua
-- hotkeys category entry point: aggregates and registers sub-features.

local M = {}

local function safeRequire(name)
  local ok, mod = pcall(require, name)
  if not ok then
    hs.printf("[Hammerspoon] Failed to load module: %s\nError: %s", name, mod)
    return nil
  end
  return mod
end

local basic = safeRequire("config.hotkeys.basic")

function M.init()
  if basic and basic.bind then basic.bind() end
end

return M
