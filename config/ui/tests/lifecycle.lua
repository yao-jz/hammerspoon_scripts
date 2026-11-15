-- Contract tests against a fake host; no macOS windows or system changes.
local timers, canvases, bindings, logs, choosers = {}, {}, {}, {}, {}
local inputReplies, inputCalls, alertCalls, alertReply = {}, {}, {}, nil
local frame = { x = -1440, y = 25, w = 1440, h = 875 }
local screen = { frame = function() return frame end }
local function object()
  local obj = { calls = {}, deleted = false }
  return setmetatable(obj, { __index = function(_, name)
    return function(self, ...)
      self.calls[name] = { ... }
      if name == "delete" then self.deleted = true end
      return self
    end
  end })
end
hs = {
  printf = function(...) logs[#logs+1] = {...} end,
  alert = { show = function(message) logs[#logs+1] = { message } end },
  mouse = { getCurrentScreen = function() return screen end },
  screen = { mainScreen = function() return screen end },
  host = { interfaceStyle = function() return "Dark" end },
  settings = { get = function() end, set = function() end },
  hotkey = { bind = function() local b=object(); bindings[#bindings+1]=b; return b end },
  menubar = { new = function() return object() end },
  chooser = { new = function(fn)
    local chooser=object(); chooser.visible=false
    chooser.isVisible=function(self) return self.visible end
    chooser.show=function(self) self.visible=true; self.calls.show={}; return self end
    chooser.hide=function(self) self.visible=false; return self end
    chooser.completion=function(choice) chooser.visible=false; fn(choice) end
    choosers[#choosers+1]=chooser; return chooser
  end },
  dialog = {
    textPrompt = function(...)
      inputCalls[#inputCalls+1]={...}
      local reply=table.remove(inputReplies,1)
      assert(reply,"unexpected extra native prompt")
      return reply[1],reply[2]
    end,
    blockAlert = function(...)
      alertCalls[#alertCalls+1]={...}
      return alertReply or select(3,...)
    end,
  },
  timer = { doAfter = function(_, fn)
    local timer=object(); timer.fire=fn; timers[#timers+1]=timer; return timer
  end },
  canvas = { new = function() local c=object(); canvases[#canvases+1]=c; return c end },
  webview = setmetatable({}, {__index=function() error("native UI must not access WebKit") end}),
}
local passed = 0
local function test(name, fn)
  fn(); passed=passed+1; print("ok - " .. name)
end
local ui = require("config.ui")
test("default native palette reuses one chooser for 100 opens without creating WebKit", function()
  assert(ui.status().backend=="native")
  local choiceCount=#choosers
  for i=1,100 do
    ui.toggle()
    assert(ui.status().nativeVisible)
    ui.toggle()
    assert(not ui.status().nativeVisible)
  end
  assert(#choosers==choiceCount+1)
  ui.stop(); assert(choosers[#choosers].deleted)
end)
test("native command input validates, preserves invalid text, and calls Lua once", function()
  local result, calls=nil,0
  ui.register({id="native.test",title="Test",input={value="initial",validate=function(v) return v=="valid","retry" end},
    action=function(v) result=v;calls=calls+1 end})
  inputReplies={{"Continue","invalid"},{"Continue","valid"}}
  ui.palette()
  choosers[#choosers].completion({id="native.test"})
  assert(result=="valid" and calls==1)
  assert(inputCalls[#inputCalls][3]=="invalid" and inputCalls[#inputCalls][2]=="retry")
  ui.unregister("native.test"); ui.stop()
end)
test("native cancellation and destructive alert default are safe without WebKit", function()
  local cancel,confirm=0,0
  inputReplies={{"Cancel","draft"}}
  ui.prompt({onSubmit=function() confirm=confirm+1 end,onCancel=function() cancel=cancel+1 end})
  ui.alert({title="Confirm",destructive=true,onConfirm=function() confirm=confirm+1 end,onCancel=function() cancel=cancel+1 end})
  assert(alertCalls[#alertCalls][3]=="Cancel" and cancel==2 and confirm==0)
  alertReply="OK"
  ui.alert({onConfirm=function() confirm=confirm+1 end})
  assert(confirm==1)
  alertReply=nil
end)
test("toasts cap at three, expire and dismiss idempotently", function()
  local handles={}
  for i=1,4 do handles[i]=ui.toast("Notification "..i,{kind="success"}) end
  assert(canvases[1].deleted)
  assert(canvases[4].calls.clickActivating[1]==false)
  timers[#timers].fire()
  handles[4].dismiss()
  assert(canvases[4].deleted)
  ui.stop()
  for _,c in ipairs(canvases) do assert(c.deleted) end
end)
test("repeated shortcut binding cleans up the previous binding", function()
  ui.bindHotkeys(); ui.bindHotkeys()
  assert(bindings[1].deleted and not bindings[2].deleted)
  ui.stop(); assert(bindings[2].deleted)
end)
test("startup exposes a menu entry and registered shortcut", function()
  ui.start()
  local state=ui.status()
  assert(state.hotkeyRegistered and state.menuRegistered)
  ui.stop()
  assert(not ui.status().menuRegistered)
end)
print(passed .. " native UI tests passed")
