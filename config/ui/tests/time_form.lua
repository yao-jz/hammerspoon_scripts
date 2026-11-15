-- Task bridge tests. Fake processes only; never opens an application.
local process,output,failed,submitted,activations
local stored={}
local task={}
task.start=function(self) self.running=true;return self end
task.terminate=function(self) self.running=false;self.terminated=true;return self end
task.setCallback=function(self,fn) self.callback=fn;return self end
task.pid=function() return 42 end
hs={
  host={interfaceStyle=function() return "Dark" end},
  settings={get=function() return "dark" end},
  fs={attributes=function() return {mode="file"} end},
  application={applicationForPID=function() return {activate=function() activations=(activations or 0)+1 end} end},
  json={encode=function(value) stored=value;return "encoded-json" end,decode=function() return output end},
  task={new=function(path,callback,args)
    process=setmetatable({callback=callback,path=path,args=args},{__index=task});return process
  end},
}
local form=require("config.ui.time_form")
local function submit(result) submitted=result end
local function fail(err) failed=err end
assert(form.open({title="$(literal) `text` 中文"},submit,fail))
assert(process.path:match("/native/bin/time%-form$") and process.args[1]=="encoded-json")
assert(stored.title=="$(literal) `text` 中文")
assert(form.open({},submit,fail)==false and activations==1)
output={status="submit",title="hello",duration="5s"};process.callback(0,"output","")
assert(submitted.title=="hello" and not failed)
assert(form.open({},submit,fail))
local stale=process.callback
form.close();assert(process.terminated and process.callback==nil)
submitted=nil;stale(0,"output","");assert(not submitted)
form.open({},submit,fail);output={status="cancel"};process.callback(0,"output","");assert(not submitted)
form.open({},submit,fail);process.callback(1,"","launch failed");assert(failed:find("launch failed"))
failed=nil;hs.fs.attributes=function() return nil end
assert(not form.open({},submit,fail) and failed:find("build.sh"))
print("Task bridge passed: argument safety, single window, submit, cancel, stale callbacks, cleanup and launch errors")
