-- Deterministic host integration; no desktop access, sleeps or real settings.
local model=require("config.timer.model")
local clock,saved,tasks,canvases,menus,wake,chooser,writes
local ui={commands={}}
ui.register=function(c) ui.commands[c.id]=c end
ui.unregister=function(id) ui.commands[id]=nil end
ui.toast=function(title,opts) ui.toastResult={title,opts} end
ui.close=function() end
local form={}
form.open=function(values,submit,fail) form.values=values;form.submit=submit;form.fail=fail;form.opened=true;return true end
form.close=function() form.opened=false;form.submit=nil end
package.loaded["config.ui.time_form"]=form
local function chain()
  return setmetatable({deleted=false,calls={},visible=false,queryText=""},{__index=function(_,name)
    return function(self,...)
      local args={...}
      if name=="isVisible" then return self.visible end
      if name=="query" and #args==0 then return self.queryText end
      if name=="query" then self.queryText=args[1] end
      if name=="minimumTextSize" then return {w=utf8.len(args[2])*14,h=args[1]==1 and 28 or 18} end
      if name=="show" then self.visible=true end
      if name=="hide" or name=="delete" then self.visible=false end
      if name=="delete" then self.deleted=true end
      self.calls[name]=args;return self
    end
  end})
end
hs={
  timer={secondsSinceEpoch=function() return clock end,
    doAfter=function(delay,fn)
      local t={fn=fn,due=clock+delay,stopped=false}
      t.stop=function(self) self.stopped=true end
      tasks[#tasks+1]=t;return t
    end},
  settings={get=function(k) return model.copy(saved[k]) end,
    set=function(k,v) writes=writes+1;saved[k]=model.copy(v) end,clear=function(k) saved[k]=nil end},
  menubar={new=function() local m=chain();menus[#menus+1]=m;return m end},
  mouse={getCurrentScreen=function() return {frame=function() return {x=-1440,y=25,w=1440,h=875} end} end},
  host={interfaceStyle=function() return "Dark" end},
  canvas={new=function(rect) local c=chain();c.rect=rect;canvases[#canvases+1]=c;return c end},
  chooser={new=function(fn) chooser=chain();chooser.choose=fn;return chooser end},
  caffeinate={watcher={systemDidWake=1,new=function(fn) wake=fn;return chain() end}},
}
for _,name in ipairs({"webview","dialog","notify"}) do hs[name]=setmetatable({}, {__index=function() error(name.." must not be used") end}) end
local timer=require("config.timer")
local passed=0
local function test(name,fn)
  timer.stop()
  saved={};tasks={};canvases={};menus={};writes=0;chooser=nil;ui.toastResult=nil
  clock=model.at("2026-11-15","09:00")
  fn();passed=passed+1;print("ok - "..name)
end
local function advance(seconds)
  clock=clock+seconds
  local t=tasks[#tasks];if t and not t.stopped and t.due<=clock then t.fn() end
end
local function liveTasks()
  local n=0;for _,t in ipairs(tasks) do if not t.stopped then n=n+1 end end;return n
end
local function click(c,id,event)
  c.calls.mouseCallback[1](c,event or "mouseDown",id)
  if not event then c.calls.mouseCallback[1](c,"mouseUp",id) end
end
local function select(row)
  local choice=chooser.calls.choices[1][row];chooser.visible=false;chooser.choose(choice)
end
local function choiceNamed(title)
  for row,choice in ipairs(chooser.calls.choices[1]) do
    if choice.text==title then return choice,row end
  end
  error("Missing choice: "..title)
end
local function selectNamed(title)
  local _,row=choiceNamed(title);select(row)
end
local function contains(text,expected)
  assert(text:find(expected,1,true),"Expected "..expected.." in "..text)
end
local function canvasText(canvas)
  local parts={}
  for _,element in ipairs(canvas.calls.replaceElements[1]) do
    if element.type=="text" then parts[#parts+1]=element.text end
  end
  -- Join wrapped text fragments so assertions do not depend on line width.
  return table.concat(parts)
end
test("registers all entry points and opens the nonblocking custom form",function()
  timer.start(ui)
  assert(ui.commands.timer and ui.commands.alarm and ui.commands["time.manager"] and ui.commands["time.history"])
  ui.commands.timer.action();assert(form.values.kind=="timer" and form.values.duration=="25m")
  form.submit{kind="timer",title="Focus",message="Take a break",duration="5s"}
  assert(#timer.status().items==1 and chooser.visible)
  assert(liveTasks()==1)
end)
test("many timers share one scheduler; ordinary ticks do not write settings",function()
  timer.start(ui)
  for i=1,20 do timer.begin(300+i) end
  assert(liveTasks()==1 and #timer.status().items==20)
  local count=writes;advance(60);assert(writes==count and liveTasks()==1)
end)
test("simultaneous completions queue and only explicit OK acknowledges",function()
  timer.start(ui);timer.begin(2,"One","First");timer.begin(2,"Two","Second");advance(3)
  assert(timer.status().pending==2 and liveTasks()==0 and #canvases==1)
  local c=canvases[1]
  click(c,"background");click(c,"confirm","mouseUp")
  click(c,"confirm","mouseDown");click(c,"confirm","mouseExit");click(c,"confirm","mouseUp")
  assert(not c.deleted and timer.status().pending==2)
  click(c,"confirm");assert(c.deleted and timer.status().pending==1 and #canvases==2)
  click(canvases[2],"confirm");assert(timer.status().pending==0 and #timer.status().history==2)
end)
test("pause, resume and reload retain names, content and exact remainder",function()
  timer.start(ui);local id=timer.begin(60,"茶","Drink tea")
  advance(10);timer.togglePause(id)
  assert(timer.status(id).remaining==50 and liveTasks()==0)
  timer.stop();clock=clock+100;timer.start(ui)
  assert(timer.status(id).status=="paused" and timer.status(id).message=="Drink tea")
  timer.togglePause(id);advance(50);assert(timer.status().pending==1)
end)
test("wake/reload restores pending reminders without duplicate history",function()
  timer.start(ui);timer.begin(10);timer.stop()
  clock=clock+20;timer.start(ui)
  assert(timer.status().pending==1);local c=canvases[#canvases]
  timer.stop();assert(c.deleted);timer.start(ui);assert(#timer.status().history==1 and timer.status().pending==1)
  click(canvases[#canvases],"confirm");timer.stop();timer.start(ui)
  assert(timer.status().pending==0 and #timer.status().history==1)
end)
test("daily alarms survive several sleeping days without popup storms",function()
  timer.start(ui);local id=assert(timer.add{kind="alarm",title="Water",message="Drink",time="10:00",daily=true})
  clock=model.at("2026-11-20","11:00");wake(hs.caffeinate.watcher.systemDidWake)
  assert(timer.status().pending==1 and timer.status(id).nextDate=="2026-11-21")
  clock=model.at("2026-11-22","11:00");wake(hs.caffeinate.watcher.systemDidWake)
  assert(#timer.status().history==1 and #canvases==1)
end)
test("cancel confirmation is a chooser and cancellation remains in history",function()
  timer.start(ui);local id=timer.begin(60)
  timer.cancel(id);select(1);assert(timer.status(id).status=="running")
  timer.cancel(id);select(2)
  assert(not timer.status(id) and timer.status().history[1].status=="cancelled" and liveTasks()==0)
end)
test("live/history lists and reuse preserve the old record",function()
  timer.start(ui);timer.begin(2,"Focus","Read chapter");advance(2);click(canvases[1],"confirm")
  timer.manager("history")
  assert(chooser.calls.choices[1][4].text=="Focus")
  select(4);select(3)
  assert(form.values.title=="Focus" and form.values.message=="Read chapter")
  form.submit{kind="timer",title="Again",duration="5s",message="Read chapter"}
  assert(#timer.status().items==1 and #timer.status().history==1)
end)
test("editing while a timer expires cannot replace its pending reminder",function()
  timer.start(ui);local id=timer.begin(5)
  timer.open("timer",{kind="timer",duration="25m"},id);advance(10)
  form.submit{kind="timer",duration="25m"}
  assert(timer.status().pending==1 and #timer.status().items==0 and ui.toastResult)
end)
test("reload cleans up form, scheduler, chooser, menu and canvases",function()
  timer.start(ui);timer.begin(60);timer.manager();timer.open();local c=chooser;local menu=menus[#menus]
  timer.stop()
  assert(not form.opened and c.deleted and menu.deleted and liveTasks()==0 and ui.commands.timer==nil)
end)
test("shutdown closes the helper and preserves earlier shutdown callbacks",function()
  local called=0;local prior=function() called=called+1 end
  hs.shutdownCallback=prior
  timer.start(ui);timer.begin(60);timer.open()
  timer.start(ui);timer.open();hs.shutdownCallback()
  assert(called==1 and not form.opened and liveTasks()==0 and hs.shutdownCallback==prior)
  assert(#saved["atelier.time.v2"].items==1)
  hs.shutdownCallback=nil
end)
test("legacy state migrates once and corruption is not overwritten",function()
  saved["atelier.timer.v1"]={status="completed",duration=30}
  timer.start(ui);assert(timer.status().pending==1 and saved["atelier.timer.v1"]==nil)
  timer.stop();saved["atelier.time.v2"]={broken=true}
  local ok=pcall(timer.start,ui);assert(not ok and saved["atelier.time.v2"].broken)
end)
test("long multilingual notice paginates without acknowledging",function()
  timer.start(ui);timer.begin(1,string.rep("界",70),string.rep("字\n",240))
  advance(2);local c=canvases[#canvases]
  local elements=c.calls.replaceElements[1];local nextButton=false
  for _,e in ipairs(elements) do if e.id=="next" then nextButton=true end end
  assert(nextButton);click(c,"next")
  assert(not c.deleted and timer.status().pending==1)
  click(c,"confirm");assert(timer.status().pending==0)
end)
test("one-shot dates use month/day/year in Live and the menu, including disabled alarms",function()
  timer.start(ui)
  local id=assert(timer.add{kind="alarm",title="Appointment",date="2026-12-05",time="14:30"})
  timer.manager()
  local row=choiceNamed("Appointment")
  contains(row.subText,"12/05/2026 at 14:30")
  contains(row.subText,"Next: 12/05/2026 · 14:30")
  local menuRows=menus[#menus].calls.setMenu[1]()
  local found=false
  for _,entry in ipairs(menuRows) do
    if entry.title:find("Appointment",1,true) then
      contains(entry.title,"12/05/2026 at 14:30");found=true
    end
  end
  assert(found,"Alarm missing from menu")
  timer.togglePause(id);timer.manager()
  contains(choiceNamed("Appointment").subText,"Disabled · 12/05/2026 at 14:30")
  assert(saved["atelier.time.v2"].items[1].date=="2026-12-05","Display formatting changed persisted data")
end)
test("editing an ambiguous month/day date preserves the scheduled instant",function()
  timer.start(ui)
  local id=assert(timer.add{kind="alarm",title="March appointment",date="2027-03-04",time="10:15"})
  local deadline=timer.status(id).deadline
  timer.manager();contains(choiceNamed("March appointment").subText,"03/04/2027")
  selectNamed("March appointment");selectNamed("Edit…")
  assert(form.values.date=="2027-03-04" and form.values.time=="10:15")
  local values=model.copy(form.values);values.title="Updated appointment";form.submit(values)
  local state=timer.status()
  assert(#state.items==1 and state.items[1].deadline==deadline)
  assert(state.items[1].date=="2027-03-04")
  assert(#state.history==1 and state.history[1].status=="replaced" and state.history[1].date=="2027-03-04")
  contains(choiceNamed("Updated appointment").subText,"03/04/2027 at 10:15")
end)
test("due alarm window and pending Live row both use month/day/year",function()
  timer.start(ui)
  timer.add{kind="alarm",title="Meeting",time="10:00",message="Join the call"}
  advance(3600)
  assert(timer.status().pending==1)
  contains(canvasText(canvases[#canvases]),"11/15/2026 · 10:00")
  timer.manager()
  contains(choiceNamed("● Meeting").subText,"Awaiting OK · 11/15/2026 · 10:00")
  assert(saved["atelier.time.v2"].history[1].date=="2026-11-15")
end)
test("history details format created, scheduled, delivered and acknowledged dates",function()
  timer.start(ui)
  timer.add{kind="alarm",title="History dates",time="10:00"}
  advance(3600);advance(120);click(canvases[#canvases],"confirm")
  timer.manager("history")
  local row=choiceNamed("History dates")
  contains(row.subText,"completed · 11/15/2026 · 10:00")
  contains(row.subText,"11/15/2026 at 10:00")
  selectNamed("History dates");selectNamed("View Details")
  local text=canvasText(canvases[#canvases])
  contains(text,"Created: 11/15/2026 · 09:00")
  contains(text,"Scheduled: 11/15/2026 · 10:00")
  contains(text,"completed: 11/15/2026 · 10:00")
  contains(text,"Acknowledged: 11/15/2026 · 10:02")
end)
test("daily next-date display crosses the year boundary and survives reload",function()
  clock=model.at("2026-12-31","23:30")
  timer.start(ui)
  local id=assert(timer.add{kind="alarm",title="New year",time="09:00",daily=true})
  timer.manager()
  contains(choiceNamed("New year").subText,"Every day at 09:00 · Next: 01/01/2027 · 09:00")
  assert(timer.status(id).date=="2026-12-31" and timer.status(id).nextDate=="2027-01-01")
  timer.stop();timer.start(ui);timer.manager()
  contains(choiceNamed("New year").subText,"Next: 01/01/2027 · 09:00")
end)
test("single-digit dates and leap day are padded without swapping month and day",function()
  timer.start(ui)
  for _,case in ipairs({{"2027-01-02","01/02/2027"},{"2027-02-01","02/01/2027"},{"2028-02-29","02/29/2028"}}) do
    local id=assert(timer.add{kind="alarm",title=case[1],date=case[1],time="08:05"})
    timer.manager()
    contains(choiceNamed(case[1]).subText,case[2].." at 08:05")
    assert(timer.status(id).deadline==model.at(case[1],"08:05"))
  end
end)
test("reusing historical alarms defaults to today's date without changing the old record",function()
  timer.start(ui)
  timer.add{kind="alarm",title="Reusable alarm",time="10:00",message="Keep this message"}
  advance(3600);click(canvases[#canvases],"confirm")
  clock=model.at("2027-01-02","09:00")
  timer.manager("history");selectNamed("Reusable alarm");selectNamed("Use Again…")
  assert(form.values.date=="2027-01-02" and form.values.message=="Keep this message")
  form.submit(model.copy(form.values))
  contains(choiceNamed("Reusable alarm").subText,"01/02/2027 at 10:00")
  local state=timer.status()
  assert(#state.history==1 and state.history[1].date=="2026-11-15")
  assert(state.items[1].date=="2027-01-02")
end)
timer.stop()
print(passed.." integration tests passed")
