local Players=game:GetService("Players")
local RS=game:GetService("ReplicatedStorage")
local UIS=game:GetService("UserInputService")
local StarterGui=game:GetService("StarterGui")
local Run=game:GetService("RunService")
local race=RS:WaitForChild("Race")
local Road=require(race:WaitForChild("Road"))
local Audio=require(race:WaitForChild("Audio"))
local Sim=require(race:WaitForChild("Simulation"))
local Flight=require(race:WaitForChild("Flight"))
local Wake=require(race:WaitForChild("Wake"))
local Vapour=require(race:WaitForChild("Vapour"))
local Display=require(race:WaitForChild("Display"))
local Art=require(race:WaitForChild("Art"))
local Courses=require(race:WaitForChild("Courses"))
local Controls=require(race:WaitForChild("Controls"))
local Finish=require(race:WaitForChild("Finish"))
local Defeat=require(race:WaitForChild("Defeat"))
local TouchLayout=require(race:WaitForChild("TouchLayout"))
local Title=require(race:WaitForChild("Title"))
local StoryPlayer=require(race:WaitForChild("StoryPlayer"))
local Boarding=require(race:WaitForChild("Boarding"))
local Input=require(race:WaitForChild("InputModel"))
local ui,label,rect=Display.ui,Display.label,Display.rect
local S=UDim2.fromScale
local rgb=Color3.fromRGB
local ink,mint,pink,gold,white=rgb(24,10,28),rgb(163,254,87),rgb(248,0,151),rgb(255,203,77),rgb(255,247,232)
local mono=Enum.Font.RobotoMono
local detail=require(race:WaitForChild("Detail")).new()
UIS.WindowFocused:Connect(function() detail:focus(true) end)
UIS.WindowFocusReleased:Connect(function() detail:focus(false) end)
local gui=ui("ScreenGui",Players.LocalPlayer:WaitForChild("PlayerGui"),{Name="CNOLM",IgnoreGuiInset=true,
	ResetOnSpawn=false,DisplayOrder=5,ZIndexBehavior=Enum.ZIndexBehavior.Sibling})
pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All,false) end)
local bg=rect(gui,0,0,1,1,ink)
bg.Name="RaceViews"
bg.ZIndex=0
local film=require(race:WaitForChild("FilmOutput")).new(gui,bg)
local function button(parent,text,x,y,w,h,color,fg)
	local b=ui("TextButton",parent,{Name=text,Text="",Size=S(w,h),Position=S(x,y),Selectable=false,BackgroundColor3=color,BorderSizePixel=0})
	local l=label(b,text,.04,.13,.92,.74,fg or white,mono)
	l.TextStrokeTransparency=1
	ui("UICorner",b,{CornerRadius=UDim.new(0,4)})
	return b,l
end
local outcome=rect(gui,0,0,1,1,ink,.37)
outcome.Name="Results"
local status=label(outcome,"",.06,.313,.88,.15,mint,mono)
local total=label(outcome,"",.1,.495,.8,.06,white,mono)
local again,nextLabel=button(outcome,"Continue",.29,.635,.42,.081,pink)
local retryHint=ui("TextLabel",gui,{Name="RetryHint",Visible=false,AnchorPoint=Vector2.new(.5,1),
	Position=S(.5,.987),Size=S(.82,.061),Font=mono,TextScaled=true,Text="",
	BackgroundColor3=ink,BackgroundTransparency=.1,TextColor3=mint,BorderSizePixel=0,ZIndex=4})
ui("UISizeConstraint",retryHint,{MaxSize=Vector2.new(380,36)})
ui("UITextSizeConstraint",retryHint,{MaxTextSize=20})
ui("UIPadding",retryHint,{PaddingTop=UDim.new(.10,0),PaddingBottom=UDim.new(.10,0),
	PaddingLeft=UDim.new(.03,0),PaddingRight=UDim.new(.03,0)})
local pause
local tools=require(race:WaitForChild("TouchActions")).new(gui,"Menu",function() pause() end)
local reset=ui("BindableEvent",gui,{Name="ResetRun"})
-- The film extends under the notch margins. Let a fresh result tap
-- reach those edges as well, while leaving the controls in safe bounds.
local resultLayer=ui("ScreenGui",gui.Parent,{Name="CNOLMResults",ScreenInsets=Enum.ScreenInsets.None,
	ClipToDeviceSafeArea=false,ResetOnSpawn=false,DisplayOrder=gui.DisplayOrder+1})
gui.Destroying:Connect(function() resultLayer:Destroy() end)
local phonePress=ui("TextButton",resultLayer,{Name="PhoneContinue",Text="",BackgroundTransparency=1,
	AnchorPoint=Vector2.new(.5,.5),Size=S(1,1),Position=S(.5,.5),ZIndex=4,Selectable=false,Visible=false})
local whiteout=rect(gui,0,0,1,1,Color3.new(1,1,1))
whiteout.Name="Whiteout"
whiteout.ZIndex=5
whiteout.Visible=false
local curtain=rect(gui,0,0,1,1,Color3.new())
curtain.Name="Transition"
curtain.ZIndex=6
local waiting=label(curtain,"",.07,.46,.86,.075,white,mono)
local sim,stage,party,starter,title,controls,online
local function linked()
	return online and online.id and online
end
local front,campaign,drawRace,departed
local screens={}
local function releaseRoom(room)
	if room.station then
		for _,d in screens do
			d.stationEye,d.stationFov,d.station=nil,nil,nil
			d.composite:unloadStation()
		end
	end
	room:destroy()
end
local function closeRoom()
	if departed then releaseRoom(departed) departed=nil end
	if front then
		if front.station then Audio.update(front.station.sim,true) end
		releaseRoom(front)
		front=nil
	end
end
local acc=0
local busy=false
local road
-- A visible first pose can precede the road texture by one render.
-- Keep the loading screen through that upload. Two lanes also need
-- time for the second viewport. Retries reuse the visible stage.
local function reveal(passes)
	if not curtain.Visible then return end
	curtain.BackgroundTransparency=.008
	local frames=passes or (if #screens==2 then 4 else 3)
	for _=1,frames do Run.PreRender:Wait() end
	curtain.Visible=false
	curtain.BackgroundTransparency=0
end
local function hideResult()
	outcome.Visible=false
	retryHint.Visible=false
	phonePress.Visible=false
	whiteout.Visible=false
end
local function clearViews()
	for _,d in screens do d:destroy() end
	table.clear(screens)
end
-- There is no Workspace character. Let the native confirmation dialog
-- dispatch to this cabinet instead. CoreScripts can register after Ride.
local registration=0
local function setPhase(name)
	registration+=1
	local version=registration
	local enabled=name=="Race" or name=="Station" or name=="Lounge"
	task.defer(function()
		for _=1,40 do
			if version~=registration or not gui.Parent then return end
			if pcall(StarterGui.SetCore,StarterGui,"ResetButtonCallback",if enabled then reset else false) then return end
			task.wait(.25)
		end
		warn("CNOLM | Reset Character callback unavailable")
	end)
	gui:SetAttribute("Phase",name)
	gui:SetAttribute("Course",stage)
	gui:SetAttribute("Players",party)
end

-- One invisible, single-use lounge per visit to the menu. Leave the
-- small-device budget and the live race pool alone.
local lounge
local function prepareLounge()
	if not lounge and title.settings.full and not race:GetAttribute("Compact") then
		lounge=StoryPlayer.preload(gui,controls,title.settings)
	end
end
local function discardLounge()
	StoryPlayer.cancel(lounge)
	lounge=nil
end
local function home()
	if busy then return end
	if linked() then online:fault() return end
	busy=true
	local fromTrack=road~=nil
	controls:stop()
	closeRoom()
	campaign=nil
	if sim then Audio.update(sim,true) end
	clearViews()
	Art.unload(true)
	sim,road=nil,nil
	hideResult()
	tools.Visible=false
	curtain.Visible=false
	film:set(false)
	title:show()
	if not title.art and lounge then
		-- Menu art takes priority over a speculative allocation.
		discardLounge()
		title:hide()
		title:show()
	elseif title.art and not fromTrack then prepareLounge() end
	setPhase("Title")
	busy=false
end

local function configure(settings,action)
	if not action then
		local ok,level=pcall(function()
			return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
		end)
		settings.full=detail:reset(if ok then level else nil) and not race:GetAttribute("Compact")
	elseif action=="full" then detail:choose() end
	if lounge and (settings.full~=lounge.options.full or settings.vhs~=lounge.options.vhs
		or settings.vanilla~=lounge.options.vanilla) then
		discardLounge()
	end
	Audio.configure(settings,action)
end
local function build(level,n)
	local full,film=title.settings.full,title.settings.vhs
	if road and road.level==level and #screens==n and road.builtFull==full and road.builtFilm==film then return end
	clearViews()
	if not road or road.level~=level then
		local data=require(assert(race:FindFirstChild(Courses[level].module),"Missing "..Courses[level].name))
		road=Road.new(data)
		road.level=level
		road.label=Courses[level].label
	end
	road.options=title.settings
	if linked() then road.edgeSeed=online.seed end
	if road.shown then Art.refresh(road) end
	Art.prepare(road,n)
	local groups=Art.course(road)
	for i=1,n do screens[i]=Display.new(bg,road,groups,i) end
	road.builtFull,road.builtFilm=full,film
	road.shown=true
end
local function match(level,n,saved,station)
	local seed=if linked() then online.seed else Random.new():NextInteger(1,2147483646)
	local animation,random=Sim.animation(seed,if linked() then 0 else time(),station)
	return Sim.new(road,n,level==0,title.settings.hints,saved,animation),random
end
-- The first rider can be moving before the second has boarded. Run the
-- same visual and audio clocks for both sides of the station boundary.
local function motion(sim,inputs)
	Audio.fixed(sim)
	if sim.road.authored and sim.phase=="race" then
		local exhaust=false
		for _,screen in screens do
			if screen.fx and screen.fx.vapour then exhaust=true break end
		end
		for i,p in sim.players do
			if p.mode=="station" then continue end
			Flight.step(p,inputs[i],Sim.dt)
			Wake.tick(p,sim.time)
			Vapour.tick(p,exhaust)
		end
	end
	-- Animation continues through the defeat countdown.
	if sim.road.authored and (sim.phase=="race" or sim.phase=="lost") then
		for _,screen in screens do screen:fixed(sim) end
	end
end
local function loadStage(level,n,device,saved,entry)
	if busy then return end
	busy=true
	discardLounge()
	local continueKeys=entry and entry.slots and controls.active and controls.model.count==n
	if not continueKeys then controls:stop() end
	closeRoom()
	campaign=entry and entry.ids
	if sim then Audio.update(sim,true) end
	tools.Visible=false
	hideResult()
	if title.visible then title:hide() end
	if not road or road.level~=level or #screens~=n then
		setPhase("Loading")
		curtain.Visible=true
		waiting.Text=""
	end
	film:set(title.settings.vhs)
	local ok,err=pcall(build,level,n)
	if not ok then
		warn("CNOLM | Level "..level.." failed",err)
		if linked() then busy=false error(err) end
		waiting.Text="CANNOT LOAD  /  "..Courses[level].label
		waiting.TextColor3=pink
		task.delay(2,function() busy=false home() end)
		return
	end
	stage,party,starter=level,n,device
	road.options=title.settings
	sim=match(level,n,saved)
	if entry and entry.slots then Boarding.start(sim,entry.meta,entry.slots,entry.charge) end
	if road.authored then for _,p in sim.players do Wake.tick(p,sim.time) end end
	for _,screen in screens do screen:fixed(sim) end
	tools.Visible=UIS.PreferredInput==Enum.PreferredInput.Touch
	acc=0
	if continueKeys then
		controls:room(nil)
		-- Preserve a held stick or dive across the launch, discard the old
		-- edge that got the character up or into the coffin.
		for i=1,n do controls.model:read(i) end
	else controls:start(n,device) end
	-- Build the visible spawn pose before lowering the curtain, without
	-- reading controls or advancing the solver by even one tick.
	drawRace(0)
	reveal()
	detail:restart()
	setPhase("Race")
	busy=false
	print("CNOLM | ready",level,Courses[level].label,n,road.native)
end

local function openRoom(scene,level,n,device,ids,saved,charge)
	if busy then return end
	busy=true
	controls:stop()
	if sim then Audio.update(sim,true) end
	closeRoom()
	clearViews()
	Art.unload()
	sim,road=nil,nil
	tools.Visible=false
	hideResult()
	if title.visible then title:hide() end
	stage,party,starter=level,n,device
	setPhase("Loading")
	curtain.Visible=true
	-- The player goes directly to the next scene. Keep the curtain blank.
	waiting.Text=""
	local course
	if scene=="Station" and not race:GetAttribute("Compact") then
		-- Game.Start instantiates MiniVapeLounge on the current course.
		-- Build the road, its two lenses and all race resources just once.
		course={screens=screens,charge=charge,motion=motion,container=bg,build=function()
			build(level,n)
			return match(level,n,saved,true)
		end}
	end
	film:set(title.settings.vhs and (course~=nil or scene=="Lounge"))
	local loungeSeed=if linked() then online.seed elseif scene=="Lounge" then Random.new():NextInteger(1,2147483646) else nil
	local job=lounge
	lounge=nil
	local ok,obj=pcall(StoryPlayer.new,gui,controls,title.settings,scene,level,n,device,ids,saved,course,loungeSeed,job,linked())
	if not ok then
		busy=false
		warn("CNOLM | Scene unavailable",scene,obj)
		if course then clearViews() Art.unload() road=nil end
		if linked() then error(obj) end
		home()
		return
	end
	front=obj
	if scene=="Lounge" then film:newLounge(front.view) end
	front.charge=charge
	-- The split bar uploads the two sky textures on successive renders.
	-- Hold the curtain one render longer for the second viewport only.
	local splitBar=scene=="Lounge" and n==2
	reveal(if splitBar or (course and n==2) then 4 elseif scene=="Intro" and not front.view.basic then 2 else 3)
	detail:restart()
	setPhase(scene)
	if scene=="Intro" and not front.view.basic then prepareLounge() end
	busy=false
end
-- Keep the simulation, cameras, selected guests, controller slots and
-- fractional tick alive while the real title and settings are on screen.
-- No new lounge is preloaded over an existing run.
local function resume()
	if busy or not title.onResume then return end
	busy=true
	title:hide()
	bg.Visible=true
	local state=front and front.state
	film:set(title.settings.vhs and (sim~=nil or front.station~=nil or state.scene=="Lounge"))
	controls:resume(state)
	if front then
		front.view.root.Visible=true
		front.view.hud.hints=title.settings.hints
		if state.scene=="Lounge" then film:newLounge(front.view) end
	else
		drawRace(0)
	end
	detail:restart()
	setPhase(if state then state.scene else "Race")
	busy=false
end
pause=function()
	if busy or title.visible or (not front and (not sim or sim.phase~="race")) then return end
	if linked() then
		if front then front.next=nil end
		online:pause()
		return
	end
	busy=true
	controls:stop()
	if front then
		front.next=nil
		table.clear(front.pulses)
		front.view.root.Visible=false
	end
	Audio.pause()
	film:set(false)
	bg.Visible=false
	tools.Visible=false
	hideResult()
	title:show(resume)
	setPhase("Title")
	busy=false
end
local function selectRun(level,n,device)
	bg.Visible=true
	campaign=nil
	openRoom("Lounge",level,n,device)
end
local function leaveRoom(where)
	if where=="Pause" then pause() return end
	if where=="Title" then home() return end
	local state=front.state
	local ids,slots=state:party()
	if state.done=="Race" and front.station then
		if linked() then online:riding((slots[1] or 0)*10+(slots[2] or 0)) end
		-- No allocation, cancellation, fresh input model or curtain here.
		-- The chase camera is already running and the previous two poses
		-- are still available for interpolation, even below 60 fps.
		campaign,sim,acc=ids,front.station.sim,front.acc
		front.view.root.Visible=false
		departed,front=front,nil
		departed.releaseAt=sim.time+2.5
		for _,d in screens do d.stationEye=nil end
		controls:room(nil)
		tools.Visible=UIS.PreferredInput==Enum.PreferredInput.Touch
		setPhase("Race")
		drawRace(0)
		return
	elseif where=="Station" and linked() then online:boundary("station",ids[1]*10+ids[2])
	elseif where=="Station" then openRoom("Station",stage,state.count,starter,ids,front.save,front.charge)
	else
		local entry={ids=ids,meta=state.meta,charge=front.charge}
		if state.done=="Race" then entry.slots=slots end
		loadStage(stage,state.count,starter,front.save,entry)
	end
end
local function retry()
	if sim then loadStage(stage,party,starter,nil,if campaign then {ids=campaign} else nil) end
end
reset.Event:Connect(function()
	if busy or title.visible then return end
	if linked() then
		if not sim or sim.phase=="race" or sim.phase=="lost" then online:reset() end
		return
	end
	if sim and (sim.phase=="race" or sim.phase=="lost") then retry()
	elseif front then
		local st=front.state
		if st.scene=="Station" then
			openRoom("Station",stage,st.count,starter,st:party(),front.save,front.charge)
		elseif st.scene=="Lounge" then
			openRoom("Lounge",stage,st.count,starter)
		end
	end
end)
local function advance(immediate)
	if not sim or busy or sim.transitioning then return end
	sim.transitioning=true
	if stage==#Courses then
		local points={}
		for i,p in sim.players do points[i]=p.points end
		task.defer(openRoom,"Finale",stage,party,starter,nil,points)
	elseif campaign then
		local charge={}
		for i,p in sim.players do charge[i]=p.charge end
		if immediate then openRoom("Station",stage+1,party,starter,campaign,sim:carry(),charge)
		else task.defer(openRoom,"Station",stage+1,party,starter,campaign,sim:carry(),charge) end
	else task.defer(loadStage,stage+1,party,starter,sim:carry()) end
end
local function key(name,pad)
	if busy then return end
	if online and online:key(name) then return end
	if title.visible then title:key(name,pad) return end
	if front then front:key(name,pad) return end
	if not sim then return end
	if linked() then
		if name=="Return" and sim.phase=="lost" and sim:resultReady() then online:result() end
		return
	end
	if name=="R" or name=="ButtonR1" then retry()
	elseif name=="M" or name=="ButtonB" then
		if sim.phase=="race" then pause() elseif not sim.transitioning then home() end
	elseif sim.phase=="lost" and sim.finished+1e-6>=Defeat.retryDelay then
		local _,id=controls.model:find(name)
		if id==5 or name=="ButtonA" or name=="Return" then retry() end
	end
end
controls=Controls.new(gui,key)
title=Title.new(gui,controls,selectRun,configure)
local connection=race:FindFirstChild("CoopClient")
if connection and not race:GetAttribute("Compact") then
	-- Reuse the cabinet's builders. The relay orders a scene change only
	-- once both players have reached the same edge on the same tick.
	local hooks={}
	function hooks.canInvite()
		return not busy and not title.visible and ((front and
			(front.state.scene=="Station" or front.state.scene=="Lounge"))
			or (sim and sim.phase=="race"))==true
	end
	hooks.pauseSolo=pause
	function hooks.load(scene,level)
		bg.Visible=true
		if scene=="Lounge" then
			selectRun(level,2)
			return front:prepareOnlineCast()
		elseif scene=="Station" then
			openRoom("Station",level,2,starter,front.state:party(),front.save,front.charge)
		elseif scene=="Next" then
			assert(sim and stage+1==level and campaign)
			advance(true)
		elseif scene=="Race" then
			assert(sim and stage==level)
			retry()
		end
	end
	function hooks.cast(fourth)
		if front then front:confirmOnlineCast(fourth) end
	end
	function hooks.pause()
		tools.Visible=false
		phonePress.Visible=false
		retryHint.Visible=false
		if front then front.next=nil end
		Audio.pause()
	end
	function hooks.resume()
		controls:resume(front and front.state)
		detail:restart()
	end
	function hooks.finish(finale)
		busy=false
		if finale then advance() else home() end
	end
	online=require(connection).new(gui,title,controls,hooks)
end
-- A thumb held on A or the stick before the result appeared must lift
-- first. Never carry the release of an earlier gesture into this action.
local taps=setmetatable({},{__mode="k"})
local function resultPress(input)
	if busy or title.visible or not sim then return end
	local touch=input.UserInputType==Enum.UserInputType.Touch
	if touch and taps[input]~=sim then return end
	taps[input]=nil
	if not sim:resultReady(touch) then return end
	if linked() then
		if sim.phase=="lost" or sim.winner==online.seat then online:result() end
		return
	end
	if sim.phase=="lost" then retry() else sim:continueRace(sim.winner,touch) end
end
for _,target in {again,phonePress} do
	target.InputBegan:Connect(function(input)
		if input.UserInputType==Enum.UserInputType.Touch and sim and sim:resultReady(true) then taps[input]=sim end
	end)
	target.Activated:Connect(resultPress)
end
local function retryText(mobile,link)
	if mobile then return "TAP ANYWHERE TO CONTINUE" end
	local function buttonFor(i)
		local device,keys=controls.model:prompt(i,false)
		return if device=="gamepad" then "A" else Input.display(keys[5])
	end
	local action=buttonFor(if link then link.seat else 1)
	if not link and party==2 then
		local other=buttonFor(2)
		if action~=other then action=action.."] OR ["..other end
	end
	return "PRESS ["..action.."] TO CONTINUE"
end
drawRace=function(dt)
	if not sim then return end
	local input=if controls.usingPad and UIS.PreferredInput~=Enum.PreferredInput.Touch then Enum.PreferredInput.Gamepad else UIS.PreferredInput
	local mobile=input==Enum.PreferredInput.Touch
	local pad=input==Enum.PreferredInput.Gamepad
	local bounds=bg.AbsoluteSize
	local link=linked()
	if link then acc=link:remainder() else acc+=math.min(dt,.16) end
	while (if link then dt>0 and link:pending() else acc>=Sim.dt) do
		if not link then acc-=Sim.dt end
		local inputs=if link then link:read() else {controls.model:read(1),controls.model:read(2)}
		if link then
			detail:command(inputs[link.seat])
			if sim.phase=="lost" and sim:resultReady() and
				(inputs[1].press or inputs[2].press or inputs[1].result or inputs[2].result) then
				link:boundary("retry",0)
				return
			elseif sim.phase=="won" and inputs[sim.winner].result then
				sim:continueRace(sim.winner,true)
			end
		end
		sim:tick(inputs)
		motion(sim,inputs)
		if link then
			if sim.phase=="menu" then link:boundary("title",0) return end
			if (stage==#Courses and sim.phase=="won") or (sim.phase=="advance" and sim.departure+1e-6>=Finish.seconds) then
				local a,b=sim.players[1],sim.players[2]
				local score=(((a.points*1000+b.points)*10+a.lives)*10+b.lives)*2+sim.winner-1
				link:boundary("advance",score)
				return
			end
		end
	end
	-- Keep the tunnel until both riders are well beyond its camera volume.
	if departed and sim.time>=departed.releaseAt then
		releaseRoom(departed)
		departed=nil
	elseif departed and departed.view.bank.paint then
		-- StoryView no longer draws after boarding. Keep the two
		-- tunnel textures on that same clock until the room is culled.
		departed.view.bank.paint:scroll(sim.sceneTime-Sim.dt+acc)
	end
	-- Sub-tick visual time only. The fixed-step solver, replays and inputs
	-- remain independent of the display refresh rate.
	sim.renderRemainder=acc
	for _,screen in screens do screen:sample(sim) end
	local phone=sim.winner and screens[sim.winner].finish.enabled
	-- StickyHeart goes straight into the ending, including a retry.
	-- Defer release of the race until the final simulation tick returns.
	if not link then
		if stage==#Courses and sim.phase=="won" then advance() return end
		if sim.phase=="advance" and (not phone or sim.departure+1e-6>=Finish.seconds) then advance() return
		elseif sim.phase=="menu" then home() return end
	end
	Audio.update(sim,false)
	local touchView=mobile or next(controls.fingers)~=nil
	controls:showTouch(touchView,sim.phase=="race")
	local split=if party==2 and not touchView then Defeat.split(sim) else .5
	-- A second player's last input must not change the winner's button.
	local device,bindings=controls.model:prompt(sim.winner or 1,mobile)
	local keyLabel=if device=="gamepad" then "A" elseif device=="touch" then "TAP" else Input.display(bindings[5])
	local resize=detail.bounds~=bounds or detail.touchView~=touchView
	detail.bounds,detail.touchView=bounds,touchView
	local lane=detail:lane(sim,screens,dt,resize,link and link.seat)
	for i,d in screens do
		d.root.Visible=not sim.winner or sim.winner==i
		if not d.root.Visible then d.frameGap=nil continue end
		local elapsed=detail:advance(d,lane,dt)
		if not elapsed then continue end
		local x,y,w,h=TouchLayout.lane(party,i,touchView and bounds.X<bounds.Y,split,sim.winner)
		d.root.Size=S(w,h)
		d.root.Position=S(x,y)
		d:draw(sim,elapsed,false,if sim.winner then device=="gamepad" else pad,keyLabel,mobile,controls.model)
	end
	film:draw(sim,nil,screens)
	local rip=sim.phase=="lost" and screens[1].fx and screens[1].fx.hud.ending~=nil
	tools.Visible=mobile and sim.phase=="race"
	local ready=sim:resultReady(mobile) and (not link or not sim.winner or sim.winner==link.seat)
	local hint=sim.phase=="lost" and ready and title.settings.hints and not title.settings.vanilla
	if retryHint.Visible~=hint then retryHint.Visible=hint end
	if hint then
		local text=retryText(mobile,link)
		if retryHint.Text~=text then retryHint.Text=text end
	end
	if link then
		link.menu:winner(if sim.phase=="won" and sim.winner~=link.seat then sim.winner else nil)
	end
	phonePress.Visible=ready and (mobile or phone==true or rip==true)
	phonePress.Size=if mobile then S(1,1) elseif rip then S(1,.87) else S(.58,.72)
	whiteout.Visible=phone==true and sim.phase=="advance" and sim.departure>=1.8
	if whiteout.Visible then whiteout.BackgroundTransparency=math.clamp((2-sim.departure)*5,0,1) end
	outcome.Visible=(not phone and sim.phase=="won") or (sim.phase=="lost" and not rip)
	if outcome.Visible then
		local won=sim.phase=="won"
		status.Text=if won then (party==1 and "FINISH!" or "P"..sim.winner.." WINS!") else "GAME OVER"
		status.TextColor3=if won then mint else pink
		total.Text=string.format("%05.2f s    /    P1  %03d",sim.time,sim.players[1].points)..(if party==2 then string.format("    P2  %03d",sim.players[2].points) else "")
		again.Visible=ready
		local nextCourse=if stage==#Courses then "MAIN MENU" else Courses[stage+1].label
		nextLabel.Text=if won then (if mobile then "" else keyLabel.."   /   ")..nextCourse else "RETRY    /    "..Defeat.remaining(sim.finished)
	end
end
-- Keep the current room intact while deciding whether to make the next
-- room and the race cheaper. This avoids reloading characters mid-pose.
local function observeDetail(dt,begin)
	if title.settings.full and detail:observe(dt,os.clock()-begin) then
		title.settings.full=false
		print("CNOLM | reduced detail after sustained slow frames")
	end
end
-- The linked build may already be showing the same intro while these
-- modules load. Hand off only after all banks and all cards are finished.
do
	local release=RS:FindFirstChild("CNOLMRelease")
	local state
	if release then
		release:SetAttribute("ClientReady",true)
		state=release:GetAttribute("ClientOpening")
		-- A stalled optional preview must never block a complete game.
		local deadline=os.clock()+15
		while state=="preparing" or state=="playing" do
			if state=="playing" then prepareLounge() end
			Run.PreRender:Wait()
			state=release:GetAttribute("ClientOpening")
			if state=="preparing" and os.clock()>=deadline then
				release:SetAttribute("ClientOpening","normal")
				state="normal"
			end
		end
	end
	if state=="done" then home() else openRoom("Intro",0,1) end
end
Run.PreRender:Connect(function(dt)
	if workspace.CurrentCamera then workspace.CurrentCamera.CameraType=Enum.CameraType.Scriptable end
	if busy then return end
	if online and online:step(dt) then return end
	if title.visible then
		title:step(dt)
		if title.visible and title.clock>=title.fade then Audio.title(title.onResume~=nil) end
		return
	end
	if front then
		local begin=os.clock()
		local joining=front.add
		if joining then busy=true end
		local ok,where=pcall(front.step,front,dt)
		if ok then
			if front.station then film:draw(front.station.sim,nil,screens)
			elseif front.state.scene=="Lounge" then film:draw(nil,math.max(0,front.state.time+front.acc),nil,front.view.units) end
		end
		if joining then
			busy=false
			party=front.state.count
		end
		if not ok then
			warn("CNOLM | Scene failed",where)
			where="Title"
		end
		if where then leaveRoom(where)
		elseif not joining then observeDetail(dt,begin) end
		return
	end
	local begin=os.clock()
	drawRace(dt)
	if sim and sim.phase=="race" then observeDetail(dt,begin) end
end)
