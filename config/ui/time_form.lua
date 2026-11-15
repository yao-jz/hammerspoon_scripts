-- A nonblocking, short-lived AppKit form. Never invokes a shell with user input.
local M = {}
local theme = require("config.ui.theme")
local directory = debug.getinfo(1,"S").source:sub(2):match("^(.*)/")
local process, generation = nil, 0
function M.close()
  generation=generation+1
  if process then process:setCallback(nil);process:terminate();process=nil end
end
function M.open(values,onSubmit,onError)
  if process then
    local app=hs.application.applicationForPID(process:pid())
    if app then app:activate() end
    return false
  end
  local path=directory.."/native/bin/time-form"
  if not hs.fs.attributes(path) then onError("Build the input form first: bash config/ui/native/build.sh");return false end
  values.theme=theme.resolve(hs.settings.get("atelier.theme") or "dark")
  local current=generation
  process=hs.task.new(path,function(code,out,err)
    if generation~=current then return end
    process=nil
    if code~=0 then onError("Input window failed: "..tostring(err));return end
    local ok,result=pcall(hs.json.decode,out)
    if not ok or type(result)~="table" then onError("The input window returned invalid data.");return end
    if result.status=="submit" then onSubmit(result)
    elseif result.status~="cancel" then onError(result.message or "The input window failed.") end
  end,{hs.json.encode(values)})
  if not process or not process:start() then process=nil;onError("Could not open the input window.");return false end
  return true
end
return M
