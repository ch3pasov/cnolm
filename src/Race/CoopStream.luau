-- A tick has two independent input records. Axis precision matches a Roblox
-- thumbstick. Only held values repeat. Down edges and phone taps last one tick.
local Stream={stride=9,pair=18,hz=60,maxBatch=8}
Stream.__index=Stream
local band,bor=bit32.band,bit32.bor
-- Presentation only. Send the six bindings on changes, never typed
-- characters or arbitrary text. KeyCode values are stable across devices.
local byName,byValue={},{}
local codes=(Enum or require("@lune/roblox").Enum).KeyCode
for _,key in codes:GetEnumItems() do
	if key.Value>0 and key.Value<1000 then
		byName[key.Name],byValue[key.Value]=key.Value,key.Name
	end
end
local devices={"keyboard","gamepad","touch"}
function Stream.profile(device,keys)
	local id=table.find(devices,device)
	if not id then return end
	-- A stick or touchscreen needs no keyboard information.
	local b=buffer.create(if id==1 then 13 else 1)
	buffer.writeu8(b,0,id)
	if id==1 then
		for i=1,6 do
			local key=byName[keys[i]]
			if not key then return end
			buffer.writeu16(b,2*i-1,key)
		end
	end
	return b
end
function Stream.decodeProfile(b)
	if typeof(b)~="buffer" or buffer.len(b)<1 then return end
	local device=devices[buffer.readu8(b,0)]
	if not device then return end
	if device~="keyboard" then
		if buffer.len(b)==1 then return device end
		return
	end
	if buffer.len(b)~=13 then return end
	local keys=table.create(6)
	for i=1,6 do
		local name=byValue[buffer.readu16(b,2*i-1)]
		if not name or table.find(keys,name) then return end
		keys[i]=name
	end
	return device,keys
end
local function flags(u)
	return (if u.jump then 1 else 0)+(if u.dive then 2 else 0)+(if u.press then 4 else 0)
		+(if u.divePress then 8 else 0)+(if u.result then 16 else 0)
end
function Stream.write(buf,offset,u)
	buffer.writef32(buf,offset,u.x)
	buffer.writef32(buf,offset+4,u.y)
	buffer.writeu8(buf,offset+8,flags(u))
end
function Stream.read(buf,offset)
	local f=buffer.readu8(buf,offset+8)
	return {x=buffer.readf32(buf,offset),y=buffer.readf32(buf,offset+4),
		jump=band(f,1)~=0,dive=band(f,2)~=0,press=band(f,4)~=0,divePress=band(f,8)~=0,
		result=band(f,16)~=0}
end
function Stream.pack(u)
	local buf=buffer.create(Stream.stride)
	Stream.write(buf,0,u)
	return buf
end
function Stream.valid(buf)
	return typeof(buf)=="buffer" and buffer.len(buf)==Stream.stride
		and math.abs(buffer.readf32(buf,0))<=1 and math.abs(buffer.readf32(buf,4))<=1
		and buffer.readu8(buf,8)<32
end
function Stream.merge(state,buf)
	local down=band(buffer.readu8(state,8),28)
	buffer.copy(state,0,buf)
	buffer.writeu8(state,8,bor(down,buffer.readu8(buf,8)))
end
function Stream.sample(target,offset,state,join)
	buffer.copy(target,offset,state)
	local f=buffer.readu8(state,8)
	if join then buffer.writeu8(target,offset+8,bor(f,4)) end
	buffer.writeu8(state,8,band(f,3))
end

-- The reliable channel carries numbered, contiguous batches. Rendering
-- never invents a missing tick, and a slow display can catch up on the
-- next frame. The server bounds the unread window using acknowledgments.
function Stream.new()
	return setmetatable({sent=0,used=0,queue={},time=0,lead=0},Stream)
end
function Stream:push(last,buf)
	local n=buffer.len(buf)/Stream.pair
	if n<1 or n%1~=0 or n>Stream.maxBatch or last~=self.sent+n or last-self.used>120 then return false end
	for i=1,n do
		local offset=(i-1)*Stream.pair
		self.queue[self.sent+i]={Stream.read(buf,offset),Stream.read(buf,offset+Stream.stride)}
	end
	self.sent=last
	return true
end
-- Only react to an input after the server has delivered the pair.
-- Small changes in analog noise need the ordinary jitter buffer.
local function gesture(pair,previous,seat)
	local u=pair[seat]
	if u.press or u.divePress or u.result then return true end
	local old=previous and previous[seat]
	if not old then return u.jump or u.dive or math.abs(u.x)>.15 or math.abs(u.y)>.15 end
	return u.jump~=old.jump or u.dive~=old.dive
		or math.abs(u.x-old.x)>.15 or math.abs(u.y-old.y)>.15
end
function Stream:budget(dt,seat)
	local n=self.sent-self.used
	self.time=math.min(self.time+dt*Stream.hz,12)
	-- Discard clock debt when the channel is dry. Banking the debt
	-- consumes each two-tick packet in a single render, turning a
	-- steady 60 Hz race into 30 Hz even on a perfectly clean link.
	local steps=math.floor(self.time+1e-5)
	self.time=math.max(0,self.time-steps)
	self.stalled=steps>n or (self.stalled and steps==0)
	-- Leave at most one extra tick for jitter. This also paces 30 Hz
	-- delivery at 60 Hz without adding a permanent two-frame delay.
	local count=math.min(n,steps+math.clamp(n-steps-1,0,4))
	if seat then
		-- A local edge in the spare pair can use this render. Never
		-- invent a tick, pop out of order or uncap catch-up after a hitch.
		local first=self.used+1
		local last=self.used+count
		if count==steps and n==count+1 and gesture(self.queue[last+1],self.queue[last] or self.last,seat) then
			count+=1
			last+=1
		end
		self.lead=math.max(0,self.lead-count*.125)
		if last>=first and gesture(self.queue[last],self.queue[last-1] or self.last,seat) then
			-- Zero interpolation would show the pose before this input.
			-- Reveal half the new interval now, then ease back to the
			-- normal sample time over four ticks. Physics stays at 60 Hz.
			self.lead=.5
		end
	end
	return count
end
function Stream:alpha()
	if self.stalled then return 1 end
	return self.lead+(1-self.lead)*self.time
end
function Stream:pop()
	if self.used>=self.sent then return end
	self.used+=1
	local item=self.queue[self.used]
	self.queue[self.used]=nil
	self.last=item
	return item
end
return Stream
