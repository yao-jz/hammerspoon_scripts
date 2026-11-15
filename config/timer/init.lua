-- Atelier Time: all countdowns and alarms share one deadline scheduler.
local M = {}
local model = require("config.timer.model")
local duration = require("config.timer.duration")
local notice = require("config.ui.notice")
local form = require("config.ui.time_form")
local theme = require("config.ui.theme")
local settingsKey = "atelier.time.v2"
local ui, db, scheduler, menu, wakeWatcher, completion, completionId, chooser, detailWindow
local handlers, listView, lastTitle = {}, nil, nil
local previousShutdown, shutdownHandler
local refresh, showPending, renderList
local function now() return hs.timer.secondsSinceEpoch() end
local function save() hs.settings.set(settingsKey,db) end
local function report(message) ui.toast("Atelier Time",{kind="error",message=tostring(message),duration=7}) end
local function stamp(value) return value and os.date("%m/%d/%Y · %H:%M",math.floor(value)) or "" end
local function displayDate(value) return (value:gsub("^(%d%d%d%d)%-(%d%d)%-(%d%d)$", "%2/%3/%1")) end
local function summary(item)
  if item.kind=="timer" then
    if item.status=="running" or item.status=="paused" then
      return (item.status=="paused" and "Paused · " or "")..duration.clock(model.remaining(item,now())).." remaining"
    end
    return duration.label(item.duration)
  end
  return (item.status=="disabled" and "Disabled · " or "") ..
    (item.daily and "Every day at "..item.time or displayDate(item.date).." at "..item.time)..
    (item.status=="scheduled" and " · Next: "..stamp(item.deadline) or "")
end
local function firstItem(id)
  if id then return model.find(db,id) end
  return db.items[#db.items]
end
local function display(rows,placeholder,keepQuery)
  if not chooser then
    chooser=hs.chooser.new(function(choice)
      if choice and handlers[choice.key] then handlers[choice.key]() end
    end)
  end
  local query=keepQuery and chooser:query() or ""
  local choices={};handlers={}
  for i,row in ipairs(rows) do
    choices[i]={key=tostring(i),text=row[1],subText=row[2] or ""}
    handlers[tostring(i)]=row[3] or function() end
  end
  local appearance=theme.resolve(hs.settings.get("atelier.theme") or "dark")
  chooser:choices(choices):query(query):rows(10):width(52):searchSubText(true)
    :bgDark(appearance=="dark"):fgColor(theme.color(theme[appearance].text))
    :subTextColor(theme.color(theme[appearance].muted)):placeholderText(placeholder)
  if not keepQuery then chooser:show() end
end
local function openDetails(item)
  if detailWindow then detailWindow.dispose() end
  local message=summary(item).."\n"..(item.message~="" and item.message.."\n" or "")..
    "Created: "..stamp(item.createdAt)
  if item.scheduledAt then message=message.."\nScheduled: "..stamp(item.scheduledAt) end
  if item.endedAt then message=message.."\n"..item.status..": "..stamp(item.endedAt) end
  if item.acknowledgedAt then message=message.."\nAcknowledged: "..stamp(item.acknowledgedAt) end
  if item.lastMissedAt then message=message.."\nAdditional daily reminders were combined while awaiting OK." end
  detailWindow=notice.new{title=item.title,message=message,theme=hs.settings.get("atelier.theme"),
    onConfirm=function() detailWindow=nil;M.manager("history") end}
end
local function inputFor(item)
  return {kind=item.kind,title=item.title,message=item.message,
    duration=item.duration and (tostring(item.duration).."s") or "25m",
    date=item.date,time=item.time,daily=item.daily}
end
local function actions(id,event)
  listView=nil
  local item=event and model.event(db,id) or model.find(db,id)
  if not item then M.manager();return end
  local rows={{"‹ Back", "Return to "..(event and "History" or "Live"),function() M.manager(event and "history" or "live") end}}
  if event then
    rows[#rows+1]={"View Details",summary(item),function() openDetails(item) end}
    rows[#rows+1]={"Use Again…","Create a new reminder with these details",function()
      local values=inputFor(item);values.date=os.date("%Y-%m-%d",now());M.open(item.kind,values)
    end}
  else
    rows[#rows+1]={"Edit…","Save restarts the countdown or reschedules the alarm",function() M.open(item.kind,inputFor(item),item.id) end}
    local toggle=item.kind=="timer" and (item.status=="paused" and "Resume" or "Pause") or
      (item.status=="disabled" and "Enable" or "Disable")
    rows[#rows+1]={toggle,summary(item),function() M.togglePause(id);M.manager() end}
    rows[#rows+1]={"Cancel…","Keep a record in History",function() M.cancel(id) end}
  end
  display(rows,item.title.." · "..(item.message~="" and item.message or summary(item)))
end
renderList=function(keepQuery)
  if not listView then return end
  local history=listView=="history"
  local rows={
    {"+ New Timer…","Title, reminder and duration",function() M.open("timer") end},
    {"+ New Alarm…","A date and time, or a daily reminder",function() M.open("alarm") end},
    {history and "Live →" or "History →",history and "Running, paused, scheduled and awaiting OK" or "Completed, cancelled and edited reminders",
      function() M.manager(history and "live" or "history") end},
  }
  if history then
    for i=#db.history,1,-1 do
      local item=db.history[i]
      if item.status~="pending" then
        rows[#rows+1]={item.title, item.status.." · "..stamp(item.endedAt).." · "..summary(item).." · "..item.message,
          function() actions(item.id,true) end}
      end
    end
  else
    for _,event in ipairs(model.pending(db)) do
      rows[#rows+1]={"● "..event.title,"Awaiting OK · "..stamp(event.scheduledAt or event.endedAt).." · "..event.message,
        function() showPending(event.id) end}
    end
    local items={};for _,r in ipairs(db.items) do items[#items+1]=r end
    table.sort(items,function(a,b)
      local ad=(a.status=="running" or a.status=="scheduled") and a.deadline or math.huge
      local bd=(b.status=="running" or b.status=="scheduled") and b.deadline or math.huge
      return ad==bd and tonumber(a.id)<tonumber(b.id) or ad<bd
    end)
    for _,item in ipairs(items) do
      rows[#rows+1]={item.title,summary(item).." · "..item.message,function() actions(item.id,false) end}
    end
  end
  if #rows==3 then rows[4]={history and "No history yet" or "No live reminders","Create a timer or alarm to get started"} end
  display(rows,"Time Manager · "..(history and "History" or "Live").." · Search title or reminder",keepQuery)
end
showPending=function(id)
  local event=id and model.event(db,id) or model.pending(db)[1]
  if not event or event.status~="pending" then return end
  if completion and completionId==event.id then completion.show();return end
  if completion then completion.dispose() end
  completionId=event.id
  local message=event.message~="" and event.message or (event.kind=="timer" and "Your countdown has finished." or "Your alarm is due.")
  message=message.."\n\n"..(event.kind=="timer" and duration.label(event.duration) or "Alarm · "..event.time)..
    " · "..stamp(event.scheduledAt or event.endedAt)
  completion=notice.new{title=event.title,message=message,theme=hs.settings.get("atelier.theme"),onConfirm=function()
    completion=nil;completionId=nil
    if model.ack(db,event.id,now()) then save() end
    refresh()
  end}
end
refresh=function()
  if scheduler then scheduler:stop();scheduler=nil end
  if not db then return end
  local current=now()
  if model.tick(db,current) then save() end
  local pending=model.pending(db)
  if #pending>0 and not completion then showPending() end
  local nearest
  for _,item in ipairs(db.items) do
    if item.status=="running" or item.status=="scheduled" then nearest=math.min(nearest or math.huge,item.deadline) end
  end
  -- No polling when idle/paused; at most one wake per minute, plus the exact deadline.
  if nearest then scheduler=hs.timer.doAfter(math.max(0.05,math.min(60,nearest-current)),refresh) end
  local title=#pending>0 and "◷ "..#pending.." Due" or #db.items>0 and "◷ "..#db.items or "◷"
  if menu and title~=lastTitle then menu:setTitle(title);lastTitle=title end
  if chooser and chooser:isVisible() and listView then renderList(true) end
end

function M.add(input,replaceId)
  refresh()
  local item,err=model.add(db,input,now(),replaceId)
  if not item then return nil,err end
  save();refresh();return item.id
end
function M.begin(seconds,title,message)
  assert(type(seconds)=="number" and seconds%1==0 and seconds>=1 and seconds<=86400,"Invalid timer duration")
  return M.add{kind="timer",duration=tostring(seconds).."s",title=title,message=message}
end
function M.open(kind,values,replaceId)
  refresh();if ui.close then ui.close() end
  if chooser then chooser:hide() end
  values=values or {kind=kind or "timer",duration="25m"}
  values.editing=replaceId~=nil
  form.open(values,function(result)
    local id,err=M.add(result,replaceId)
    if not id then
      report(err)
      if not replaceId or model.find(db,replaceId) then result.error=err;M.open(result.kind,result,replaceId) end
      return
    end
    ui.toast(result.kind=="alarm" and "Alarm set" or "Timer started",{message=model.find(db,id).title,kind="success"})
    M.manager()
  end,report)
end
function M.manager(view)
  refresh();if ui.close then ui.close() end
  listView=view=="history" and "history" or "live";renderList(false)
end
function M.togglePause(id)
  refresh();local item=firstItem(id);if not item then return false end
  local ok,err=model.toggle(db,item.id,now())
  if ok then save();refresh() elseif err then report(err) end
  return ok
end
function M.cancel(id)
  refresh();local item=firstItem(id);if not item then return false end
  listView=nil
  display({{"Keep Reminder",item.title,function() M.manager() end},
    {"Cancel Reminder","Stop it and keep its history",function()
      refresh()
      if model.cancel(db,item.id,now()) then save();refresh() end
      M.manager()
    end}},"Cancel "..item.title.."?")
  return true
end
function M.status(id)
  if id then
    local item=model.find(db,id) or model.event(db,id)
    if not item then return nil end
    local result=model.copy(item); result.remaining=model.remaining(item,now());return result
  end
  local pending=model.pending(db or model.empty())
  return {items=model.copy(db and db.items or {}),history=model.copy(db and db.history or {}),pending=#pending}
end
function M.stop()
  if shutdownHandler and hs.shutdownCallback==shutdownHandler then hs.shutdownCallback=previousShutdown end
  previousShutdown=nil;shutdownHandler=nil
  if scheduler then scheduler:stop();scheduler=nil end
  if wakeWatcher then wakeWatcher:stop();wakeWatcher=nil end
  if completion then completion.dispose();completion=nil end
  if detailWindow then detailWindow.dispose();detailWindow=nil end
  if chooser then chooser:delete();chooser=nil end
  if menu then menu:delete();menu=nil end
  form.close();completionId=nil;listView=nil;lastTitle=nil;handlers={};db=nil
  if ui then for _,id in ipairs({"timer","alarm","time.manager","time.history"}) do ui.unregister(id) end;ui=nil end
end
function M.start(library)
  M.stop();ui=library or require("config.ui")
  local saved=hs.settings.get(settingsKey)
  if saved~=nil then
    assert(model.valid(saved),"Saved Time Manager data is invalid; left untouched in "..settingsKey)
    db=saved
  else
    db=model.migrate(hs.settings.get("atelier.timer.v1"),now());save()
    hs.settings.clear("atelier.timer.v1")
  end
  ui.register{id="timer",title="Timer",subtitle="New countdown · title, reminder and duration",action=function() M.open("timer") end}
  ui.register{id="alarm",title="Alarm",subtitle="Today, another date, or every day",action=function() M.open("alarm") end}
  ui.register{id="time.manager",title="Time Manager",subtitle="All live timers and alarms · pause, edit, cancel",action=M.manager}
  ui.register{id="time.history",title="Timer History",subtitle="Past timers and alarms · view details or use again",action=function() M.manager("history") end}
  menu=hs.menubar.new()
  if menu then menu:setTooltip("Atelier Time · Timers and Alarms"):setMenu(function()
    refresh()
    local rows={{title="Time Manager…",fn=M.manager},{title="New Timer…",fn=function() M.open("timer") end},
      {title="New Alarm…",fn=function() M.open("alarm") end},{title="History…",fn=function() M.manager("history") end}}
    for _,e in ipairs(model.pending(db)) do rows[#rows+1]={title="Awaiting OK: "..e.title,fn=function() showPending(e.id) end} end
    if #db.items>0 then rows[#rows+1]={title="-"} end
    for _,r in ipairs(db.items) do rows[#rows+1]={title=r.title.." · "..summary(r),fn=function() actions(r.id,false) end} end
    return rows
  end) end
  wakeWatcher=hs.caffeinate.watcher.new(function(event)
    if event==hs.caffeinate.watcher.systemDidWake then refresh() end
  end):start()
  local prior=hs.shutdownCallback
  previousShutdown=prior
  shutdownHandler=function() M.stop();if prior then prior() end end
  hs.shutdownCallback=shutdownHandler
  refresh();return M
end
return M
