-- Main entry point: only responsible for loading the config modules,
-- no business logic lives here.

-- Safe require wrapper so a single broken module does not crash all of Hammerspoon.
local function safeRequire(name)
  local ok, mod = pcall(require, name)
  if not ok then
    hs.printf("[Hammerspoon] Failed to load module: %s\nError: %s", name, mod)
    return nil
  end
  return mod
end

local screens = safeRequire("config.screens")
if screens and screens.bindHotkeys then
  screens.bindHotkeys()
end

local hotkeys = safeRequire("config.hotkeys")
if hotkeys and hotkeys.init then
  hotkeys.init()
end

local tracker = safeRequire("config.tracker")
if tracker and tracker.start then
  tracker.start()
end
