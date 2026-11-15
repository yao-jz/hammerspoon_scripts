-- Shared semantic colors for native panels and non-activating canvas toasts.
local M = {}
M.dark = {
  bg = "#202221", text = "#f2f0e9", muted = "#a4aaa2",
  accent = "#d8c5a0", success = "#9ac4a6", warning = "#e0be83", danger = "#e69d96",
}
M.light = {
  bg = "#f7f6f2", text = "#292e2a", muted = "#646c63",
  accent = "#79613b", success = "#367348", warning = "#916015", danger = "#ae443e",
}
function M.resolve(name)
  if name == "auto" then
    name = hs.host.interfaceStyle() == "Dark" and "dark" or "light"
  end
  return name == "light" and "light" or "dark"
end
function M.color(hex, alpha)
  return { hex = hex, alpha = alpha or 1 }
end
return M
