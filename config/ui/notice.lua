-- Persistent Canvas notice. Long reminders paginate; only OK acknowledges.
local theme = require("config.ui.theme")
local M = {}
function M.new(config)
  local colors=theme[theme.resolve(config.theme or "dark")]
  local screen=hs.mouse.getCurrentScreen() or hs.screen.mainScreen()
  local f=screen:frame()
  local w,maxH=math.min(460,f.w-32),math.min(580,f.h-32)
  local canvas=hs.canvas.new{x=0,y=0,w=w,h=maxH}
  canvas:appendElements(
    {type="text",text="",textFont=".AppleSystemUIFont",textSize=23},
    {type="text",text="",textFont=".AppleSystemUIFont",textSize=14})
  local function wrap(text,index)
    local lines,line={},""
    for _,codepoint in utf8.codes(text:gsub("\r\n","\n"):gsub("\r","\n")) do
      local char=utf8.char(codepoint)
      if char=="\n" then lines[#lines+1]=line;line=""
      elseif line~="" and canvas:minimumTextSize(index,line..char).w>w-64 then
        lines[#lines+1]=line;line=char
      else line=line..char end
    end
    lines[#lines+1]=line
    return lines
  end
  local title=wrap(config.title or "Reminder",1)
  local lines=wrap(config.message or "Your countdown has finished.",2)
  local titleStep=math.ceil(canvas:minimumTextSize(1,"Ag国").h)+2
  local lineStep=math.ceil(canvas:minimumTextSize(2,"Ag国").h)+3
  local messageY=91+#title*titleStep+16
  local perPage=math.max(1,math.floor((maxH-messageY-126)/lineStep))
  local pages=math.ceil(#lines/perPage)
  local h=math.min(maxH,messageY+math.min(#lines,perPage)*lineStep+(pages>1 and 126 or 88))
  canvas:frame{x=f.x+(f.w-w)/2,y=f.y+(f.h-h)/2,w=w,h=h}
  local closed,pressed,page=false,nil,1
  local function dispose()
    if closed then return end
    closed=true;canvas:mouseCallback(nil);canvas:delete()
  end
  local function draw()
    local elements={
      {type="rectangle",action="strokeAndFill",roundedRectRadii={xRadius=22,yRadius=22},
        fillColor=theme.color(colors.bg),strokeColor=theme.color(colors.muted,0.35),strokeWidth=1,
        frame={x=1,y=1,w=w-2,h=h-2}},
      {type="circle",action="fill",fillColor=theme.color(colors.accent,0.12),frame={x=w/2-23,y=24,w=46,h=46}},
      {type="text",text="✓",textSize=25,textColor=theme.color(colors.accent),textAlignment="center",
        frame={x=w/2-23,y=30,w=46,h=36}}
    }
    local function line(text,y,size,color,height)
      elements[#elements+1]={type="text",text=text,textFont=".AppleSystemUIFont",textSize=size,
        textAlignment="center",textColor=theme.color(color),frame={x=28,y=y,w=w-56,h=height}}
    end
    for i,t in ipairs(title) do line(t,91+(i-1)*titleStep,23,colors.text,titleStep) end
    for i=(page-1)*perPage+1,math.min(page*perPage,#lines) do
      line(lines[i],messageY+(i-1-(page-1)*perPage)*lineStep,14,colors.muted,lineStep)
    end
    local function button(id,text,x,y,width,primary)
      elements[#elements+1]={id=id,type="rectangle",action="fill",roundedRectRadii={xRadius=12,yRadius=12},
        fillColor=theme.color(primary and colors.accent or colors.muted,primary and 1 or 0.12),
        frame={x=x,y=y,w=width,h=40},trackMouseDown=true,trackMouseUp=true,trackMouseEnterExit=true}
      elements[#elements+1]={type="text",text=text,textSize=15,textAlignment="center",
        textColor=theme.color(primary and colors.bg or colors.text),frame={x=x,y=y+9,w=width,h=25}}
    end
    if pages>1 then
      button("previous","‹",28,h-116,48,false)
      line(page.." / "..pages,h-106,13,colors.muted,24)
      button("next","›",w-76,h-116,48,false)
    end
    button("confirm","OK",28,h-64,w-56,true)
    canvas:replaceElements(elements)
  end
  draw()
  canvas:level("overlay"):behavior({"canJoinAllSpaces","fullScreenAuxiliary"}):clickActivating(false)
    :mouseCallback(function(_,event,id)
      if closed then return end
      if event=="mouseDown" then pressed=id
      elseif event=="mouseExit" then pressed=nil
      elseif event=="mouseUp" then
        local clicked=pressed==id;pressed=nil
        if not clicked then return end
        if id=="confirm" then dispose();if config.onConfirm then config.onConfirm() end
        elseif id=="next" then page=math.min(pages,page+1);draw()
        elseif id=="previous" then page=math.max(1,page-1);draw() end
      end
    end):show()
  return {dispose=dispose,show=function() if not closed then canvas:show() end end}
end
return M
