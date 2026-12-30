-- One server clock for the existing two-player cabinet. A client can
-- submit its own controls and acknowledge a scene. It never proposes
-- positions, a partner's inputs, a score, the course number or a seed.
local Relay={}
Relay.__index=Relay
local function integer(n,lo,hi)
	return type(n)=="number" and n>=lo and n<=hi and n%1==0
end
function Relay.new(stream,send,seed,training,final)
	return setmetatable({stream=stream,send=send,seed=seed,level=if training then 0 else 1,
		final=final,epoch=0,phase="new",time=0},Relay)
end
function Relay:both(...)
	self.send(1,...)
	self.send(2,...)
end
function Relay:stop(reason,seat)
	if self.phase=="end" then return end
	self.phase="end"
	self:both("end",reason,seat)
end
function Relay:load(scene)
	self.epoch+=1
	self.phase,self.scene="loading",if scene=="Next" then "Station" else scene
	self.deadline=self.time+120
	self.paused,self.mark,self.handOff=nil,nil,nil
	self.resetRequested=nil
	self.frames,self.acc=0,0
	self.ready,self.ack,self.seen={},{0,0},{self.time,self.time}
	self.inputs={buffer.create(self.stream.stride),buffer.create(self.stream.stride)}
	self.profileAt,self.profilePending={-1,-1},{}
	self:both("load",self.epoch,scene,self.level,self.seed())
end
function Relay:readyAt(i,avatar)
	if self.phase~="loading" or self.ready[i]~=nil or type(avatar)~="boolean" then return end
	self.ready[i]=avatar
	if self.ready[1]==nil or self.ready[2]==nil then return end
	self.phase="running"
	self.deadline=nil
	self.seen={self.time,self.time}
	self:both("go",self.epoch,self.ready[1] and self.ready[2])
end
function Relay:input(i,ack,raw)
	if self.phase~="running" or not integer(ack,self.ack[i],self.frames)
		or not self.stream.valid(raw) then return false end
	self.ack[i],self.seen[i]=ack,self.time
	if not self.paused then self.stream.merge(self.inputs[i],raw) end
	return true
end
-- The camera already runs in the station. Keep the same stream through
-- boarding, including the 33 launch ticks and the first rider's head start.
function Relay:riding(i,tick,code)
	if self.scene~="Station" or not integer(tick,1,self.frames) or not integer(code,0,99) then return end
	local old=self.handOff
	if not old then
		self.handOff={seat=i,tick=tick,code=code,untilTime=self.time+12}
	elseif old.seat~=i then
		if old.tick~=tick or old.code~=code then self:stop("sync") return end
		self.handOff=nil
		self.scene="Race"
		if self.resetRequested then self:load("Race") end
	end
end
local function accepts(scene,kind)
	if scene=="Lounge" then return kind=="station" end
	return kind=="advance" or kind=="retry" or kind=="title"
end
function Relay:resume()
	self.paused,self.deadline=nil,nil
	-- Neither player sends controls while paused. Start the silence
	-- and boarding deadlines when both can consume frames again.
	self.seen[1],self.seen[2]=self.time,self.time
	if self.handOff then self.handOff.untilTime=self.time+12 end
	self:both("resume",self.epoch)
end
function Relay:boundary(i,kind,tick,code)
	if not accepts(self.scene,kind) or not integer(tick,1,self.frames)
		or not integer(code,0,2147483647) then return end
	local old=self.mark
	if not old then
		-- One player already crossed while the other's pause was in
		-- flight. Let the trailing client drain its existing frames.
		if self.paused then self:resume() end
		-- The peer may still be playing the tail of this batch. Freeze
		-- the stream until both have consumed the same transition.
		self.mark={seat=i,kind=kind,tick=tick,code=code}
		self.deadline=self.time+15
	elseif old.seat~=i then
		if old.tick~=tick or old.kind~=kind or old.code~=code
			or (self.scene=="Station" and kind~="station") then
			self:stop("sync")
		elseif kind=="title" then self:stop("title")
		elseif kind=="station" then self:load("Station")
		elseif kind=="retry" then self:load("Race")
		elseif self.level==self.final then self:stop("finale")
		else
			self.level+=1
			self:load("Next")
		end
	end
end
function Relay:command(i,op,epoch,a,b,c)
	if (i~=1 and i~=2) or epoch~=self.epoch or self.phase=="end" then return end
	if op=="ready" then self:readyAt(i,a) return end
	if self.phase~="running" then return end
	if op=="input" then self:input(i,a,b)
	elseif op=="profile" and self.stream.decodeProfile(a) then
		-- Reliable messages can arrive together after a stall. Always
		-- deliver the newest layout, with at most one pending per seat.
		if self.time-self.profileAt[i]>=.075 then
			self.profileAt[i],self.profilePending[i]=self.time,nil
			self.send(3-i,"profile",epoch,a)
		else self.profilePending[i]=a end
	elseif op=="ride" then self:riding(i,a,b)
	elseif op=="edge" then self:boundary(i,a,b,c)
	elseif op=="pause" and not self.mark and not self.paused then
		self.paused=i
		self.deadline=self.time+120
		for _,buf in self.inputs do buffer.fill(buf,0,0) end
		self:both("pause",epoch,i)
	elseif op=="resume" and self.paused and not self.mark then
		self:resume()
	elseif op=="reset" and not self.mark then
		-- The other seat can still be finishing its last station tick.
		if self.handOff then self.resetRequested=true
		else self:load(self.scene) end
	end
end
function Relay:step(dt)
	if self.phase=="end" then return end
	self.time+=dt
	if self.deadline and self.time>self.deadline then
		self:stop(if self.mark then "sync" else "timeout")
		return
	end
	if self.phase~="running" or self.paused or self.mark then return end
	for i,profile in self.profilePending do
		if self.time-self.profileAt[i]>=.075 then
			self.profileAt[i],self.profilePending[i]=self.time,nil
			self.send(3-i,"profile",self.epoch,profile)
		end
	end
	if self.handOff and self.time>self.handOff.untilTime then self:stop("sync") return end
	if self.time-math.min(self.seen[1],self.seen[2])>20 then self:stop("timeout") return end
	local stream=self.stream
	self.acc=math.min(stream.maxBatch,self.acc+dt*stream.hz)
	local left=48-self.frames+math.min(self.ack[1],self.ack[2])
	local count=math.min(left,math.floor(self.acc+1e-5))
	-- Don't wait for a second tick on a healthy link. A late heartbeat
	-- still batches up to maxBatch consecutive pairs in the same event.
	if count<1 then return end
	self.acc=math.max(0,self.acc-count)
	local buf=buffer.create(count*stream.pair)
	for k=1,count do
		local join=self.frames==0 and self.scene=="Lounge"
		for i=1,2 do
			stream.sample(buf,(k-1)*stream.pair+(i-1)*stream.stride,self.inputs[i],join)
		end
		self.frames+=1
	end
	self:both("frames",self.epoch,self.frames,buf)
end
return Relay
