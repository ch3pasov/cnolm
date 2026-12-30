-- A local player with real Roblox GUI instances. Supply the signals,
-- render clock and services that only exist in a running client.
local r=require("@lune/roblox")
local fs=require("@lune/fs")
local luau=require("@lune/luau")
local V=r.Vector2.new
local dim=V(846,390)
local time,delayed=0,{}
local function nop() end
local function signal()
	local callbacks={}
	return {
		Connect=function(_,callback) table.insert(callbacks,callback) end,
		Fire=function(_,...)
			for _,f in callbacks do f(...) end
		end,
		Wait=nop,
	}
end
local events={}
local function event(obj,key)
	local hooks=events[obj] or {}
	events[obj]=hooks
	hooks[key]=hooks[key] or signal()
	return hooks[key]
end
for class,names in {
	GuiButton={"Activated","MouseButton1Down","MouseButton1Up"},
	GuiObject={"InputBegan","MouseEnter","MouseLeave"},
	InputAction={"Pressed","Released"}, BindableEvent={"Event"}, Instance={"Destroying"},
} do
	for _,key in names do r.implementProperty(class,key,function(obj) return event(obj,key) end) end
end
r.implementMethod("Instance","GetPropertyChangedSignal",event)
r.implementMethod("Instance","GetAttributeChangedSignal",event)
r.implementMethod("Instance","WaitForChild",function(o,name) return assert(o:FindFirstChild(name),name) end)
r.implementMethod("EditableImage","WritePixelsBuffer",nop)
local function instance(class,name,parent)
	local x=r.Instance.new(class)
	if x:IsA("GuiBase2d") then x.AbsoluteSize=dim x.AbsolutePosition=V(0,0) end
	if name then x.Name=name end
	if parent then x.Parent=parent end
	return x
end
local pg=instance("PlayerGui")
local rs=instance("Folder")
local race=instance("Folder","Race",rs)
local release=instance("StringValue","CNOLMRelease",rs)
release:SetAttribute("ClientOpening","done")
local pre=signal()
local uis={PreferredInput=r.Enum.PreferredInput.Touch,GetFocusedTextBox=nop,GetConnectedGamepads=function() return {} end}
for _,key in {"WindowFocused","WindowFocusReleased","InputBegan","InputChanged","InputEnded","TouchStarted","TouchMoved",
	"TouchEnded","GamepadConnected","GamepadDisconnected","TextBoxFocused"} do uis[key]=signal() end
local reset,attempts=nil,0
local core={SetCoreGuiEnabled=nop,SetCore=function(_,name,value)
	assert(name=="ResetButtonCallback")
	attempts+=1
	if attempts==1 then error("Core is warming up") end
	reset=value
end}
local services={Players={LocalPlayer={WaitForChild=function() return pg end}},
	UserInputService=uis,ReplicatedStorage=rs,GuiService={MenuOpened=signal(),TopbarInset=r.Rect.new(120,0,846,58)},
	StarterGui=core,RunService={PreRender=pre}}
local modules={}
local env={
	Instance={new=instance},script={Parent=race},workspace={},game={GetService=function(_,k) return assert(services[k],k) end},
	require=function(item) return assert(modules[item.Name],item.Name) end,
	Random={new=function() return {NextInteger=function()return 51 end} end},
	task={defer=function(cb,...) cb(...) end,wait=nop,delay=function(dt,cb)table.insert(delayed,{time+dt,cb})end},
	os={clock=function()return time end},time=function()return time end,
}
for _,k in {"UDim","UDim2","Vector2","Vector3","CFrame","Color3","ColorSequence","ColorSequenceKeypoint","Enum","Content"} do env[k]=r[k] end
local function run(path,extra)
	return luau.load(fs.readFile(path)..(extra or ""),{environment=env,debugName=path})()
end
local function insert(name,value)
	instance("ModuleScript",name,race)
	modules[name]=value or run("src/Race/"..name..".luau")
end
for _,name in {"Widget","TouchLayout","InputModel","TitleMotion","TouchActions","VCR"} do insert(name) end
local S=r.UDim2.fromScale
local function rect(parent,x,y,w,h,col)
	return modules.Widget("Frame",parent,{Position=S(x,y),Size=S(w,h),BackgroundColor3=col})
end
local function label(parent,text)
	return modules.Widget("TextLabel",parent,{Text=text})
end
local display={ui=modules.Widget,rect=rect,label=label}
function display.new(bg)
	return {root=instance("Frame","Screen",bg),finish={enabled=true},fx={hud={ending=true}},
		fixed=nop,draw=nop,sample=nop,destroy=nop,composite={unloadStation=nop}}
end
insert("Display",display)
local image=instance("EditableImage")
local bytes=buffer.create(8*192*192*4)
insert("Media",{new=function()return {load=function() return image end,buffer=function() return bytes end,index={},release=nop,destroy=nop}end})
insert("TubeFrame",{title=function()return {draw=nop}end})
insert("TitleData",{})
for _,name in {"Options","Title","Controls"} do insert(name) end
-- The public checkout does not carry the authored courses. Load the
-- actual result logic and reticle code, replacing the level builders.
for _,name in {"Impact","Hull","Reward","Spark","Obstacles","Chassis","Dancer","Lessons","PlayerRandom","Chase"} do
	insert(name,{})
end
for _,name in {"Defeat","Road","Boost","RenderPose"} do insert(name) end
local sim=run("src/Race/Simulation.luau")
local function match(_,n)
	local o=setmetatable({phase="race",players={{points=5,lives=4,charge=.6},{points=2,lives=1}},time=0,road={},ticks=0,n=n},{__index=sim})
	function o:tick() self.ticks+=1 self.time+=1/60 end
	return o
end
insert("Simulation",{new=match,animation=nop,dt=1/60})
insert("Finish",{seconds=2})
insert("Courses",{[0]={module="Tutorial"},[1]={module="First",name="First",label="First"},[2]={module="Last",label="Last"}})
insert("First",{})
modules.Road.new=function()return {} end
insert("Art",{prepare=nop,unload=nop,course=nop,refresh=nop})
local pausedAudio,holds=0,0
insert("Audio",{room=nop,title=function(held) if held then holds+=1 end end,
	pause=function() pausedAudio+=1 end,update=nop,fixed=nop,configure=nop})
for _,name in {"Flight","Wake","Vapour","Boarding"} do insert(name,{}) end
insert("Detail",{new=function()return {reset=function()return false end,lane=nop,advance=function()return .01 end,
	restart=nop,focus=nop,observe=nop,choose=nop}end})
insert("FilmOutput",{new=function() return {set=nop,draw=nop,newLounge=nop} end})
local opened
insert("StoryPlayer",{cancel=nop,new=function(gui,controls,settings,scene,level,n,device,ids,saved,course)
	opened={level=level,scene=scene,ids=ids,saved=saved,n=n}
	local state={scene=scene,count=n,actors={{mode="walk"}},party=function()return ids end}
	controls:start(n,device)
	controls:room(state)
	return {state=state,save=saved,view={root=instance("Frame","Room",gui),hud={}},pulses={},step=function(self) return self.next end,
		destroy=function(self) self.view.root:Destroy() end}
end})
local u=run("src/Ride.client.luau",[[
return {title=title,controls=controls,tools=tools,gui=gui,open=openRoom,load=loadStage,
	state=function()return sim,front,acc end,key=key,draw=drawRace,press=phonePress}
]])
local function frame(dt)
	time+=dt
	for i=#delayed,1,-1 do
		if delayed[i][1]<=time then table.remove(delayed,i)[2]() end
	end
	pre:Fire(dt)
end
local title,controls,shortcut=u.title,u.controls,u.tools
frame(2)
assert(title.visible and title.art and not title.settings.vanilla and attempts==2 and reset==false)
assert(#title.opts.rows[2]==5 and not shortcut:FindFirstChild("Restart"))
u.load(1,1,"touch",nil,{ids={4}})
frame(.053)
assert(reset==u.gui.ResetRun and shortcut.Visible)
assert(u.gui:GetAttribute("Phase")=="Race" and controls.active)

-- Exercise the on-screen touch stick and the two independent clocks.
local rider,_,rest=u.state()
local menu=shortcut.Menu
local steer=controls.surfaces[1]
local function touch(x,y)
	return {UserInputType=r.Enum.UserInputType.Touch,Position=r.Vector3.new(x,y,0)}
end
local function layout(center,diameter)
	local size=V(diameter,diameter)
	for _,v in {steer.disk,steer.left} do
		v.AbsoluteSize=size
		v.AbsolutePosition=center-size*.5
	end
	steer.jump.AbsolutePosition=V(735,218)
	steer.dive.AbsolutePosition=V(665,298)
	steer.jump.AbsoluteSize=V(98,98)
	steer.dive.AbsoluteSize=V(82,82)
end
layout(V(144,276),140)
local finger=touch(144,276)
uis.TouchStarted:Fire(finger)
finger.Position=r.Vector3.new(200,276,0)
uis.TouchMoved:Fire(finger)
assert(controls.model:read(1).x==1 and next(controls.fingers))
menu.Activated:Fire()
assert(shortcut.Confirm.Visible and not title.visible and controls.active)
frame(2.3)
assert(not shortcut.Confirm.Visible and not title.visible)
menu.Activated:Fire()
assert(shortcut.Confirm.Text=="TAP AGAIN FOR MENU" and not title.visible)
local ticks=rider.ticks
local _,_,fraction=u.state()
local slots=controls.model.slots
menu.Activated:Fire()
assert(title.visible and title.onResume and title.resumeLabel.Visible and not title.playArt.Visible)
assert(not controls.active and not next(controls.fingers) and reset==false)
for _=1,60 do frame(1/60) end
assert(title.newGame.Visible and u.state()==rider and rider.ticks==ticks)
local onlineOpens=0
title.onCoop=function() onlineOpens+=1 end
title:layout()
title:opacity(.35,0)
assert(title.onlineButton.Visible and math.abs(title.onlineFace.BackgroundTransparency-.65)<.001)
title:opacity(1,0)
title:highlight(2)
title:key("DPadDown",true)
assert(title.outline[4].Enabled and not title.outline[3].Enabled)
title:key("ButtonA",true)
assert(onlineOpens==1 and title.onResume and u.state()==rider)
title:highlight(3)
title:key("Down")
assert(title.outline[3].Enabled and not title.outline[4].Enabled)
title.onlineButton.Activated:Fire()
assert(onlineOpens==2 and title.onResume and u.state()==rider)
title.onCoop=nil
title:opacity(1,0)
assert(not title.onlineButton.Visible)
assert(pausedAudio==1 and holds>0)
title.newGame.Activated:Fire()
assert(title.newGame.Text=="END CURRENT RUN?" and not title.starting)
title.optionsButton.Activated:Fire()
frame(1)
assert(title.open and not title.newGame.Visible and title.newGame.Text=="NEW GAME")
local settings=title.settings
local options=title.opts
local flag=options.rows[2][5]
assert(flag.flag=="vanilla" and not flag.check.Visible)
flag.face.Activated:Fire()
assert(settings.vanilla and flag.check.Visible)
options.rows[1][2].face.Activated:Fire()
assert(not settings.vanilla and not flag.check.Visible and title.settings==settings)
flag.face.Activated:Fire()
for _,size in {V(320,568),V(844,390),V(506,295),V(768,1024),V(1920,1080)} do
	title.root.AbsoluteSize=size
	title:layout()
	assert(options.root.Size.X.Offset*options.scale.Scale<=size.X-23)
	local middle=options.root.Position.Y.Scale*size.Y
	local half=options.root.Size.Y.Offset*options.scale.Scale*.5
	assert(middle-half>=57.99 and middle+half<=size.Y-12.99)
	local last=0
	for _,b in options.rows[2] do
		assert(b.face.Position.X.Offset>=last and b.face.Size.X.Offset*options.scale.Scale>=44)
		assert(b.face.Size.Y.Offset*options.scale.Scale>=44)
		for _,line in b.lines do
			assert(line.holder.Position.Y.Offset>b.face.Box.Position.Y.Offset+b.face.Box.Size.Y.Offset)
		end
		last=b.face.Position.X.Offset+b.face.Size.X.Offset
		assert(last<512)
	end
end
options.rows[1][1].face.Activated:Fire()
frame(1)
assert(not title.open and title.newGame.Visible)
title.playButton.Activated:Fire()
local same,_,remaining=u.state()
assert(same==rider and rider.ticks==ticks and remaining==fraction)
assert(controls.active and controls.model.slots==slots and controls.model:read(1).x==0)
assert(not title.visible and reset==u.gui.ResetRun and settings.vanilla and shortcut.Visible)
frame(.02)
assert(rider.ticks>ticks)
reset.Event:Fire()
assert(u.state()~=rider and u.state().ticks==0 and not title.visible)
print("PASS Menu timeout, two taps, frozen match, Options, Resume, input cleanup and native reset callback")

-- The same rider can have the very same wind gain on return. Resume
-- must restore that gain without playing a new track or a respawn cue.
local Score=require("../src/Race/Score")
for n=1,2 do
	local sent={}
	local score=Score.new(function(s) table.insert(sent,s) end,{},true)
	local run={road={level=3},time=2,phase="race",players={}}
	for i=1,n do run.players[i]={mode="station",respawns=1} end
	score:step(run,0)
	for _,p in score.mix.players do p.wind=.5 end
	score.mix.last=-1
	score:step(run,.1)
	local live=sent[#sent]
	assert(live:find("50000"))
	table.clear(sent)
	score:pause()
	score:keep(6)
	score:step(run,6.1)
	assert(#sent==3 and sent[1]=="ride"..string.rep(" 0,0,0,0,100000",n))
	assert(sent[2]=="keep 3 10 10" and sent[3]==live)
end
print("PASS One- and two-rider pause preserves the music and restores motion sound without a new spawn")

-- TouchStarted before the one-second threshold cannot advance on release.
assert(u.press.Parent.ScreenInsets==r.Enum.ScreenInsets.None and not u.press.Parent.ClipToDeviceSafeArea)
assert(u.press.Parent.Parent==pg and u.press.Parent.DisplayOrder>u.gui.DisplayOrder)
local function begin(target,input) target.InputBegan:Fire(input) end
local function finish(target,input) target.Activated:Fire(input,1) end
local edges={V(-54,2),V(-54,388),V(897,2),V(897,388)}
local hint=u.gui.RetryHint
local current=u.state()
current.phase,current.finished="lost",1
u.draw(0)
assert(settings.vanilla and not hint.Visible)
settings.vanilla=false
settings.hints=false
u.draw(0)
assert(not hint.Visible)
settings.hints=true
uis.PreferredInput=r.Enum.PreferredInput.KeyboardAndMouse
controls.usingPad=false
controls.model.last[1]="keyboard"
assert(controls.model:bind(1,5,"Space"))
u.draw(0)
assert(hint.Visible and hint.Text:find("SPACE"))
assert(controls.model:bind(1,5,"C"))
controls.model.last[1]="gamepad"
u.draw(0)
assert(hint.Text:find("[A]",1,true))
controls.model.last[1]="touch"
uis.PreferredInput=r.Enum.PreferredInput.Touch
print("PASS Continue prompt matches keyboard remaps and pad, respects Vanilla and Hints")
for _,phase in {"lost","won"} do
	for corner,p in edges do
		local run=u.state()
		run.phase,run.finished=phase,59/60
		run.winner=if phase=="won" then 1 else nil
		u.draw(0)
		assert(not u.press.Visible and not shortcut.Visible and not controls.touch.Visible)
		assert(not hint.Visible)
		local held=touch(p.X,p.Y)
		begin(u.press,held)
		run.finished=60/60
		u.draw(0)
		assert(u.press.Visible and u.press.Size==S(1,1) and u.press.Position==S(.5,.5))
		assert(hint.Visible==(phase=="lost"))
		if phase=="lost" then assert(hint.Text=="TAP ANYWHERE TO CONTINUE") end
		finish(u.press,held)
		assert(u.state()==run and run.phase==phase)
		local tap=touch(p.X,p.Y)
		begin(u.press,tap)
		finish(u.press,tap)
		if phase=="lost" then
			assert(u.state()~=run and u.state().phase=="race")
		else
			assert(u.state()==run and run.phase=="advance")
			if corner==#edges then
				run.departure=2
				u.draw(0)
				assert(opened.scene=="Station" and opened.level==2 and opened.ids[1]==4)
				assert(opened.saved[1].points==5 and opened.saved[1].lives==4)
			else
				u.load(1,1,"touch",nil,{ids={4}})
			end
		end
	end
end
print("PASS Fresh taps in all four corners after one second, stale touch rejected, guest and scores carried")
local _,station=u.state()
station.next="Pause"
frame(.01)
frame(.3)
assert(title.visible and not station.view.root.Visible)
u.key("M")
local _,after=u.state()
assert(station==after and station.view.root.Visible)
reset.Event:Fire()
local _,again=u.state()
assert(again~=station and opened.scene=="Station" and opened.ids[1]==4 and opened.saved[1].lives==4)
again.next="Pause"
frame(.01)
frame(.3)
title.newGame.Activated:Fire()
assert(not title.starting)
title.newGame.Activated:Fire()
frame(1.2)
assert(opened.scene=="Lounge" and not title.visible and not opened.ids)
local _,bar=u.state()
reset.Event:Fire()
local _,fresh=u.state()
assert(fresh~=bar and fresh.state.scene=="Lounge")
print("PASS Retained station, native station and bar reset, separate confirmation to discard the run")
local skips=0
local skip=modules.TouchActions.new(pg,"Skip",function() skips+=1 end)
skip.Visible=true
skip.Skip.Activated:Fire()
assert(skip.Confirm.Text=="TAP AGAIN TO SKIP" and skips==0)
skip:SetAttribute("End",true)
event(skip,"End"):Fire()
assert(not skip.Confirm.Visible)
skip.Skip.Activated:Fire()
assert(skips==0 and skip.Confirm.Text=="TAP AGAIN FOR MENU")
skip.Skip.Activated:Fire()
assert(skips==1 and not skip.Confirm.Visible)
skip.Skip.Activated:Fire()
skip.Visible=false
event(skip,"Visible"):Fire()
assert(not skip.Confirm.Visible and skips==1)
print("PASS Double-tap finale, changed action and visibility clear stale confirmations")

-- Feed real on-screen gestures through the same dead zone and 60 Hz
-- filter as a gamepad. Also check the ray that the renderer presents.
local Boost,RenderPose=modules.Boost,modules.RenderPose
local v,c=r.Vector3,r.CFrame
controls:start(1)
layout(V(144,276),140)
local stick=touch(144,276)
uis.TouchStarted:Fire(stick)
local function target(x,y)
	stick.Position=v.new(144+x*56,276-y*56,0)
	uis.TouchMoved:Fire(stick)
	return controls.model:read(1)
end
for _,ground in {true,false} do
	local p={mode="ride",flight={cf=c.identity},pos=v.zero,vel=-v.zAxis*20,frame={f=-v.zAxis,u=v.yAxis,r=v.xAxis},
		ground=ground,aimX=0,aimY=0,boostTime=0,respawns=1}
	local pose=RenderPose.new()
	pose:capture(p,nil,0)
	for tick=1,12 do
		Boost.move(p,target(1,0),1/60,true)
		pose:capture(p,nil,tick/60)
		for half=1,2 do
			pose:sample(p,half/120)
			local aim=pose.ray.LookVector
			local x=(tick-1+half*.5)/12
			local angle=math.atan2(aim.X,-aim.Z)
			assert(math.abs(angle-math.atan(x/(if ground then 2 else 1)))<1e-5)
		end
	end
end
print("PASS 200 ms touch steering and 120 Hz rendering on ground and in air")
-- Captures stay outside the code-only checkout. A developer with local
-- Windows fixtures can also replay the complete stick sweeps.
local dir="tests/reference/stick/stick"
if fs.isFile(dir..".csv") then
	local maximum,delta,total=0,0,0
	for _,key in {"","-turn","-boost","-brake"} do
		local aim={aimX=0,aimY=0}
		for line in fs.readFile(dir..key..".csv"):gmatch("[^\r\n]+") do
			if not tonumber(line:sub(1,1)) then continue end
			local values=line:split(",")
			local input=target(tonumber(values[2]),tonumber(values[3]))
			maximum=math.max(maximum,math.abs(input.x-tonumber(values[6])),math.abs(input.y-tonumber(values[7])))
			total+=1
			if key~="" then
				delta=math.max(delta,math.abs(aim.aimX-tonumber(values[10])),math.abs(aim.aimY-tonumber(values[11])))
				Boost.move(aim,input,1/60,true)
			end
		end
	end
	print("Touch vs Windows",total,maximum,delta)
	assert(total==2814 and maximum<.000005 and delta<.000005)
end
uis.TouchEnded:Fire(stick)
assert(controls.model:read(1).x==0 and not next(controls.fingers))

-- Exercise the actual prompt path, including a touch device that has
-- switched to a gamepad, and both variants of the low-memory fallback.
for _,name in {"PressStart","Roster","Rotation","IntroClock","Story","StoryCamera","RoomPrompt","OverlayView"} do insert(name) end
for _,name in {"Meter","Tombstone","LocalMeshes"} do insert(name,{}) end
insert("StoryHUD")
local function testSolo()
	local model=modules.InputModel.new()
	model:start(1,{})
	local left,right=modules.PressStart.new(),modules.PressStart.new()
	left.join,right.join=1,1
	local st={actors={{mode="join"}},count=1,clear=0,time=1,bar={overlay={left,right}}}
	local group={pivot={0,1},child={0,1},items={
		{"PRESS",0,0,0,.75,.2,.06},{"BackSeparator",0,0,.3,.75,.01,.06},
		{"A",0,5,.33,.75,.06,.05},{"Key",0,5,.22,.75,.07,.07,.5,.5},
		{"TO JOIN",0,0,0,.83,.4,.1},
	}}
	local art={views={["TO JOIN"]={group,group}},atlas={},hot={1,1,1},cold={1,0,1}}
	local layer=instance("Frame")
	local function pane(i) return modules.OverlayView.new(layer,art,i,nop) end
	local s={base=layer,join=true,panel=pane(1),spare=pane(2)}
	local hud=setmetatable({model=model,views={s}},modules.StoryHUD)
	hud:draw(1,st,true)
	local first=s.panel.root["TO JOIN"]
	assert(s.panel.root.Visible and first.A.Visible and first.PRESS.Visible)
	assert(not first.Key.Visible and not first.BackSeparator.Visible and not first["TO JOIN"].Visible)
	assert(not s.spare.root.Visible)
	hud:draw(1,st,false)
	assert(first.Key.Visible and first.BackSeparator.Visible and first["TO JOIN"].Visible and s.spare.root.Visible)
	model.handheld=true
	hud:draw(1,st,false)
	assert(not first.Key.Visible and not s.spare.root.Visible)
	s.panel,s.spare=nil,nil
	s.prompt=modules.RoomPrompt.new(layer,nil,nop,false)
	s.other=modules.RoomPrompt.new(layer,nil,nop,true)
	hud:draw(1,st,true)
	assert(s.prompt.root.Visible and not s.prompt.upper.Visible and not s.other.root.Visible)
	model.handheld=false
	hud:draw(1,st,false)
	assert(s.prompt.upper.Visible and s.other.root.Visible)
	for _,d in {V(749,401),V(844,390),V(568,320),V(1024,768),V(360,640)} do
		local x,y=modules.TouchLayout.prompt(d.X,d.Y,false)
		local a,_,b,size=modules.TouchLayout.buttons(d.X,d.Y,1,1)
		assert(x==a+size*.5 and y<b-size-14 and y>50)
		local l,r,base,edge,jx,jy,dx,dy=modules.TouchLayout.controls(d.X,d.Y,1,1,2)
		assert((V(jx,jy)-V(dx,dy)).Magnitude>.565)
		assert(base-edge+edge*(jy-.315)>50 and base+edge*(dy+.25-1)<=d.Y)
		if d.X>d.Y then
			assert(l+.94*edge<d.X*.23 and r-(1-dx+.25)*edge>d.X*.77)
			assert(edge>=110 and edge<=size)
		else
			assert(l==a and base==b and edge==size)
		end
	end
end
testSolo()
print("PASS Solo phone prompts, gamepad change, desktop second join and fallback")

local function onlineMenu()
	insert("CoopMenu")
	local root=instance("ScreenGui")
	local chosen
	local menu=modules.CoopMenu.new(root,function(action) chosen=action end)
	local initial={{"quick","QUICK MATCH"},{"host","INVITE A FRIEND"},{"back","BACK"}}
	local offer=table.clone(initial)
	table.insert(offer,1,{"join","JOIN FRIEND"})
	menu:show("ONLINE CO-OP","",initial)
	menu:key("DPadDown")
	assert(menu.selected==2)
	local second=menu.buttons[2].face
	second.InputBegan:Fire({UserInputType=r.Enum.UserInputType.Touch})
	menu:show("ONLINE CO-OP","",offer,nil,false,true)
	second.Activated:Fire()
	assert(not chosen and menu.selected==3)
	menu:key("ButtonA")
	assert(chosen=="host")
	menu:key("Down")
	menu:key("Return")
	assert(chosen=="back")
	menu:key("Tab")
	assert(menu.selected==1)
	menu:show("ONLINE CO-OP","",initial,nil,false,true)
	assert(menu.selected==3 and not menu.buttons[4].face.Visible)
	for _,size in {V(749,401),V(568,320),V(356,768)} do
		root.AbsoluteSize=size
		menu:show("ONLINE CO-OP","",offer)
		assert(menu.selected==1 and menu.buttons[4].face.Visible)
		local mid=size.Y*.5+menu.card.Position.Y.Offset
		local half=menu.scale.Scale*menu.card.Size.Y.Offset*.5
		assert(mid-half>=61.99 and mid+half<=size.Y-9.99)
	end
	root:Destroy()
end
onlineMenu()
print("PASS Friend offer during a tap, gamepad focus, expiration and phone layout")

local function stationIds()
	local places={{1,0,0},{2,0,0},{3,0,0}}
	local meta={avatar=places,portrait=places,land=places,rest=places,miniLook={0,0,0}}
	local index={catalog=meta,Lounge={stools={}},Station={surfaces={}}}
	for _,ids in {{4},{2,4},{4,2},{4,1},{3,4}} do
		local state=modules.Story.new(index,"Station",1,#ids,ids)
		local party=state:party()
		for i,id in ids do assert(party[i]==id) end
		if #ids==2 then assert(state.actors[1].pos~=state.actors[2].pos) end
		assert(modules.Roster.motion(4,state.meta)==(if table.find(ids,2) then 1 else 2))
		assert(#meta.avatar==3 and state.meta~=meta)
	end
	local bar=modules.Story.new(index,"Lounge",1,1)
	assert(bar.meta==meta and #bar.meta.avatar==3)
end
stationIds()
print("PASS Avatar identity and separate station positions in either desktop slot")

-- A setting change can land before or after the delayed lens swap. Keep
-- this regression independent of the private character and camera clips.
local function retirePortrait()
	for _,name in {"LoungeDynamics","RoomCollision","LoungeContact","BarStools"} do insert(name,{}) end
	for _,name in {"HandsetMotion","BarLens","LoungeWalker","Bar"} do insert(name) end
	local Bar,Lens=modules.Bar,modules.BarLens
	local CF=r.CFrame.new
	local slots={{1,0,0},{2,0,0},{3,0,0}}
	local meta={avatar=slots,portrait=slots,land=slots,rest=slots,look={0,0,0}}
	local bank={index={PhoneWorld={},Hand={glass=1,screen={{1,1}},scale=1}}}
	function bank:clip()
		return {info={count=1},frame=function() return {CF()} end}
	end
	for _,seeing in {1,4} do
		local data={initial={0,0,0},people={}}
		for i,slot in slots do data.people[i]={pose=slot,frame=slot,height=1} end
		local p={mode="pick",index=1,joined=0,lastId=seeing,id=if seeing==1 then 4 else 1}
		p.choice=p.id
		local st={meta=meta,actors={p},time=2,frames=120}
		local lens=Lens.new(meta,data,bank)
		local bar=setmetatable({state=st,props=data,available={1,2,3},guests={},lens=lens},Bar)
		bar:addAvatar()
		bar:addAvatar()
		assert(#bar.available==4 and #st.meta.avatar==4 and #meta.avatar==3)
		local q=lens.ports[1]
		q.id,q.current=seeing,CF()
		lens:swipe(p,st.frames)
		assert(q.queued and #q.pending==1)
		assert(bar:removeAvatar() and not bar:removeAvatar())
		assert(p.id==1 and p.choice==1 and not p.lastId and q.id==1)
		assert(not q.queued and #q.pending==0 and q.previous==q.eye)
		assert(st.meta==meta and not data.people[4] and not bar.guests[4] and not lens.people[4])
		bar:addAvatar()
		assert(table.remove(bar.available,4)==4)
		assert(not bar:removeAvatar() and st.meta.avatar[4] and lens.people[4])
	end
end
retirePortrait()
print("PASS Restore the original cast on both sides of a swipe, retain a selected outfit")

-- No authored artwork is needed to check the actual low-memory overlay.
-- A rebound SPACE once looked like a vertical line on a blank key.
do
	insert("LessonClips",{zones={},clips={Boost={
		base={{0,0,0,0,0,400,380}},
		keyboard={{5,0,0,0,0,70,65},{1,0,80,0,0,52,48}},
		gamepad={{5,0,0,0,0,74,62},{0,0,80,0,0,72,72}},
	}}})
	modules.Lessons=run("src/Race/Lessons.luau")
	local view=run("src/Race/LessonView.luau")
	local v=setmetatable({root=instance("Frame"),shared={}},view)
	v:set("Boost","keyboard",modules.InputModel.defaults[1])
	assert(v.pieces[5].face.KeyLetter.Text=="C" and v.pieces[5].w==70)
	local earlier=v.content
	v:set("Boost","keyboard",{"Left","Right","Up","Down","Space","V"})
	assert(earlier.Parent==nil and v.pieces[5].face.KeyLetter.Text=="SPACE")
	assert(v.pieces[5].w>120 and v.pieces[1].w==52 and v.pieces[1].face.KeyLetter.Text=="←")
	for _,device in {"gamepad","touch"} do
		v:set("Boost",device)
		assert(v.pieces[0] and v.pieces[5].face.TextLabel.Text=="A")
		if device=="touch" then assert(v.pieces[5].w==v.pieces[5].h) end
	end
	v.root:Destroy()
end
print("PASS Training fallback keycaps, remapped spacebar and keyboard to gamepad to touch")
