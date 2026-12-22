-- The same cue stream drives the native mixer and this standalone arrangement.
-- Preserve attacks and all four continuous layers. When several sounds overlap
-- keep the strongest partials on a bounded set of reusable oscillators.
local A=if game then require(script.Parent.Arrangement) else require("./Arrangement")
local FX={}
FX.__index=FX
local clamp,min,max=math.clamp,math.min,math.max
local loops={"slide","wind","boost","dive"}

function FX.new(bank,clips)
	local index=bank.index
	local self=setmetatable({bank=bank,index=index,config=index.effects,
		layers={},cache={},notes={},slots={},serial=0,age=0,events=0,
		goal=1,beds={},clips=clips},FX)
	for i=1,index.tones do self.slots[i]={rate=0,volume=0} end
	return self
end
function FX:voice(key,loop)
	local cfg=self.config[key]
	assert(cfg,key)
	local clip=self.clips and self.clips:effect(key,loop)
	if clip then
		for i,v in self.layers do
			if v.clip==clip then table.remove(self.layers,i) break end
		end
	end
	self.serial+=1
	local layer={tag=self.serial*32,key=key,clip=clip,spec=self.index["sfx"..key],
		time=0,loop=loop,volume=if loop then 0 else cfg.gain*self.goal,
		rate=if loop then cfg.low else cfg.low+(cfg.high-cfg.low)*math.random()}
	table.insert(self.layers,layer)
	return layer
end

function FX:fire(key)
	if key=="bump" then
		if math.random()<.5 then key="bumpAlt" end
	elseif key=="laugh" then key="laugh"..math.random(1,3) end
	if not self.config[key] then return end
	-- Four simultaneous pickups occur in the reference. Keep independent
	-- phase and pitch for each, retiring the oldest effect in a long burst.
	if #self.layers>=8+4*#self.beds then
		for i,v in self.layers do
			if not v.loop then
				if v.clip then self.clips:reset(v.clip) end
				table.remove(self.layers,i)
				break
			end
		end
	end
	self:voice(key,false)
	self.events+=1
end

function FX:begin(race,first)
	if self.clips then
		for _,v in self.layers do self.clips:reset(v.clip) end
	end
	table.clear(self.layers)
	table.clear(self.beds)
	self.race=race
	if race and first then self:fire("laugh") end
end

-- Integer transport preserves the same five decimal places for both
-- players. Each bed owns its playhead, even when the other is silent.
function FX:ride(i,signal)
	local bed=self.beds[i]
	if not bed then
		bed={}
		self.beds[i]=bed
		for j,key in loops do bed[j]=self:voice(key,true) end
	end
	local fields=signal:split(",")
	for j=1,4 do bed[j].volume=tonumber(fields[j])*.00001 end
	bed[1].rate=tonumber(fields[5])*.00001
end
function FX:cue(cue)
	if cue=="select" or cue=="swipe" then self:fire(cue)
	elseif cue:sub(1,4)=="hit " then
		for key in cue:sub(5):gmatch("%S+") do self:fire(key) end
	elseif self.race then
		if cue=="won" or cue=="lost" then
			for _,bed in self.beds do
				for _,v in bed do
					v.volume=0
					if v.clip then self.clips:reset(v.clip) v.clip=nil end
				end
			end
			self:fire(if cue=="won" then "finish" else "scream")
		elseif cue:sub(1,5)=="ride " then
			local words=cue:split(" ")
			for j=2,#words do self:ride(j-1,words[j]) end
		end
	end
end

local function rank(x,y)
	return x.weight>y.weight
end
function FX:sample(dt)
	local notes=self.notes
	local index=self.index
	local n,noise,hat=0,0,0
	for i=#self.layers,1,-1 do
		local layer=self.layers[i]
		local t=layer.time
		local gain=layer.volume
		layer.time+=dt*layer.rate
		if t>=layer.spec.duration then
			if not layer.loop then
				if layer.clip then self.clips:reset(layer.clip) end
				table.remove(self.layers,i)
				continue
			end
			t%=layer.spec.duration
			layer.time=t+dt*layer.rate
		end
		if layer.clip and self.clips:play(layer.clip,t,gain,layer.rate) then continue end
		if gain<.0001 then continue end
		local offset=min(math.floor(t*index.tick),layer.spec.frames-1)*index.stride
		local bytes=self.cache[layer.key]
		if not bytes then
			bytes=self.bank:buffer("sfx"..layer.key)
			self.cache[layer.key]=bytes
		end
		for j=1,index.tones do
			local rate,power=A.note(bytes,offset)
			offset+=3
			if power<.002 then continue end
			n+=1
			local a=notes[n] or {}
			notes[n]=a
			a.voice=layer.tag+j
			a.rate=rate*layer.rate
			a.volume=power*gain
			a.weight=a.volume*clamp(math.sqrt(rate),.44,1.5)
		end
		noise+=(A.noise(bytes,offset)*gain)^2
		hat+=(A.noise(bytes,offset+1)*gain)^2
	end
	for i=#notes,n+1,-1 do notes[i]=nil end
	if n>index.tones then table.sort(notes,rank) end
	self.noise,self.hat=min(4,math.sqrt(noise)),min(4,math.sqrt(hat))
	for _,v in self.slots do v.volume=0 end
	local assigned=self.assigned or {}
	self.assigned=assigned
	table.clear(assigned)
	for i,v in self.slots do if v.voice then assigned[v.voice]=i end end
	for i=1,min(n,#self.slots) do
		local a=notes[i]
		local at=assigned[a.voice]
		if at then
			local v=self.slots[at]
			v.rate,v.volume=a.rate,a.volume
		end
	end
	local j=1
	for i=1,min(n,#self.slots) do
		local a=notes[i]
		if assigned[a.voice] then continue end
		while self.slots[j].volume>0 do j+=1 end
		local v=self.slots[j]
		v.rate,v.volume,v.voice=a.rate,a.volume,a.voice
		j+=1
	end
	for _,v in self.slots do if v.volume==0 then v.voice=nil end end
end

function FX:step(dt)
	self:sample(dt)
end
return FX
