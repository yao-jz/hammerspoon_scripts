-- Atelier: local, dependency-free UI primitives for Hammerspoon.
local M = {}
local theme = require("config.ui.theme")
local options = { theme = "dark" }
local commands, order, toasts, hotkey = {}, {}, {}, nil
local menuBar, lastError
local nativeChooser

local function reportError(message)
  lastError = tostring(message)
  hs.printf("[Atelier] %s", lastError)
  hs.alert.show("Atelier error: " .. lastError, 7)
end

local function call(fn, ...)
  if not fn then return true end
  local ok, result, detail = pcall(fn, ...)
  if not ok then hs.printf("[Atelier] %s", result) end
  return ok, result, detail
end

function M.close()
  if nativeChooser and nativeChooser:isVisible() then nativeChooser:hide() end
end

function M.setup(config)
  config = config or {}
  assert(config.backend == nil or config.backend == "native", "Only the native UI backend is supported")
  assert(config.theme == nil or config.theme == "dark" or config.theme == "light" or config.theme == "auto",
    "theme must be dark, light or auto")
  if config.theme then options.theme = config.theme end
  return M
end

function M.setTheme(name)
  M.setup({ theme = name })
  hs.settings.set("atelier.theme", name)
  return M
end

function M.register(command)
  assert(type(command) == "table" and type(command.id) == "string" and command.id ~= "", "command.id required")
  assert(type(command.title) == "string" and type(command.action) == "function", "command title/action required")
  if not commands[command.id] then order[#order + 1] = command.id end
  commands[command.id] = command
  return M
end

function M.unregister(id)
  commands[id] = nil
  for i, value in ipairs(order) do if value == id then table.remove(order, i); break end end
  return M
end

local function execute(id)
  local command = commands[id]
  if not command then return end
  M.close()
  if command.input then
    local input = {}
    for key, value in pairs(command.input) do input[key] = value end
    input.title = input.title or command.title
    input.onSubmit = command.action
    M.prompt(input)
  else
    local ok = call(command.action)
    if not ok then M.toast("Command failed", { kind = "error", message = "See the Hammerspoon Console for details" }) end
  end
end

function M.toggle()
  if nativeChooser and nativeChooser:isVisible() then M.close() else M.palette() end
end

local function reflowToasts()
  for i, item in ipairs(toasts) do
    local f = item.screen:frame()
    item.canvas:frame({ x = f.x + f.w - item.width - 22,
      y = f.y + 22 + (i - 1) * 90, w = item.width, h = 78 })
  end
end

function M.toast(title, config)
  config = config or {}
  local colors = theme[theme.resolve(options.theme)]
  local screen = hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
  local item = { screen = screen, width = math.min(370, screen:frame().w - 32) }
  local accent = colors[({ error = "danger", warning = "warning", success = "success" })[config.kind] or "accent"]
  local symbols = { success = "✓", error = "!", warning = "!", info = "i" }
  local canvas = hs.canvas.new({ x = 0, y = 0, w = item.width, h = 78 })
  item.canvas = canvas
  local function dismiss()
    for i, candidate in ipairs(toasts) do
      if candidate == item then
        table.remove(toasts, i)
        if item.timer then item.timer:stop() end
        canvas:delete()
        reflowToasts()
        break
      end
    end
  end
  item.dismiss = dismiss
  canvas:appendElements(
    { type = "rectangle", action = "strokeAndFill", roundedRectRadii = { xRadius = 16, yRadius = 16 },
      fillColor = theme.color(colors.bg, 0.98), strokeColor = theme.color(colors.muted, 0.25), strokeWidth = 1,
      frame = { x = 1, y = 1, w = item.width - 2, h = 76 } },
    { type = "circle", action = "fill", fillColor = theme.color(accent, 0.12),
      frame = { x = 18, y = 23, w = 32, h = 32 } },
    { type = "text", text = symbols[config.kind] or "i", textSize = 18, textAlignment = "center",
      textColor = theme.color(accent), frame = { x = 18, y = 26, w = 32, h = 26 } },
    { type = "text", text = tostring(title), textSize = 14, textFont = ".AppleSystemUIFont",
      textColor = theme.color(colors.text), textLineBreak = "truncateTail",
      frame = { x = 64, y = config.message and 17 or 28, w = item.width - 86, h = 23 } },
    { type = "text", text = config.message or "", textSize = 12, textFont = ".AppleSystemUIFont",
      textColor = theme.color(colors.muted), textLineBreak = "truncateTail",
      frame = { x = 64, y = 42, w = item.width - 86, h = 20 } })
  canvas:level("overlay"):behavior({ "canJoinAllSpaces", "fullScreenAuxiliary" }):clickActivating(false)
    :canvasMouseEvents(true):mouseCallback(function(_, event) if event == "mouseDown" then dismiss() end end)
  if #toasts >= 3 then toasts[1].dismiss() end
  toasts[#toasts + 1] = item
  reflowToasts()
  canvas:show()
  item.timer = hs.timer.doAfter(math.max(0.5, config.duration or 3.5), dismiss)
  return { dismiss = dismiss }
end

function M.palette(config)
  config = config or {}
  if not nativeChooser then
    nativeChooser = hs.chooser.new(function(choice) if choice then execute(choice.id) end end)
  end
  local choices = {}
  for _, id in ipairs(order) do
    local c = commands[id]
    choices[#choices + 1] = { id = id, text = c.title, subText = c.subtitle or "" }
  end
  lastError = nil
  local appearance = theme.resolve(config.theme or options.theme)
  local colors = theme[appearance]
  nativeChooser:choices(choices):query(""):rows(7)
    :bgDark(appearance == "dark"):fgColor(theme.color(colors.text)):subTextColor(theme.color(colors.muted))
    :placeholderText(config.placeholder or "Search commands…"):searchSubText(true):show()
  return nativeChooser
end
function M.prompt(config)
  assert(type(config) == "table" and type(config.onSubmit) == "function", "prompt.onSubmit required")
  M.close()
  local value = config.value or ""
  local description = table.concat({config.message or "", config.label or "", config.hint or ""}, "\n")
  while true do
    local button
    button, value = hs.dialog.textPrompt(config.title or "Enter text", description,
      value, config.submitLabel or "Continue", "Cancel", config.secure == true)
    if button ~= (config.submitLabel or "Continue") then call(config.onCancel); return M end
    local ok, valid, detail = true, true, nil
    if config.validate then ok, valid, detail = call(config.validate, value) end
    if not ok then
      reportError("Validation failed. See the Hammerspoon Console.")
      return M
    end
    if valid then
      local submitted = call(config.onSubmit, value)
      if not submitted then reportError("Action failed. See the Hammerspoon Console.") end
      return M
    end
    description = tostring(detail or "Please check your input.")
  end
end
function M.alert(config)
  if type(config) == "string" then config = { title = config } end
  config = config or {}
  M.close()
  local confirm, cancel = config.confirmLabel or "OK", config.cancelLabel or "Cancel"
  local hasCancel = config.onConfirm ~= nil
  -- blockAlert uses NSAlert directly; hs.dialog.alert creates a hidden WebView.
  local first = config.destructive and hasCancel and cancel or confirm
  local second = hasCancel and (first == cancel and confirm or cancel) or nil
  local button = hs.dialog.blockAlert(config.title or "Notice", config.message or "", first, second,
    config.destructive and "critical" or "informational")
  local callback
  if button == confirm then callback = config.onConfirm else callback = config.onCancel end
  local ok = call(callback)
  if not ok then reportError("Action failed. See the Hammerspoon Console.") end
  return M
end

function M.bindHotkeys(modifiers, key)
  if hotkey then hotkey:delete() end
  hotkey = hs.hotkey.bind(modifiers or { "cmd", "alt", "ctrl" }, key or "Space", function()
    M.openOrToggle()
  end)
  if not hotkey then error("Could not register the Atelier shortcut") end
  return M
end

-- UI entry points must report native errors instead of failing silently.
function M.openOrToggle()
  local ok, err = pcall(M.toggle)
  if not ok then
    M.close()
    reportError(err)
  end
  return ok
end

function M.status()
  return { backend = "native", nativeVisible = nativeChooser ~= nil and nativeChooser:isVisible(),
    hotkeyRegistered = hotkey ~= nil, menuRegistered = menuBar ~= nil, lastError = lastError }
end

function M.stop()
  if hotkey then hotkey:delete(); hotkey = nil end
  if menuBar then menuBar:delete(); menuBar = nil end
  if nativeChooser then nativeChooser:delete(); nativeChooser = nil end
  while #toasts > 0 do toasts[1].dismiss() end
end

function M.start()
  M.setup({ theme = hs.settings.get("atelier.theme") or "dark" })
  require("config.ui.commands").register(M)
  if not menuBar then menuBar = hs.menubar.new() end
  if menuBar then
    menuBar:setTitle("⌘"):setTooltip("Atelier · Hammerspoon")
      :setMenu({ { title = "Toggle Command Palette", fn = M.openOrToggle },
        { title = "⌘ ⌥ ⌃ Space", disabled = true } })
  end
  local bound, bindError = pcall(M.bindHotkeys)
  if not bound then reportError(bindError) end
  hs.printf("[Atelier] Native UI ready · Cmd+Alt+Ctrl+Space")
  return M
end

M.native = { palette = M.palette, prompt = M.prompt, alert = M.alert }
return M
