-- Original recordings and a per-clip fallback for unavailable assets.
-- Static Roblox assets supply the instruments. A pitch change keeps the
-- current loop running. Resetting TimePosition on every note adds clicks.
local Run=game:GetService("RunService")
local Media=require(script.Parent.Media)
local A=require(script.Parent.Arrangement)
local Effects=require(script.Parent.EffectScore)
local ids=require(script.Parent.AudioIds)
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
	-- Inclusive sample positions. Match both value and slope across the
	-- splice. The two percussion bands used to replay the SAME 50 ms cut
	-- with a large hard step, repeated 20 and 58 times per second.
	local first,last,rate=5391,5880,48000
	if noise then
		a.Asset="rbxasset://sounds/action_swim.mp3"
		rate=44100
		if noise==1 then first,last=31793,46480 else first,last=96759,114672 end
		a.PlaybackSpeed=if noise==1 then 1 else 2.9
	else a.Asset="rbxasset://sounds/volume_slider.ogg" end
	local region=NumberRange.new(first/rate,last/rate)
	a.PlaybackRegion=region
	a.LoopRegion=region
	a.Parent=parent
	if noise then
		-- The score stores only the residual above 1.29/4.03 kHz.
		-- Keep these samples out of the bass already carried by the notes.
		local high=Instance.new("AudioFilter")
		high.FilterType=Enum.AudioFilterType.Highpass12dB
		high.Frequency=if noise==1 then 1050 else 3300
		high.Q=.707
		high.Parent=a
		wire(high,parent)
		parent=high
	end
	wire(a,parent)
	a.TimePosition=region.Min
	a:Play()
	return a
end
local function instruments(parent,n)
	local voices={}
	for i=1,n+2 do voices[i]=voice(parent,i,if i>n then i-n else nil) end
	return voices
end
local function apply(deck,frame,elapsed)
	if deck.clip then
		if deck.clips:play(deck.clip,elapsed or 0,1,1) then
			if deck.voices then
				for _,v in deck.voices do v:Destroy() end
				deck.voices=nil
				deck.bytes=nil
			end
			return
		end
		-- Allow a cold CDN request a short head start under the fade.
		if (elapsed or 0)<.25 then return end
	end
	if not deck.voices then
		deck.bytes=deck.bank:buffer(deck.song[1])
		deck.voices=instruments(deck.bus,deck.index.tones)
	end
	local sample=deck.index[deck.song[1]]
	local fraction=math.clamp(((elapsed or 0)%sample.duration)*deck.index.tick-frame,0,1)
	local start=deck.index.stride*frame
	local following=deck.index.stride*((frame+1)%sample.frames)
	local bytes,voices=deck.bytes,deck.voices
	local tones=deck.index.tones
	for i=1,tones do
		local a=voices[i]
		local speed,gain=A.note(bytes,start)
		local nextSpeed,nextGain=A.note(bytes,following)
		-- Interpolate sustained notes between 50 Hz measurements. The
		-- silent frame between assignments must never create a pitch slide.
		if speed>0 and nextSpeed>0 then
			speed+=(nextSpeed-speed)*fraction
		elseif speed==0 then
			speed=nextSpeed
		end
		if speed>0 then a.PlaybackSpeed=speed end
		a.Volume=gain+(nextGain-gain)*fraction
		start+=3
		following+=3
	end
	for band=0,1 do
		local gain=A.noise(bytes,start+band)
		voices[tones+1+band].Volume=gain+(A.noise(bytes,following+band)-gain)*fraction
	end
end
local function release(deck)
	if deck then deck.bus:Destroy() end
end
function Music.new(output)
	local bank=Media.new(script.Parent:WaitForChild("Notation"))
	-- Keep headroom for simultaneous impacts, decks and continuous layers.
	-- There is only one path from the summed signal to the device.
	local limiter=Instance.new("AudioLimiter")
	limiter.Name="PeakGuard"
	limiter.MaxLevel=-3
	limiter.Release=.08
	limiter.Parent=output
	wire(limiter,output)
	local sum=bus(limiter,"Mix")
	sum.Volume=.80
	local self=setmetatable({bank=bank,master=limiter,output=bus(sum,"Music"),target=1},Music)
	self.output.Volume=1
	self.effectsBus=bus(sum,"Effects")
	self.effectsBus.Volume=1
	if next(ids) then
		self.clips=require(script.Parent.Recordings).new(ids,self.effectsBus,wire)
		self.clips:prime("sfxintro")
		self.clips:prime("sfxarcane")
	else
		self.instruments=instruments(self.effectsBus,self.bank.index.tones)
	end
	self.fx=Effects.new(self.bank,self.clips)
	self.step=Run.Heartbeat:Connect(function(dt)
		self:update(os.clock(),dt)
	end)
	return self
end
function Music:prime(slot)
	if not self.clips then return end
	local index=self.bank.index
	local song=index.songs[slot] or index.ambience[slot]
	if song and not (self.current and self.current.bus.Name==song[1]) then
		self.clips:prime(song[1])
	end
end
function Music:volume(setting,sfx)
	self.target=math.clamp(setting*.1,0,1)
	self.fx.goal=math.clamp(sfx*.1,0,1)
end
function Music:effects(dt)
	local fx=self.fx
	fx:step(if self.clips then dt else math.min(dt,.16))
	if not self.instruments then
		local needed=fx.noise>0 or fx.hat>0
		for _,note in fx.slots do if note.volume>0 then needed=true break end end
		if not needed then return end
		self.instruments=instruments(self.effectsBus,self.bank.index.tones)
	end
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
			self:prime("title")
			return
		end
		self:start(slot)
		self.fx:begin(tonumber(slot)~=nil,from=="title")
		if self.clips then
			if slot=="title" then
				self:prime("Lounge")
				self.clips:prime("sfxselect")
				self.clips:prime("sfxswipe")
			elseif slot=="Lounge" then
				self:prime("Station")
				for _,key in {"phone","glass","actorDive","bump","bumpAlt","repost"} do
					self.clips:prime("sfx"..key)
				end
			elseif slot=="Station" or tonumber(slot) then
				for key in self.fx.config do
					if key~="intro" and key~="arcane" then self.clips:prime("sfx"..key) end
				end
			elseif slot=="Finale" then self:prime("Court") end
		end
	else self.fx:cue(message) end
end
function Music:start(slot)
	local index=self.bank.index
	local song=index.songs[slot] or index.ambience[slot]
	local name=song[1]
	release(self.previous)
	self.previous=nil
	local old=self.current
	if old and old.bus.Name==name then
		-- Retry re-arms the same song. Reuse its players; crossfading
		-- two playheads of it produced a second, time-shifted melody.
		old.bus.Volume=0
		if old.clip then self.clips:reset(old.clip) end
		old.start,old.song=os.clock(),song
		self.output:SetAttribute("Slot",slot)
		apply(old,0)
		return
	end
	if old then
		old.exitLevel=old.bus.Volume
		self.previous=old
	end
	local nextBus=bus(self.output,name)
	local clip=self.clips and self.clips:take(name,nextBus,true)
	local start=os.clock()
	self.current={bus=nextBus,index=index,song=song,start=start,bank=self.bank,clips=self.clips,clip=clip}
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
	apply(deck,f,age)
	deck.bus.Volume=level
	local old=self.previous
	if old then
		local prev,_,_,ended=A.frame(old.index,old.song,math.max(0,now-old.start),self.target)
		if secondary<=0 or ended or old.exitLevel<=0 then
			release(old)
			self.previous=nil
		else
			apply(old,prev,now-old.start)
			-- A transition during fade-in must not turn the old deck up.
			old.bus.Volume=math.min(old.bus.Volume,secondary,old.exitLevel*secondary/self.target)
		end
	end
end
function Music:destroy()
	self.step:Disconnect()
	self.master:Destroy()
	self.current,self.previous=nil,nil
end
return Music
