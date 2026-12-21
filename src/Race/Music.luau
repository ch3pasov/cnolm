-- Self-contained transcription for Studio places without the Mac player.
-- Static Roblox assets supply the instruments. A pitch change keeps the
-- current loop running. Resetting TimePosition on every note adds clicks.
local Run=game:GetService("RunService")
local Media=require(script.Parent.Media)
local A=require(script.Parent.Arrangement)
local Effects=require(script.Parent.EffectScore)
local Music={}
Music.__index=Music
local function wire(source,target)
	local w=Instance.new("Wire")
	w.SourceInstance=source
	w.TargetInstance=target
	w.Parent=source
end
local function bus(parent,name)
	local b=Instance.new("AudioFader")
	b.Name=name
	b.Volume=0
	b.Parent=parent
	wire(b,parent)
	return b
end
local function voice(parent,i,noise)
	local a=Instance.new("AudioPlayer")
	a.Name=if noise then "Percussion"..noise else "Note"..i
	a.Volume=0
	a.Looping=true
	local offset,length=5446,489
	if noise then
		a.Asset="rbxasset://sounds/action_swim.mp3"
		offset,length=43175,2400
		a.PlaybackSpeed=if noise==1 then 1 else 2.9
	else a.Asset="rbxasset://sounds/volume_slider.ogg" end
	a.LoopRegion=NumberRange.new(offset/48000,(offset+length)/48000)
	a.Parent=parent
	wire(a,parent)
	a.TimePosition=offset/48000
	a:Play()
	return a
end
local function apply(deck,frame)
	if deck.frame==frame then return end
	deck.frame=frame
	local start=deck.index.stride*frame
	local bytes,voices=deck.bytes,deck.voices
	local tones=deck.index.tones
	for i=1,tones do
		local a=voices[i]
		local speed,gain=A.note(bytes,start)
		if speed>0 then a.PlaybackSpeed=speed end
		a.Volume=gain
		start+=3
	end
	voices[tones+1].Volume=A.noise(bytes,start)
	voices[tones+2].Volume=A.noise(bytes,start+1)
end
local function release(deck)
	if deck then deck.bus:Destroy() end
end
function Music.new(output)
	local self=setmetatable({bank=Media.new(script.Parent:WaitForChild("Notation")),
		output=bus(output,"Music"),target=1},Music)
	self.output.Volume=1
	self.fx=Effects.new(self.bank)
	self.effectsBus=bus(output,"Effects")
	self.effectsBus.Volume=1
	self.instruments={}
	local n=self.bank.index.tones
	for i=1,n+2 do
		self.instruments[i]=voice(self.effectsBus,i,if i>n then i-n else nil)
	end
	self.step=Run.Heartbeat:Connect(function(dt)
		self:update(os.clock(),dt)
	end)
	return self
end
function Music:volume(setting,sfx)
	self.target=math.clamp(setting*.1,0,1)
	self.fx.goal=math.clamp(sfx*.1,0,1)
end
function Music:effects(dt)
	local fx=self.fx
	fx:step(math.min(dt,.16))
	local voices=self.instruments
	for i,note in fx.slots do
		local a=voices[i]
		if note.volume>0 then a.PlaybackSpeed=note.rate end
		a.Volume=note.volume
	end
	local n=#fx.slots
	voices[n+1].Volume=fx.noise
	voices[n+2].Volume=fx.hat
end
function Music:cue(message)
	if message=="stop" then
		release(self.previous)
		release(self.current)
		self.current,self.previous=nil,nil
		self.output:SetAttribute("Slot",nil)
		self.fx:begin(false)
		return
	end
	local music,sfx=message:match("^gain %S+ (%d+) (%d+)")
	if music then self:volume(tonumber(music),tonumber(sfx)) return end
	local slot,m,s=message:match("^play (%S+) (%d+) (%d+)")
	if slot then
		self:volume(tonumber(m),tonumber(s))
		local from=self.output:GetAttribute("Slot")
		if slot=="Intro" then
			self:cue("stop")
			self.output:SetAttribute("Slot",slot)
			return
		end
		self:start(slot)
		self.fx:begin(tonumber(slot)~=nil,from=="title")
	else self.fx:cue(message) end
end
function Music:start(slot)
	local index=self.bank.index
	local song=index.songs[slot] or index.ambience[slot]
	local name=song[1]
	local bytes=self.bank:buffer(name)
	local nextBus=bus(self.output,name)
	local voices={}
	for i=1,index.tones+2 do
		voices[i]=voice(nextBus,i,if i>index.tones then i-index.tones else nil)
	end
	local start=os.clock()
	release(self.previous)
	self.previous=self.current
	self.current={bus=nextBus,voices=voices,index=index,song=song,start=start,bytes=bytes}
	self.output:SetAttribute("Track",name)
	self.output:SetAttribute("Slot",slot)
	apply(self.current,0)
end
function Music:update(now,dt)
	self:effects(dt)
	local deck=self.current
	if not deck then return end
	local age=math.max(0,now-deck.start)
	local f,level,secondary,finished=A.frame(deck.index,deck.song,age,self.target)
	if finished then
		release(self.previous)
		release(deck)
		self.current,self.previous=nil,nil
		return
	end
	apply(deck,f)
	deck.bus.Volume=level
	local old=self.previous
	if old then
		if secondary<=0 then
			release(old)
			self.previous=nil
		else
			local prev=A.frame(old.index,old.song,now-old.start)
			apply(old,prev)
			old.bus.Volume=secondary
		end
	end
end
function Music:destroy()
	self.step:Disconnect()
	self.output:Destroy()
	self.effectsBus:Destroy()
	self.current,self.previous=nil,nil
end
return Music
