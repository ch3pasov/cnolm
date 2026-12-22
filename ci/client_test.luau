-- Exercise the real boot script and mixer without needing the private assets.
local rb=require("@lune/roblox")
local fs=require("@lune/fs")
local luau=require("@lune/luau")
local function exec(path,env)
	return luau.load(fs.readFile(path),{environment=env,debugName=path})()
end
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
local function boot(fail)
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
	local fill
	local last=0
	env.task={wait=function(dt)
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
		elseif ticks==2 then
			if fail then marker:SetAttribute("ContentFailed",true) return end
			marker:SetAttribute("Verified",10)
			local tree=rb.Instance.new("Folder")
			tree.Name="Race"
			tree:SetAttribute("ReadyCount",1)
			tree.Parent=store
			rb.Instance.new("Folder").Parent=tree
		elseif ticks==3 then
			if fail then scene.Name="LoadFailure" end
			scene:SetAttribute("Phase","Loading")
			scene.Parent=gui
		elseif ticks==4 then scene:SetAttribute("Phase","Intro") end
	end}
	exec("delivery/Boot.client.luau",env)
	assert(not gui:FindFirstChild("CNOLMBoot") and not resized.callback)
	assert(if fail then ticks==3 and last<1 else ticks==5 and last==1)
end
boot(false)
boot(true)
print("Boot covers the sky through replication, intro and load failure")

local heartbeat=signal()
local samples=buffer.create(10)
buffer.writeu16(samples,5,28800)
buffer.writeu8(samples,7,80)
local bank={index={tones=1,stride=5,tick=50,effects={},songs={a={"One",1,0},b={"Two",2,0}},
	One={duration=.04,frames=2},Two={duration=.04,frames=2}},buffer=function() return samples end}
local modules={Media={new=function() return bank end},Arrangement=require("../src/Race/Arrangement"),
	EffectScore=require("../src/Race/EffectScore"),WaitForChild=function() return {} end}
local starts=0
rb.implementMethod("AudioPlayer","Play",function(a)
	assert(a.PlaybackRegion==a.LoopRegion and a.PlaybackRegion.Min>0)
	starts+=1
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
