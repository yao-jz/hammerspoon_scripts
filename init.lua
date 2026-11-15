-- Main entry point: a small loader that starts the modules you choose.
--
-- Every feature is a self-contained module under config/. To pick what runs,
-- edit the ENABLED list below -- comment out (or delete) anything you don't
-- want. See README.md for a description of each module.

-- Safe require wrapper so a single broken module does not crash all of Hammerspoon.
local function safeRequire(name)
  local ok, mod = pcall(require, name)
  if not ok then
    hs.printf("[Hammerspoon] Failed to load module: %s\nError: %s", name, mod)
    return nil
  end
  return mod
end

-- All available modules: friendly name -> require path.
-- (Adding a new feature? Register it here, then list it in ENABLED below.)
local AVAILABLE = {
  ["screens.invert"]      = "config.screens.invert",
  ["screens.mouse_vline"] = "config.screens.mouse_vline",
  ["hotkeys.basic"]       = "config.hotkeys.basic",
  ["hotkeys.apps"]        = "config.hotkeys.apps",
  ["tracker.usage"]       = "config.tracker.usage",
  ["window.tiling"]       = "config.window.tiling",
  ["ui"]                  = "config.ui",
  ["timer"]               = "config.timer",
}

--------------------------------------------------------------------------------
-- >>> EDIT THIS <<<  Choose which modules to load. Comment out what you don't
-- want (a leading "--" disables a line). See README.md for install presets.
--------------------------------------------------------------------------------
local ENABLED = {
  "screens.invert",
  "screens.mouse_vline",
  "hotkeys.basic",
  "hotkeys.apps",
  "tracker.usage",
  "window.tiling",
  "ui",
  "timer",
}

-- Load and start each enabled module.
for _, name in ipairs(ENABLED) do
  local path = AVAILABLE[name]
  if not path then
    hs.printf("[Hammerspoon] Unknown module in ENABLED: %s", name)
  else
    local mod = safeRequire(path)
    if mod and type(mod.start) == "function" then
      local ok, err = pcall(mod.start)
      if not ok then
        hs.printf("[Hammerspoon] Module '%s' failed to start: %s", name, err)
        if name == "ui" then hs.alert.show("Atelier failed to start: " .. tostring(err), 7) end
      end
    elseif mod then
      hs.printf("[Hammerspoon] Module '%s' has no start() function", name)
    end
  end
end
