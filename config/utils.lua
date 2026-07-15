-- File: config/utils.lua
-- Shared helper functions reusable across modules.

local M = {}

-- Simple logger with a unified prefix.
function M.log(msg)
  hs.printf("[HS] %s", msg)
end

-- Simple on-screen notification.
function M.notify(msg)
  hs.alert.show(msg)
end

function M.setup()
  -- Reserved init hook for future global setup logic
  -- (e.g. log levels, global state, etc.).
end

return M
