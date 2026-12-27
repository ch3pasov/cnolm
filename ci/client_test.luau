-- Exercise the real boot script and mixer without needing the private assets.
local rb=require("@lune/roblox")
local fs=require("@lune/fs")
local luau=require("@lune/luau")
local function exec(path,env)
	return luau.load(fs.readFile(path),{environment=env,debugName=path})()
end
-- The server initially sends just the opening modules. Load those actual
-- modules in isolation so a gameplay dependency cannot silently delay it.
local function checkOpening()
	local source=fs.readFile("delivery/Load.server.luau")
	local names=assert(source:match("local function opening%(%)%s+.-for _,name in {([^}]+)} do"))
	local root=rb.Instance.new("Folder")
	local loaded={}
	for name in names:gmatch('"(%w+)"') do
		local mod=rb.Instance.new("ModuleScript")
		mod.Name=name
		mod.Parent=root
	end
	local function import(mod)
		if loaded[mod] then return loaded[mod] end
		local env={script=mod,require=import,game={GetService=function() return {} end}}
		for _,key in {"CFrame","Color3","ColorSequence","Enum","Instance","UDim","UDim2","Vector2","Vector3"} do env[key]=rb[key] end
		loaded[mod]=exec("src/Race/"..mod.Name..".luau",env)
		return loaded[mod]
	end
	assert(import(root.FirstPlay))
	for _,mod in root:GetChildren() do import(mod) end
	print("Opening loads in isolation",#root:GetChildren(),"modules")
end
checkOpening()
local function signal()
	local hook={}
	function hook:Connect(cb)
		self.callback=cb
		return {Disconnect=function() self.callback=nil end}
	end
	return hook
end
local resized=signal()
rb.implementMethod("Instance","GetPropertyChangedSignal",function(_,key)
	assert(key=="AbsoluteSize")
	return resized
end)
local function boot(fail,preview)
	local gui=rb.Instance.new("PlayerGui")
	local store=rb.Instance.new("Folder")
	local removed,ticks=false,0
	local services={
		ReplicatedFirst={RemoveDefaultLoadingScreen=function()
			assert(gui:FindFirstChild("CNOLMBoot"),"Sky gap before loading screen")
			removed=true
		end},
		ReplicatedStorage=store,
		Players={LocalPlayer={WaitForChild=function(_,name) assert(name=="PlayerGui") return gui end}},
	}
	local env={game={GetService=function(_,key) return services[key] end}}
	for _,k in {"UDim2","UDim","Color3","ColorSequence","ColorSequenceKeypoint","Vector2","Enum"} do env[k]=rb[k] end
	env.Instance={new=function(class)
		local obj=rb.Instance.new(class)
		if class=="Frame" then obj.AbsoluteSize=rb.Vector2.new(1280,720) end
		return obj
	end}
	local marker=rb.Instance.new("StringValue")
	marker.Name="CNOLMRelease"
	local scene=rb.Instance.new("ScreenGui")
	scene.Name="CNOLM"
	local calls=0
	local firstPack=rb.Instance.new("Folder")
	firstPack.Name="CNOLMOpening"
	firstPack:SetAttribute("ReadyCount",2)
	local entry=rb.Instance.new("ModuleScript")
	entry.Name="FirstPlay"
	entry.Parent=firstPack
	env.require=function(module)
		assert(module==entry)
		return function(root,release)
			assert(root==gui and release==marker and release:GetAttribute("ClientOpening")=="preparing")
			calls+=1
			return preview=="early"
		end
	end
	local fill
	local last=0
	env.task={spawn=function(fn) fn() end,wait=function(dt)
		ticks+=1
		assert(ticks<=6 and removed and gui.CNOLMBoot)
		if not fill then
			for _,item in gui.CNOLMBoot:GetDescendants() do
				if item.ClassName=="Frame" and item.BackgroundColor3==rb.Color3.fromRGB(255,0,145) then fill=item end
			end
		end
		local progress=fill.Size.X.Scale
		assert(progress>=last and (if dt==.1 then progress==1 else progress<1))
		last=progress
		if ticks==1 then
			marker.Parent=store
			marker:SetAttribute("Pages",10)
			marker:SetAttribute("Verified",3)
			if preview then firstPack.Parent=store end
		elseif ticks==2 then
			assert(calls==0,"Incomplete pack started")
			if fail then marker:SetAttribute("ContentFailed",true) return end
			if preview=="fast" then marker:SetAttribute("ClientReady",true) end
			rb.Instance.new("Folder").Parent=firstPack
			marker:SetAttribute("Verified",10)
			local tree=rb.Instance.new("Folder")
			tree.Name="Race"
			tree:SetAttribute("ReadyCount",1)
			tree.Parent=store
			rb.Instance.new("Folder").Parent=tree
		elseif ticks==3 then
			assert(calls==(if preview=="early" or preview=="fallback" then 1 else 0))
			marker:SetAttribute("ClientReady",true)
			if fail then scene.Name="LoadFailure" end
			scene:SetAttribute("Phase","Loading")
			scene.Parent=gui
		elseif ticks==4 then
			if preview=="early" then
				assert(marker:GetAttribute("ClientOpening")=="done" and not gui.CNOLMBoot.Enabled)
				scene:SetAttribute("Phase","Title")
			else
				if preview=="fallback" then assert(marker:GetAttribute("ClientOpening")=="normal") end
				scene:SetAttribute("Phase","Intro")
			end
		end
	end}
	exec("delivery/Boot.client.luau",env)
	assert(not gui:FindFirstChild("CNOLMBoot") and not resized.callback)
	assert(if fail then ticks==3 and last<1 elseif preview=="early" then ticks==4 else ticks==5 and last==1)
end
boot(false)
boot(true)
for _,preview in {"fast","early","fallback"} do boot(false,preview) end
print("Boot covers replication, early intro, warm join, fallback and load failure")

local heartbeat=signal()
local samples=buffer.create(10)
buffer.writeu16(samples,5,28800)
buffer.writeu8(samples,7,80)
local bank={index={tones=1,stride=5,tick=50,effects={},songs={a={"One",1,0},b={"Two",2,0}},
	One={duration=.04,frames=2},Two={duration=.04,frames=2}},buffer=function() return samples end}
local modules={AudioIds={},Media={new=function() return bank end},Arrangement=require("../src/Race/Arrangement"),
	EffectScore=require("../src/Race/EffectScore"),WaitForChild=function() return {} end}
local starts=0
local plays,stops={},{}
rb.implementMethod("AudioPlayer","Play",function(a)
	if a.Asset:sub(1,13)=="rbxassetid://" then
		assert(a.IsReady)
		plays[a]=(plays[a] or 0)+1
	else
		assert(a.PlaybackRegion==a.LoopRegion and a.PlaybackRegion.Min>0)
		starts+=1
	end
end)
rb.implementMethod("AudioPlayer","Stop",function(a)
	stops[a]=(stops[a] or 0)+1
end)
local Music=exec("src/Race/Music.luau",{
	Enum=rb.Enum,
	Instance=rb.Instance,NumberRange=rb.NumberRange,script={Parent=modules},require=function(m) return m end,
	game={GetService=function() return {Heartbeat=heartbeat} end},
})
local output=rb.Instance.new("AudioDeviceOutput")
local mix=Music.new(output)
assert(mix.output.Parent==mix.effectsBus.Parent and mix.master.Parent==output and mix.master.MaxLevel<0)
assert(mix.instruments[2].LoopRegion.Max<mix.instruments[3].LoopRegion.Min)
assert(mix.instruments[2].AudioFilter.Frequency<mix.instruments[3].AudioFilter.Frequency)
mix:start("a")
mix:update(mix.current.start+.01,.01)
local pitch,volume=modules.Arrangement.note(samples,5)
local voice=mix.current.voices[1]
assert(math.abs(voice.PlaybackSpeed-pitch)<.0001 and math.abs(voice.Volume-.5*volume)<.0001)
mix:update(mix.current.start+.5,.02)
local before=mix.current
mix:start("a")
assert(not mix.previous and mix.current==before and starts==6 and before.bus.Volume==0)
mix:update(mix.current.start+.25,.02)
mix:start("b")
mix:update(mix.current.start+.1,.02)
assert(mix.previous==before and before.bus.Volume>0 and before.bus.Volume<=.25)
mix:volume(0,0)
mix:update(mix.current.start+.2,.02)
assert(not mix.previous and mix.current.bus.Volume==0)
mix:destroy()
assert(not heartbeat.callback and #output:GetChildren()==0)
print("Mixer covers retry, interrupted fade, shared peak guard, mute and cleanup")

-- Exercise the recorded path without any Roblox connection, uploaded IDs or WAVs.
local service=rb.Instance.new("Folder")
local function get(_,name)
	if name=="SoundService" then return service end
	assert(name=="RunService")
	return {Heartbeat=heartbeat}
end
local opening=rb.Instance.new("Folder")
opening.Name="CNOLMOpeningAudio"
opening.Parent=service
local warm=rb.Instance.new("AudioPlayer")
warm.Name="sfxintro"
warm.Asset="rbxassetid://202"
warm.IsReady=true
warm.TimeLength=2
warm.Parent=opening
local function instance(class)
	local v=rb.Instance.new(class)
	if class=="AudioPlayer" then
		v.IsReady=true
		v.TimeLength=2
	end
	return v
end
local TestInstance={new=instance}
modules.Recordings=exec("src/Race/Recordings.luau",{Instance=TestInstance,game={GetService=get}})
modules.AudioIds={One="100",Two="101",sfxintro="202"}
bank.index.ambience={}
bank.index.One.duration=2
bank.index.Two.duration=2
bank.index.songs.title=bank.index.songs.a
bank.index.songs["1"]=bank.index.songs.b
for i,k in {"intro","slide","wind","boost","dive","like","finish","missing"} do
	bank.index.effects[k]={low=if k=="wind" then 1.5 else 1,high=1,gain=.8}
	bank.index["sfx"..k]={duration=2,frames=2}
	if k~="intro" and k~="missing" then modules.AudioIds["sfx"..k]=tostring(300+i) end
end
local reads=0
bank.buffer=function() reads+=1 return samples end
local recorded=exec("src/Race/Music.luau",{
	Enum=rb.Enum,Instance=TestInstance,NumberRange=rb.NumberRange,script={Parent=modules},
	require=function(m) return m end,game={GetService=get},
}).new(output)
assert(recorded.clips.warm.sfxintro==warm and not recorded.instruments)
recorded:cue("play Intro 10 5")
recorded:cue("hit intro")
recorded:effects(.01)
assert(plays[warm]==1 and math.abs(warm.Volume-.19)<1e-6 and warm.Wire.TargetInstance==recorded.effectsBus)
recorded:cue("play title 10 5")
local first=recorded.current.clip.player
assert(stops[warm]==1 and plays[first]==1 and not recorded.current.voices)
recorded:update(recorded.current.start+.4,.02)
assert(plays[first]==1 and math.abs(first.Volume*.8-.38)<1e-6)
recorded:cue("play title 10 5")
assert(stops[first]==1 and plays[first]==2 and first.TimePosition==0 and not recorded.previous)
recorded:update(recorded.current.start+.4,.02)
recorded:prime("1")
local second=recorded.clips.warm.Two
second.IsReady=false
recorded:cue("play 1 10 5")
local deck=recorded.current
recorded:update(deck.start+.14,.02)
assert(not deck.voices and reads==0 and not plays[second])
recorded:update(deck.start+.42,.02)
assert(deck.voices and reads==1 and not plays[second])
second.IsReady=true
recorded:update(deck.start+.55,.02)
assert(not deck.voices and plays[second]==1 and math.abs(second.TimePosition-.55)<.001)
second.IsReady=false
recorded:update(deck.start+.64,.02)
assert(stops[second]==1 and deck.voices)
second.IsReady=true
recorded:update(deck.start+.7,.02)
assert(not deck.voices and plays[second]==2)
recorded:cue("ride 50000,20000,0,0,110000 20000,0,0,0,90000")
recorded:cue("hit like like like like")
recorded:effects(.01)
local beds=recorded.fx.beds
local left,right=beds[1][1].clip.player,beds[2][1].clip.player
assert(left~=right and math.abs(left.Volume-.2375)<1e-5 and math.abs(right.PlaybackSpeed-.9)<1e-5)
assert(beds[1][2].clip.player.PlaybackSpeed==1.5 and not recorded.instruments)
local pool=recorded.clips.pools.sfxlike
for i=1,4 do assert(plays[pool[i].player]==1) end
recorded:cue("hit like")
recorded:effects(.02)
assert(plays[pool[1].player]==2 and stops[pool[1].player]==1)
recorded:cue("won")
assert(stops[left]==1 and stops[right]==1)
recorded:cue("hit missing")
recorded:effects(.02)
recorded:effects(.02)
assert(recorded.instruments and recorded.fx.cache.missing)
recorded:cue("stop")
assert(#recorded.fx.layers==0 and not recorded.current and not recorded.previous)
recorded:destroy()
assert(not heartbeat.callback and #output:GetChildren()==0)
print("Audio recordings cover intro reuse, late readiness, retry, two riders, 4 pickups and missing clip")

-- Play must consume at most one prepared view. No audio, Bar.new (which
-- consumes the random seed), controls or time advance while it is hidden.
local function testLounge()
	local queue={}
	local live,built,starts,rooms,seeds=0,0,0,0,0
	local function resume()
		assert(#queue==1)
		table.remove(queue,1)()
	end
	local opts={vhs=true,full=true,hints=true,vanilla=false}
	local fitted,choices,requests,removals=0,0,0,0
	local available=false
	local joints={}
	local screen={AbsoluteSize=rb.Vector2.new(1280,720)}
	local handle={model={},fingers={},start=function() starts+=1 end,room=function()end,showTouch=function()end}
	local content={
		StoryData={WaitForChild=function() return {Value="{}"} end},
		Roster={body=2,avatar=4},
		Avatar={request=function(data)
			assert(data==joints)
			requests+=1
		end,ready=function() return available end},
		Story={step=1/60,new=function(_,scene,level,n) return {level=level,scene=scene,count=n,time=0,actors={{mode="pick"}}} end},
		LocalMeshes={release=function()end},
		Bar={new=function(_,_,seed)
			assert(seed==51)
			seeds+=1
			return {addAvatar=function() assert(fitted==choices+1) choices+=1 end,
				removeAvatar=function() return true end}
		end},
		Audio={room=function() rooms+=1 end,story=function()end},
		StoryView={},Station={},
	}
	local function view(parent,st,_,cfg,_,_,light,_,_,job)
		built+=1
		if job and job.simulateLimit then error("Low memory") end
		live+=1
		return {hud={hints=cfg.hints},bank={index={Hero2Lite={joints=joints}}},light=light,number=built,
			units={{scene={addAvatar=function() fitted+=1 end,
				removeAvatar=function() removals+=1 end}}},
			step=function()end,root={Visible=false,AbsoluteSize=parent.AbsoluteSize},set=screen,
			destroy=function() live-=1 end}
	end
	content.StoryView.new=view
	local inputs={PreferredInput=rb.Enum.PreferredInput.Touch}
	local player=exec("src/Race/StoryPlayer.luau",{
		Enum=rb.Enum,script={Parent=content},require=function(o) return o end,
		game={GetService=function(_,service)
			if service=="UserInputService" then return inputs end
			return {JSONDecode=function()return {Hero2Lite={joints=joints}}end}
		end},
		task={defer=function(cb)table.insert(queue,cb)end,wait=resume},
	})
	local function stage() return player.preload(screen,handle,opts) end
	local function play(job,n)
		local room=player.new(screen,handle,opts,"Lounge",1,n or 1,2,nil,nil,nil,51,job)
		assert(live==1 and room.view.root.Visible and room.state.level==1)
		assert(room.device==2 and room.state.time==0 and room.view.hud.hints==opts.hints)
		assert(not job.object and starts==rooms and rooms==seeds)
		local no=room.view.number
		room:destroy()
		assert(live==0)
		return no
	end
	local warm=stage()
	resume()
	assert(warm.object and not warm.object.view.root.Visible and starts+rooms+seeds==0)
	opts.hints=false
	assert(play(warm)==1 and built==1 and starts==1)
	assert(play(stage())==2 and built==2) -- Play arrived during preparation
	local low=stage()
	low.simulateLimit=true
	resume()
	assert(not low.object and play(low)==4) -- fresh attempt after releasing the menu
	local old=stage()
	resume()
	opts.vhs=false
	assert(play(old)==6) -- different render settings
	local split=stage()
	resume()
	assert(play(split,2)==8)
	local closed=stage()
	player.cancel(closed)
	resume()
	assert(built==8 and live==0)
	local ready=stage()
	resume()
	player.cancel(ready)
	player.cancel(ready)
	assert(live==0 and #queue==0 and starts==5)
	assert(fitted==0 and choices==0 and requests>0)
	local before=stage()
	resume()
	local count,last=requests,built
	available=true
	opts.vanilla=true
	assert(play(before)==last+1 and requests==count and choices==0)
	local vanilla=stage()
	resume()
	assert(requests==count)
	opts.vanilla=false
	assert(play(vanilla)==last+3 and choices==1 and fitted==1)
	available=false
	local late=stage()
	resume()
	local room=player.new(screen,handle,opts,"Lounge",1,1,2,nil,nil,nil,51,late)
	assert(choices==1)
	available=true
	room.state.actors[1].mode="walk"
	room:step(0)
	assert(choices==1)
	room.state.actors[2]={mode="join"}
	room:step(0)
	room:step(0)
	assert(choices==2 and fitted==2)
	-- A chosen character must survive a change in Options.
	opts.vanilla=true
	room:step(0)
	assert(removals==0)
	opts.vanilla=false
	room:step(0)
	room.state.actors[1].mode="pick"
	opts.vanilla=true
	room:step(0)
	room:step(0)
	assert(removals==1 and choices==2)
	opts.vanilla=false
	room:step(0)
	assert(choices==3 and fitted==3)
	room:command("Join")
	assert(not room.add)
	inputs.PreferredInput=rb.Enum.PreferredInput.Gamepad
	handle.model.handheld=true
	room:command("Join")
	assert(not room.add)
	handle.model.handheld=false
	room:command("Join")
	assert(room.add)
	room:destroy()
	assert(live==0 and #queue==0)
	print("Lounge preload covers early Play, cancellation, hints, VHS, vanilla changes, delayed outfit, split screen and retry")
end
testLounge()

local function testStage()
	local env={
		game={GetService=function() return {} end},script={Parent={Media={}}},
		require=function(m) return m end,Vector3=rb.Vector3,CFrame=rb.CFrame,Color3=rb.Color3,
	}
	local stage=exec("src/Race/IntroStage.luau",env)
	local v,u=rb.Vector3.new,rb.Vector2.new
	-- A scaled triangle from the middle of the stage and one distant
	-- triangle. Use a non-trivial affine UV map to catch seams.
	local function uv(p) return u(25-(p.X+p.Z)/32,-24+(p.X-p.Z)/32) end
	local mesh={vertices={},uv={},faces={},colors={}}
	local function add(t,x) table.insert(t,x) return #t end
	function mesh:AddNormal() return 1 end
	function mesh:AddColor(c) return add(self.colors,c) end
	function mesh:AddVertex(p) return add(self.vertices,p) end
	function mesh:AddUV(p) return add(self.uv,p) end
	function mesh:AddTriangle(a,b,c) return add(self.faces,{a,b,c}) end
	function mesh:GetPosition(i) return self.vertices[i] end
	function mesh:GetUV(i) return self.uv[i] end
	function mesh:GetFaces() return {1,2} end
	function mesh:GetFaceVertices(i) return {unpack(self.faces[i])} end
	function mesh:GetFaceUVs(i) return self.faces[i].uv end
	function mesh:SetFaceUVs(i,t) self.faces[i].uv=t end
	function mesh:SetFaceNormals(i,t) assert(#t==3) end
	function mesh:SetFaceColors(i,t) self.faces[i].colors=t end
	function mesh:RemoveFace(i) self.faces[i]=false end
	for _,p in {v(-80,0,80),v(80,0,80),v(0,0,0),v(0,0,160)} do
		mesh:AddVertex(p)
		mesh:AddUV(uv(p))
	end
	mesh:SetFaceUVs(mesh:AddTriangle(1,2,3),{1,2,3})
	mesh:SetFaceUVs(mesh:AddTriangle(1,4,2),{1,4,2})
	stage.lightFloor(mesh)
	assert(not mesh.faces[1] and mesh.faces[2] and #mesh.faces>2,"Only split the near face")
	local peak,base,area=0,1,0
	for _,face in mesh.faces do
		if not face then continue end
		local a,b,c=mesh.vertices[face[1]],mesh.vertices[face[2]],mesh.vertices[face[3]]
		local cross=(b-a):Cross(c-a)
		assert(cross.Y>0,"Inverted or degenerate floor triangle")
		area+=cross.Y/2
		for j=1,3 do
			local p=mesh.vertices[face[j]]
			assert((mesh.uv[face.uv[j]]-uv(p)).Magnitude<.0001,"Texture seam")
			local g=mesh.colors[face.colors[j]].G
			if (p-v(.8574,0,3.4638)).Magnitude<2 then peak=math.max(peak,g) end
			if p.Magnitude>80 then base=math.min(base,g) end
		end
	end
	assert(math.abs(area-12800)<.05 and peak>base+.085,"Floor coverage or lamp falloff")
	print("Title lighting preserves winding, area and continuous UVs under the lamp")
end
testStage()
