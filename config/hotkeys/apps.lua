-- File: config/hotkeys/apps.lua
-- Show/hide (toggle) macOS apps with a hotkey.
--   * If the target app is NOT frontmost -> bring it to the front.
--   * If the target app IS frontmost     -> hide it.
--
-- These bindings intentionally fire only on the LEFT Option key. The standard
-- hs.hotkey API treats left and right Option as the same "alt" modifier, so we
-- use an hs.eventtap and inspect the raw device-dependent modifier flags to
-- tell the two physical keys apart.

local M = {}

----------------------------------------------------------------------
-- Configuration: Left Option + <key> => toggle this app.
-- App names must match the .app name in /Applications (without ".app").
-- Add more entries here as needed.
----------------------------------------------------------------------

local LEFT_OPTION_APP_TOGGLES = {
  c = "Visual Studio Code",
  ["1"] = "Finder",
  ["2"] = "Google Chrome",
  ["["] = "System Settings",
  s = "Slack",
  t = "Microsoft Teams",
  a = "Microsoft Outlook",
  q = "网易有道翻译",
  y = "Preview",
}

----------------------------------------------------------------------
-- Device-dependent modifier flag masks (Apple NX_DEVICE*KEYMASK constants).
-- These distinguish the left modifier key from the right one, which the
-- normal flags table (cmd/alt/ctrl/shift booleans) cannot.
----------------------------------------------------------------------

local LEFT_OPTION_MASK = 0x20 -- NX_DEVICELALTKEYMASK

-- How often the watchdog checks that the tap is still alive (seconds).
local WATCHDOG_INTERVAL = 5

-- keyCode -> handler(), only invoked when LEFT Option is the sole modifier.
local leftOptionBindings = {}

local keyTap = nil
local watchdogTimer = nil
local secureInputWasOn = false

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------

-- Test a single-bit mask without relying on Lua bitwise operators, so this
-- works regardless of the Lua version Hammerspoon is built against.
local function hasBit(value, mask)
  if not value or not mask or mask == 0 then return false end
  return math.floor(value / mask) % 2 == 1
end

-- True only when the *left* Option key is part of this event's modifiers.
local function isLeftOption(event)
  local raw = event:getRawEventData()
  local cgFlags = raw and raw.CGEventData and raw.CGEventData.flags
  return hasBit(cgFlags, LEFT_OPTION_MASK)
end

-- Whether `app` corresponds to `appName` (the name as shown in /Applications).
-- We can't rely on app:name() alone: some apps report a different runtime name
-- than their .app bundle (e.g. "Visual Studio Code.app" reports name "Code"),
-- so we also match against the bundle path's basename.
local function appMatches(app, appName)
  if not app then return false end
  if app:name() == appName then return true end
  local path = app:path()
  if path then
    local base = path:match("([^/]+)%.app/?$")
    if base == appName then return true end
  end
  return false
end

-- Bring an app to the front, or hide it if it is already frontmost.
local function toggleApp(appName)
  local front = hs.application.frontmostApplication()
  if appMatches(front, appName) then
    front:hide()
  else
    -- Launches the app if not running, otherwise focuses/unhides it.
    hs.application.launchOrFocus(appName)
  end
end

----------------------------------------------------------------------
-- Event handling
----------------------------------------------------------------------

local function handleKeyDown(event)
  local handler = leftOptionBindings[event:getKeyCode()]
  if not handler then
    return false -- Not one of our keys: let it through untouched.
  end

  -- Modifiers must be exactly Option (no cmd/ctrl/shift mixed in).
  local flags = event:getFlags()
  if not flags:containExactly({ "alt" }) then
    return false
  end

  -- ...and it must be the LEFT Option specifically.
  if not isLeftOption(event) then
    return false
  end

  -- Swallow auto-repeat so holding the combo does not rapidly flap the app.
  if event:getProperty(hs.eventtap.event.properties.keyboardEventAutorepeat) ~= 0 then
    return true
  end

  handler()
  return true -- Consume the event so the app never receives Option+key.
end

----------------------------------------------------------------------
-- Watchdog
--
-- These bindings are an hs.eventtap, and macOS silently starves every event tap
-- while "secure input" is on. Some app turns that on for a password field and
-- occasionally forgets to turn it back off (VS Code's integrated terminal is a
-- repeat offender), at which point the hotkeys stop working with no error
-- anywhere. macOS can also disable a tap outright if a callback times out.
--
-- So: re-arm the tap if it died, and say out loud who is holding secure input
-- rather than failing silently.
----------------------------------------------------------------------

-- Name of the app currently holding secure input, or nil if none is.
-- Only the IO registry knows the owning pid, so shell out to ioreg, asking for
-- just the Root entry rather than paying for a full `ioreg -l` dump.
local function secureInputHolder()
  local out = hs.execute(
    "ioreg -n Root -d1 -w 0 | grep -o 'kCGSSessionSecureInputPID\"=[0-9]*' | head -1")
  local pid = out and tonumber(out:match("=(%d+)"))
  if not pid or pid == 0 then return nil end
  local app = hs.application.applicationForPID(pid)
  return (app and app:name()) or string.format("pid %d", pid)
end

-- True when macOS is withholding key events from every event tap.
local function secureInputEnabled()
  if hs.eventtap.isSecureInputEnabled then
    return hs.eventtap.isSecureInputEnabled()
  end
  return secureInputHolder() ~= nil -- older Hammerspoon builds
end

local function checkTapHealth()
  if keyTap and not keyTap:isEnabled() then
    hs.printf("[HS] apps.lua: event tap was disabled, restarting it")
    keyTap:start()
  end

  local isOn = secureInputEnabled()

  if isOn and not secureInputWasOn then
    local holder = secureInputHolder() or "some app"
    hs.alert.show("Secure input on (" .. holder .. ")\nLeft-Option app hotkeys are blocked", 5)
    hs.printf("[HS] apps.lua: secure input enabled by %s, Option hotkeys blocked", holder)
  elseif secureInputWasOn and not isOn then
    hs.alert.show("Secure input cleared: Option hotkeys work again", 2)
  end
  secureInputWasOn = isOn
end

----------------------------------------------------------------------
-- Public API
----------------------------------------------------------------------

function M.bind()
  leftOptionBindings = {}
  for key, appName in pairs(LEFT_OPTION_APP_TOGGLES) do
    local keyCode = hs.keycodes.map[key]
    if keyCode then
      leftOptionBindings[keyCode] = function() toggleApp(appName) end
    else
      hs.printf("[HS] apps.lua: unknown key '%s' in LEFT_OPTION_APP_TOGGLES", key)
    end
  end

  if keyTap then keyTap:stop() end
  keyTap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, handleKeyDown)
  keyTap:start()

  if watchdogTimer then watchdogTimer:stop() end
  secureInputWasOn = false
  watchdogTimer = hs.timer.doEvery(WATCHDOG_INTERVAL, checkTapHealth)
end

-- Manual health check: reports the current state instead of only reacting to
-- changes. Handy to bind to a hotkey, or to call from the Hammerspoon console.
function M.diagnose()
  local holder = secureInputEnabled() and (secureInputHolder() or "an unknown app") or nil
  local lines = {
    "Option hotkeys: " .. ((keyTap and keyTap:isEnabled()) and "tap running" or "TAP DEAD"),
    "Secure input:   " .. (holder and ("BLOCKED by " .. holder) or "off"),
  }
  local msg = table.concat(lines, "\n")
  hs.alert.show(msg, 5)
  hs.printf("[HS] apps.lua diagnose:\n%s", msg)
  return msg
end

-- Uniform entry point used by init.lua's module loader.
M.start = M.bind

return M
