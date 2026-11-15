-- Built-in commands. Register custom Lua callbacks here or after ui.start().
local M = {}
function M.register(ui)
  ui.register({ id = "config.open", title = "Open Configuration Folder",
    subtitle = "Browse your Hammerspoon scripts",
    action = function() hs.execute('open "' .. hs.configDir .. '"') end })
  ui.register({ id = "theme.dark", title = "Use Dark Appearance", subtitle = "Graphite palette and notifications",
    action = function() ui.setTheme("dark"); ui.toast("Dark appearance enabled") end })
  ui.register({ id = "theme.light", title = "Use Light Appearance", subtitle = "Linen palette and notifications",
    action = function() ui.setTheme("light"); ui.toast("Light appearance enabled") end })
  ui.register({ id = "theme.auto", title = "Use System Appearance", subtitle = "Follow your macOS appearance",
    action = function() ui.setTheme("auto"); ui.toast("Following system appearance") end })
end
return M
