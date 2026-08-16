-- File: config/hotkeys/basic.lua
-- General global hotkeys (launching apps, system control, etc.).

local M = {}

local hyper = { "cmd", "alt", "ctrl" }

function M.bind()
  -- Open the config directory
  hs.hotkey.bind(hyper, "E", function()
    hs.execute("open ~/.hammerspoon", true)
  end)

  -- Reload the config
  hs.hotkey.bind(hyper, "R", function()
    local ok, tracker = pcall(require, "config.tracker.usage")
    if ok and tracker and tracker.flushAndSave then
      tracker.flushAndSave()
    end
    hs.reload()
    hs.alert.show("Hammerspoon config reloaded")
  end)

  -- Placeholder hotkey (later bind this to a frequently used app)
  hs.hotkey.bind(hyper, "1", function()
    hs.alert.show("Hyper+1 pressed (TODO: bind to your favorite app)")
  end)

  -- Report why the Left-Option app hotkeys might be dead (secure input, etc.).
  -- Uses hs.hotkey (Carbon), which keeps working when event taps are blocked.
  hs.hotkey.bind(hyper, "H", function()
    local ok, apps = pcall(require, "config.hotkeys.apps")
    if not ok or not apps or not apps.diagnose then
      hs.alert.show("apps module not available")
      return
    end
    apps.diagnose()
  end)

  -- Print today's screen usage summary (short version)
  hs.hotkey.bind(hyper, "U", function()
    local ok, tracker = pcall(require, "config.tracker.usage")
    if not ok or not tracker or not tracker.showTodaySummary then
      hs.alert.show("Tracker not available")
      return
    end
    tracker.showTodaySummary()
  end)
end

-- Uniform entry point used by init.lua's module loader.
M.start = M.bind

return M
