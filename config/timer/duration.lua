local M = {}
local units = { h = 3600, m = 60, s = 1 }

function M.parse(value)
  if type(value) ~= "string" then return nil, "Enter a duration, such as 25m or 90s." end
  value = value:lower():match("^%s*(.-)%s*$")
  local seconds = 0
  if value:match("^%d+$") then
    seconds = tonumber(value) * 60
  else
    local seen = {}
    while value ~= "" do
      local n, unit, nextIndex = value:match("^(%d+)%s*([hms])%s*()")
      if not n or seen[unit] then return nil, "Use 25m, 90s, or 1h 30m. Plain numbers mean minutes." end
      seconds = seconds + tonumber(n) * units[unit]
      seen[unit] = true
      value = value:sub(nextIndex)
    end
  end
  if seconds < 1 or seconds > 86400 then return nil, "Choose a duration between 1 second and 24 hours." end
  return seconds
end

function M.clock(seconds)
  seconds = math.max(0, math.ceil(seconds))
  local h, m, s = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%02d:%02d", m, s)
end

function M.label(seconds)
  local parts = {}
  for _, entry in ipairs({ {3600, "hour"}, {60, "minute"}, {1, "second"} }) do
    local n = math.floor(seconds / entry[1])
    if n > 0 then parts[#parts + 1] = n .. " " .. entry[2] .. (n == 1 and "" or "s") end
    seconds = seconds % entry[1]
  end
  return table.concat(parts, " ")
end
return M
