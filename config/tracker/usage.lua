-- File: config/tracker/usage.lua
-- Track daily computer usage time:
--   1. Per-app foreground usage time
--   2. For Google Chrome, split usage time by domain

local M = {}

local utils_ok, utils = pcall(require, "config.utils")
if not utils_ok then utils = nil end

----------------------------------------------------------------------
-- Configuration
----------------------------------------------------------------------

-- Polling interval for the frontmost app (seconds)
local POLL_INTERVAL = 10

-- How often data is flushed to disk (seconds)
local SAVE_INTERVAL = 60

-- Data directory (one file per day)
local dataDir = hs.configdir .. "/data"

----------------------------------------------------------------------
-- Internal state
----------------------------------------------------------------------

local state = {
  currentApp = nil,
  currentDomain = nil, -- only meaningful for Chrome
  lastTs = hs.timer.secondsSinceEpoch(),
  active = true,       -- whether the screen/user is currently "active"
}

-- usage[date] = {
--   apps = { [appName] = seconds },
--   chromeDomains = { [domain] = seconds },
--   appSessions = { -- detailed usage intervals (aggregated by app + domain)
--     {
--       app = "Google Chrome",
--       domain = "github.com",      -- only present for Chrome
--       duration = 3000,            -- total seconds
--       durationStr = "00:50:00",   -- total duration string
--       intervals = {               -- list of time ranges (string pairs)
--         { "2026-01-20 10:00:00", "2026-01-20 10:10:00" },
--         { "2026-01-20 11:00:00", "2026-01-20 11:20:00" }
--       }
--     },
--     ...
--   }
-- }
local usage = {}

local pollTimer = nil
local saveTimer = nil
local loadDayFromDisk

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------

local function log(msg)
  if utils and utils.log then
    utils.log(msg)
  else
    hs.printf("[HS] %s", msg)
  end
end

local function ensureDir(path)
  -- hs.fs is a bit awkward, so just rely on the system's mkdir -p here.
  hs.execute(string.format('mkdir -p "%s"', path), true)
end

local function dateKeyFromTs(ts)
  -- hs.timer.secondsSinceEpoch() returns a float; floor it here to avoid
  -- os.date limitations in some Lua versions.
  local t = tonumber(ts) or hs.timer.secondsSinceEpoch()
  return os.date("%Y-%m-%d", math.floor(t))
end

local function formatDateTime(ts)
  -- Format: 2026-01-20 13:45:00
  local t = tonumber(ts) or hs.timer.secondsSinceEpoch()
  return os.date("%Y-%m-%d %H:%M:%S", math.floor(t))
end

local function formatDuration(delta)
  local h = math.floor(delta / 3600)
  local m = math.floor((delta % 3600) / 60)
  local s = math.floor(delta % 60)
  return string.format("%02d:%02d:%02d", h, m, s)
end

local function ensureDateBucket(dateKey)
  if not usage[dateKey] then
    usage[dateKey] = {
      apps = {},
      chromeDomains = {},
      appSessions = {},
    }
  end
  return usage[dateKey]
end

local function normalizeLoadedBucket(raw)
  if not raw then return nil end

  local bucket = {
    apps = {},
    chromeDomains = {},
    appSessions = {},
  }

  for name, sec in pairs(raw.apps or {}) do
    bucket.apps[name] = tonumber(sec) or 0
  end

  for name, val in pairs(raw.chromeDomains or {}) do
    if type(val) == "table" then
      bucket.chromeDomains[name] = tonumber(val.seconds) or 0
    else
      bucket.chromeDomains[name] = tonumber(val) or 0
    end
  end

  for _, sess in ipairs(raw.appSessions or {}) do
    table.insert(bucket.appSessions, {
      app = sess.app,
      domain = sess.domain,
      duration = tonumber(sess.duration) or 0,
      durationStr = sess.durationStr or formatDuration(tonumber(sess.duration) or 0),
      intervals = sess.intervals or {},
    })
  end

  return bucket
end

----------------------------------------------------------------------
-- Chrome domain resolution
----------------------------------------------------------------------

local function getChromeDomain()
  -- Use AppleScript to get the URL of Chrome's active tab.
  local script = [[
    tell application "Google Chrome"
      if (count of windows) is 0 then return ""
      if (count of tabs of front window) is 0 then return ""
      set theUrl to URL of active tab of front window
    end tell
  ]]

  local ok, result = hs.osascript.applescript(script)
  if not ok or not result or result == "" then
    return nil
  end

  -- Extract the domain from the URL.
  local host = string.match(result, "^https?://([^/]+)")
  if not host then
    return nil
  end

  -- Strip the leading "www." prefix.
  host = host:gsub("^www%.", "")
  return host
end

----------------------------------------------------------------------
-- Core accounting logic
----------------------------------------------------------------------

local function addDuration(appName, domain, startTs, endTs)
  if not appName or not startTs or not endTs then return end

  local delta = endTs - startTs
  -- Simple guard: drop abnormally large intervals (e.g. after sleep/wake).
  if delta <= 0 or delta > 8 * 60 * 60 then
    return
  end

  local dateKey = dateKeyFromTs(startTs)
  local bucket = ensureDateBucket(dateKey)

  -- Accumulate per app.
  local apps = bucket.apps
  apps[appName] = (apps[appName] or 0) + delta

  -- Accumulate per domain for Chrome.
  if appName == "Google Chrome" and domain and domain ~= "" then
    local domains = bucket.chromeDomains
    domains[domain] = (domains[domain] or 0) + delta
  end

  -- Record detailed usage intervals (with human-readable strings).
  -- Aggregated by "app + domain"; each entry keeps a list of start/finish
  -- pairs for later analysis.
  local sessions = bucket.appSessions
  local keyDomain = (appName == "Google Chrome") and (domain or nil) or nil

  local target = nil
  for _, sess in ipairs(sessions) do
    if sess.app == appName and (sess.domain or nil) == (keyDomain or nil) then
      target = sess
      break
    end
  end

  if not target then
    target = {
      app = appName,
      duration = 0,
      durationStr = "00:00:00",
      domain = keyDomain,
      -- List of time ranges; each value is a { startStr, finishStr } pair.
      intervals = {},
    }
    table.insert(sessions, target)
  end

  -- String representation of the current interval.
  local startStr = formatDateTime(startTs)
  local finishStr = formatDateTime(endTs)

  -- Try to merge with the last interval:
  --   1) if [start, finish] is identical, treat it as a duplicate and skip
  --   2) if the previous finish == the current start, merge the two ranges
  local intervals = target.intervals
  local last = intervals[#intervals]
  if last then
    if last[1] == startStr and last[2] == finishStr then
      return
    end
    if last[2] == startStr then
      -- Merge into a single longer range.
      last[2] = finishStr
      -- Duration is already accumulated by delta above; no per-range adjustment needed.
      target.duration = target.duration + delta
      target.durationStr = formatDuration(target.duration)
      return
    end
  end

  -- Otherwise add a new time range and update the total duration.
  target.duration = target.duration + delta
  target.durationStr = formatDuration(target.duration)

  table.insert(intervals, { startStr, finishStr })
end

local function sampleFrontmost()
  local now = hs.timer.secondsSinceEpoch()

  -- If we are not active (screen off / locked, etc.), skip.
  if not state.active then
    state.lastTs = now
    return
  end

  -- First, add the time spent on the previous frontmost app.
  if state.currentApp then
    addDuration(state.currentApp, state.currentDomain, state.lastTs, now)
  end

  -- Get the current frontmost app.
  local app = hs.application.frontmostApplication()
  if not app then
    state.currentApp = nil
    state.currentDomain = nil
    state.lastTs = now
    return
  end

  local appName = app:name()
  local domain = nil

  if appName == "Google Chrome" then
    domain = getChromeDomain()
  end

  state.currentApp = appName
  state.currentDomain = domain
  state.lastTs = now
end

----------------------------------------------------------------------
-- Screen/system event watcher: pause tracking when the screen is off
----------------------------------------------------------------------

local caffeinateWatcher = nil

local function handleCaffeinateEvent(event)
  local now = hs.timer.secondsSinceEpoch()

  -- Entering an inactive state (locked / asleep / screen off).
  if event == hs.caffeinate.watcher.screensDidSleep
    or event == hs.caffeinate.watcher.screensDidLock
    or event == hs.caffeinate.watcher.systemWillSleep
  then
    -- Settle the usage time accumulated up to this moment.
    if state.active and state.currentApp then
      addDuration(state.currentApp, state.currentDomain, state.lastTs, now)
    end
    state.active = false
    state.currentApp = nil
    state.currentDomain = nil
    state.lastTs = now
    log("Tracker paused (screen/system inactive)")
    return
  end

  -- Returning to active (screen on / unlocked / system awake).
  if event == hs.caffeinate.watcher.screensDidWake
    or event == hs.caffeinate.watcher.screensDidUnlock
    or event == hs.caffeinate.watcher.systemDidWake
  then
    state.active = true
    state.lastTs = now
    log("Tracker resumed (screen/system active)")
    -- Sample once immediately to avoid a long gap.
    sampleFrontmost()
    return
  end
end

----------------------------------------------------------------------
-- Persistence
----------------------------------------------------------------------

local function saveTodayToDisk()
  local now = hs.timer.secondsSinceEpoch()
  local dateKey = dateKeyFromTs(now)
  local bucket = usage[dateKey]
  if not bucket then return end

  ensureDir(dataDir)
  local path = string.format("%s/usage-%s.json", dataDir, dateKey)

  -- Slightly reshape some fields to make the on-disk format easier to analyze:
  --   1. apps stays as { appName = seconds }
  --   2. chromeDomains becomes { domain = { seconds = x, durationStr = "HH:MM:SS" } }
  --   3. appSessions stays an array; each element already has duration/durationStr
  --      and its list of time ranges.
  local out = {
    apps = bucket.apps or {},
    chromeDomains = {},
    appSessions = bucket.appSessions or {},
  }

  for name, sec in pairs(bucket.chromeDomains or {}) do
    local s = math.floor(tonumber(sec) or 0)
    out.chromeDomains[name] = {
      seconds = s,
      durationStr = formatDuration(s),
    }
  end

  local content = hs.json.encode(out, true)
  if not content then
    log("Failed to encode usage data for " .. dateKey)
    return
  end

  local f, err = io.open(path, "w")
  if not f then
    log("Failed to open file for writing: " .. tostring(err))
    return
  end

  f:write(content)
  f:close()

  log("Saved usage data to " .. path)
end

----------------------------------------------------------------------
-- Public API
----------------------------------------------------------------------

function M.start()
  if pollTimer then return end

  log("Starting usage tracker")

  -- On reload, restore today's data from disk so we do not overwrite prior stats.
  local today = dateKeyFromTs(hs.timer.secondsSinceEpoch())
  local decoded = loadDayFromDisk(today)
  if decoded then
    usage[today] = normalizeLoadedBucket(decoded)
    log("Loaded usage data for " .. today)
  end

  -- Initialize once so the first sample does not produce a huge interval.
  state.lastTs = hs.timer.secondsSinceEpoch()
  sampleFrontmost()

  pollTimer = hs.timer.doEvery(POLL_INTERVAL, sampleFrontmost)
  saveTimer = hs.timer.doEvery(SAVE_INTERVAL, saveTodayToDisk)

  -- Watch system/screen state changes to pause tracking when the screen is off.
  caffeinateWatcher = hs.caffeinate.watcher.new(handleCaffeinateEvent)
  caffeinateWatcher:start()

  -- Save one last time when Hammerspoon exits (including the final interval).
  hs.shutdownCallback = function()
    local now = hs.timer.secondsSinceEpoch()
    if state.currentApp then
      addDuration(state.currentApp, state.currentDomain, state.lastTs, now)
    end
    saveTodayToDisk()
  end
end

function M.flushAndSave()
  if pollTimer then
    sampleFrontmost()
  end
  saveTodayToDisk()
end

-- Debug helper: inspect the in-memory stats from the Hammerspoon console.
function M.debugPrintToday()
  local today = dateKeyFromTs(hs.timer.secondsSinceEpoch())
  local bucket = usage[today]
  if not bucket then
    log("No usage data for today yet")
    return
  end
  log("Usage for " .. today .. ": " .. hs.inspect(bucket))
end

----------------------------------------------------------------------
-- Human-readable summary output (simple visualization)
----------------------------------------------------------------------

local function formatHM(sec)
  local h = math.floor(sec / 3600)
  local m = math.floor((sec % 3600) / 60)
  return string.format("%2dh %2dm", h, m)
end

local function makeBar(sec, maxSec, width)
  if maxSec <= 0 then return "" end
  local ratio = sec / maxSec
  local len = math.max(1, math.floor(ratio * width + 0.5))
  return string.rep("█", len)
end

local function buildTodaySummaryText(limit)
  local dateKey = dateKeyFromTs(hs.timer.secondsSinceEpoch())
  local bucket = usage[dateKey]
  local fromDisk = false

  if not bucket then
    local decoded, err = loadDayFromDisk(dateKey)
    if not decoded then
      return nil, "No usage data for " .. dateKey .. " (" .. (err or "unknown error") .. ")"
    end
    bucket = decoded
    fromDisk = true
  end

  local apps = bucket.apps or {}
  local appList = {}
  local totalSec = 0
  for name, sec in pairs(apps) do
    local s = math.floor(tonumber(sec) or 0)
    totalSec = totalSec + s
    table.insert(appList, { name = name, sec = s })
  end
  table.sort(appList, function(a, b) return a.sec > b.sec end)

  local topN = tonumber(limit) or 5
  local lines = {}
  table.insert(lines, string.format("Usage %s%s", dateKey, fromDisk and " (from file)" or ""))
  table.insert(lines, string.format("Total: %s", formatHM(totalSec)))

  if #appList == 0 then
    table.insert(lines, "Top apps: (no data)")
  else
    table.insert(lines, "Top apps:")
    local count = math.min(topN, #appList)
    for i = 1, count do
      local item = appList[i]
      table.insert(lines, string.format("  %d) %-18s %s", i, item.name, formatHM(item.sec)))
    end
  end

  return table.concat(lines, "\n")
end

loadDayFromDisk = function(dateKey)
  local path = string.format("%s/usage-%s.json", dataDir, dateKey)
  local f = io.open(path, "r")
  if not f then
    return nil, "no data file: " .. path
  end
  local content = f:read("*a")
  f:close()
  local decoded = hs.json.decode(content)
  if not decoded then
    return nil, "failed to decode json: " .. path
  end
  return decoded
end

-- Call from the Hammerspoon console:
--   require('config.tracker.usage').printSummary()             -- today
--   require('config.tracker.usage').printSummary('2026-01-20') -- a specific date
function M.printSummary(dateKey)
  dateKey = dateKey or dateKeyFromTs(hs.timer.secondsSinceEpoch())

  -- Prefer the in-memory bucket if present, otherwise load from disk.
  local bucket = usage[dateKey]
  local fromDisk = false
  if not bucket then
    local decoded, err = loadDayFromDisk(dateKey)
    if not decoded then
      log("No usage data for " .. dateKey .. " (" .. (err or "unknown error") .. ")")
      return
    end
    bucket = decoded
    fromDisk = true
  end

  local apps = bucket.apps or {}
  local domains = bucket.chromeDomains or {}

  log(string.rep("=", 60))
  log(string.format("Usage Summary for %s%s", dateKey, fromDisk and " (from file)" or ""))

  --------------------------------------------------------------------
  -- Per-app summary
  --------------------------------------------------------------------
  local appList = {}
  local maxAppSec = 0
  for name, sec in pairs(apps) do
    -- Floor consistently to avoid floats breaking string.format.
    local s = math.floor(tonumber(sec) or 0)
    table.insert(appList, { name = name, sec = s })
    if s > maxAppSec then maxAppSec = s end
  end
  table.sort(appList, function(a, b) return a.sec > b.sec end)

  log("")
  log("Apps:")
  if #appList == 0 then
    log("  (no data)")
  else
    for _, item in ipairs(appList) do
      local bar = makeBar(item.sec, maxAppSec, 30)
      log(string.format("  %-20s %s  %8ds  %s",
        item.name,
        formatHM(item.sec),
        item.sec,
        bar
      ))
    end
  end

  --------------------------------------------------------------------
  -- Chrome domain summary
  --------------------------------------------------------------------
  local domainList = {}
  local maxDomainSec = 0
  for name, val in pairs(domains) do
    local sec = val
    local durationStr = nil
    if type(val) == "table" then
      sec = val.seconds or 0
      durationStr = val.durationStr
    end
    local s = math.floor(tonumber(sec) or 0)
    table.insert(domainList, { name = name, sec = s, durationStr = durationStr or formatDuration(s) })
    if s > maxDomainSec then maxDomainSec = s end
  end
  table.sort(domainList, function(a, b) return a.sec > b.sec end)

  log("")
  log("Chrome domains:")
  if #domainList == 0 then
    log("  (no data)")
  else
    for _, item in ipairs(domainList) do
      local bar = makeBar(item.sec, maxDomainSec, 30)
      log(string.format("  %-24s %s  %8ds  %s",
        item.name,
        formatHM(item.sec),
        string.format("%ds (%s)", item.sec, item.durationStr),
        bar
      ))
    end
  end

  log(string.rep("=", 60))
end

-- Quickly print today's usage stats (short summary: alert + log).
function M.showTodaySummary(limit)
  -- Sample once first to reduce lag.
  sampleFrontmost()

  local text, err = buildTodaySummaryText(limit)
  if not text then
    log(err or "No usage data")
    if utils and utils.notify then
      utils.notify(err or "No usage data")
    else
      hs.alert.show(err or "No usage data")
    end
    return
  end

  log(text)
  if utils and utils.notify then
    utils.notify(text)
  else
    hs.alert.show(text)
  end
end

return M
