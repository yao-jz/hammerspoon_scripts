-- Pure scheduling/state model. No windows, timers, filesystem or Hammerspoon API.
local duration = require("config.timer.duration")
local M = {}
local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}; for k,v in pairs(t) do out[k] = copy(v) end; return out
end
M.copy = copy
local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function text(value, fallback, limit)
  if value == nil or value == "" then return fallback end
  if type(value) ~= "string" then return nil end
  local count = utf8.len(value)
  if not count or count > limit or value:find("%z") then return nil end
  return value:match("^%s*(.-)%s*$")
end
local function dateParts(date, time)
  if type(date)~="string" or type(time)~="string" then return nil end
  local y,m,d = date:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  local h,min = time:match("^(%d%d):(%d%d)$")
  y,m,d,h,min = tonumber(y),tonumber(m),tonumber(d),tonumber(h),tonumber(min)
  if not y or not h or y<1970 or y>9998 or m<1 or m>12 or d<1 or d>31 or h>23 or min>59 then return nil end
  local noon=os.time{year=y,month=m,day=d,hour=12}
  if not noon or os.date("%Y-%m-%d",noon)~=date then return nil end
  return {year=y,month=m,day=d,hour=h,min=min,sec=0}
end
function M.at(date,time, strict)
  local parts=dateParts(date,time)
  if not parts then return nil,"Use a valid date and a 24-hour time (HH:MM)." end
  local stamp=os.time(parts)
  if strict and os.date("%Y-%m-%d %H:%M",stamp)~=date.." "..time then
    return nil,"That local time does not exist because the clocks change. Choose another time."
  end
  return stamp
end
function M.nextDaily(time,startDate,now)
  local date=os.date("%Y-%m-%d",now)
  if startDate and startDate>date then date=startDate end
  local parts=dateParts(date,time)
  if not parts then return nil end
  local stamp=os.time(parts)
  if stamp<=now then
    parts=dateParts(date,time); parts.day=parts.day+1
    stamp=os.time(parts)
  end
  return stamp,os.date("%Y-%m-%d",stamp)
end
function M.spec(input,now)
  if type(input)~="table" then return nil,"Invalid form data." end
  local kind=input.kind or "timer"
  if kind~="timer" and kind~="alarm" then return nil,"Choose Timer or Alarm." end
  local title=text(input.title,kind=="timer" and "Timer" or "Alarm",80)
  local message=text(input.message,"",500)
  if not title or title=="" or not message then return nil,"Use a title up to 80 characters and a reminder up to 500 characters." end
  title=title:gsub("%s+"," ")
  local item={kind=kind,title=title,message=message,createdAt=now}
  if kind=="timer" then
    local seconds,err=duration.parse(input.duration or "25m")
    if not seconds then return nil,err end
    item.duration=seconds; item.status="running"; item.deadline=now+seconds
  else
    item.time=input.time or "09:00"; item.date=input.date or os.date("%Y-%m-%d",now)
    item.daily=input.daily==true
    local stamp,err=M.at(item.date,item.time,not item.daily)
    if not stamp then return nil,err end
    if item.daily then
      item.deadline,item.nextDate=M.nextDaily(item.time,item.date,now)
    elseif stamp<=now then return nil,"That time has passed. Choose a future date or time."
    else item.deadline=stamp end
    item.status="scheduled"
  end
  return item
end
function M.empty() return {version=2,sequence=0,items={},history={}} end
local function validRecord(r)
  if type(r)~="table" or type(r.id)~="string" or not finite(r.createdAt) then return false end
  if not text(r.title,nil,80) or not text(r.message,"",500) then return false end
  if r.kind=="timer" then return finite(r.duration) and r.duration>=1 and r.duration<=86400 end
  return r.kind=="alarm" and M.at(r.date,r.time)~=nil and type(r.daily)=="boolean"
end
function M.valid(db)
  if type(db)~="table" or db.version~=2 or not finite(db.sequence) or db.sequence<0 or db.sequence%1~=0 or
    type(db.items)~="table" or type(db.history)~="table" then return false end
  local ids={}
  local function validId(id)
    local n=type(id)=="string" and tonumber(id)
    return n and n>=1 and n%1==0 and n<=db.sequence
  end
  for _,r in ipairs(db.items) do
    if not validRecord(r) or not validId(r.id) or ids[r.id] then return false end
    ids[r.id]=true
    if r.status=="running" or r.status=="scheduled" then
      if (r.kind=="timer")~=(r.status=="running") then return false end
      if not finite(r.deadline) then return false end
      if r.kind=="alarm" and r.daily and not M.at(r.nextDate,r.time) then return false end
    elseif r.status=="paused" then
      if r.kind~="timer" or not finite(r.remaining) or r.remaining<=0 or r.remaining>r.duration then return false end
    elseif r.status~="disabled" or r.kind~="alarm" then return false end
  end
  for _,r in ipairs(db.history) do
    if not validRecord(r) or not validId(r.id) or ids[r.id] or not finite(r.endedAt) or
      (r.status~="pending" and r.status~="completed" and r.status~="cancelled" and r.status~="replaced") then return false end
    ids[r.id]=true
  end
  return true
end
function M.id(db) db.sequence=db.sequence+1; return tostring(db.sequence) end
function M.find(db,id)
  for i,r in ipairs(db.items) do if r.id==id then return r,i end end
end
function M.event(db,id)
  for _,r in ipairs(db.history) do if r.id==id then return r end end
end
local function archive(db,item,status,now)
  local event=copy(item)
  event.id=M.id(db); event.sourceId=item.id; event.status=status; event.endedAt=now
  event.scheduledAt=item.deadline
  db.history[#db.history+1]=event
  return event
end
function M.add(db,input,now,replaceId)
  local item,err=M.spec(input,now)
  if not item then return nil,err end
  if replaceId then
    local old,i=M.find(db,replaceId)
    if not old then return nil,"This item has already finished or been removed. Create a new one instead." end
    archive(db,old,"replaced",now); table.remove(db.items,i)
  end
  item.id=M.id(db); db.items[#db.items+1]=item; return item
end
function M.remaining(item,now)
  return item.status=="paused" and item.remaining or math.max(0,(item.deadline or now)-now)
end
function M.toggle(db,id,now)
  local r=M.find(db,id); if not r then return false end
  if r.kind=="timer" then
    if r.status=="running" then r.remaining=M.remaining(r,now);r.status="paused";r.deadline=nil
    else r.status="running";r.deadline=now+r.remaining;r.remaining=nil end
  elseif r.status=="disabled" then
    if r.daily then r.deadline,r.nextDate=M.nextDaily(r.time,r.date,now)
    else
      local stamp=M.at(r.date,r.time,true)
      if not stamp or stamp<=now then return false,"Edit the alarm to choose a future time." end
      r.deadline=stamp
    end
    r.status="scheduled"
  else r.status="disabled" end
  return true
end
function M.cancel(db,id,now)
  local r,i=M.find(db,id); if not r then return false end
  archive(db,r,"cancelled",now); table.remove(db.items,i);return true
end
function M.tick(db,now)
  local changed=false
  for i=#db.items,1,-1 do
    local r=db.items[i]
    if r.status=="scheduled" and r.daily then
      -- Follow the current local timezone without firing twice on a fall-back day.
      local stamp=M.at(r.nextDate,r.time)
      if stamp~=r.deadline then r.deadline=stamp;changed=true end
    end
    if (r.status=="running" or r.status=="scheduled") and r.deadline<=now then
      local pending
      if r.daily then
        for _,e in ipairs(db.history) do if e.sourceId==r.id and e.status=="pending" then pending=e;break end end
      end
      if pending then pending.lastMissedAt=r.deadline else archive(db,r,"pending",now) end
      if r.daily then r.deadline,r.nextDate=M.nextDaily(r.time,r.date,now)
      else table.remove(db.items,i) end
      changed=true
    end
  end
  return changed
end
function M.ack(db,id,now)
  local e=M.event(db,id)
  if not e or e.status~="pending" then return false end
  e.status="completed"; e.acknowledgedAt=now;return true
end
function M.pending(db)
  local out={}; for _,e in ipairs(db.history) do if e.status=="pending" then out[#out+1]=e end end
  table.sort(out,function(a,b) return (a.scheduledAt or a.endedAt)<(b.scheduledAt or b.endedAt) end)
  return out
end
function M.migrate(old,now)
  local db=M.empty()
  if type(old)~="table" or not finite(old.duration) or old.duration<1 or old.duration>86400 then return db end
  local item={id=M.id(db),kind="timer",title="Timer",message="",duration=old.duration,createdAt=now,status=old.status}
  if old.status=="completed" then archive(db,item,"pending",now)
  elseif old.status=="running" and finite(old.deadline) then item.deadline=old.deadline;db.items={item}
  elseif old.status=="paused" and finite(old.remaining) and old.remaining>0 and old.remaining<=old.duration then
    item.remaining=old.remaining;db.items={item}
  end
  return db
end
return M
