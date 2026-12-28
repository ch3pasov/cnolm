-- A tick has two independent input records. Axis precision matches a Roblox
-- thumbstick. Only held values repeat. Down edges and phone taps last one tick.
local Stream={stride=9,pair=18,hz=60,maxBatch=8}
Stream.__index=Stream
local band,bor=bit32.band,bit32.bor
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
	return setmetatable({sent=0,used=0,queue={},time=0},Stream)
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
function Stream:budget(dt)
	local n=self.sent-self.used
	self.time=math.min(self.time+dt*Stream.hz,12)
	-- Discard clock debt when the channel is dry. Banking the debt
	-- consumes each two-tick packet in a single render, turning a
	-- steady 60 Hz race into 30 Hz even on a perfectly clean link.
	local steps=math.floor(self.time+1e-5)
	self.time=math.max(0,self.time-steps)
	self.stalled=steps>n or (self.stalled and steps==0)
	-- Ease through a small backlog. Spend extra ticks only after a stall.
	return math.min(n,steps+math.clamp(n-steps-2,0,4))
end
function Stream:pop()
	if self.used>=self.sent then return end
	self.used+=1
	local item=self.queue[self.used]
	self.queue[self.used]=nil
	return item
end
return Stream
