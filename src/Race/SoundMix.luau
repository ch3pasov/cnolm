-- One AudioLooper bank per coffin. Both outputs consume the same four
-- envelopes. Only the Mac log transport coalesces changes to 30 Hz.
local Mix={}
Mix.__index=Mix
local clamp,min,max=math.clamp,math.min,math.max
local notices={JUMP="jump",SHATTER="shatter",CHECKPOINT="checkpoint",PAD="pad",
	["+1"]="like",["+3"]="repost",["+1 LIFE"]="heart"}
local function curve(keys,t)
	local a,b=keys[1],keys[2]
	local span=b[1]-a[1]
	t=clamp((t-a[1])/span,0,1)
	local u=1-t
	return u*u*(1+2*t)*a[2]+t*t*(3-2*t)*b[2]+span*t*u*(u*a[4]-t*b[3])
end
local function towards(v,target,dt)
	return clamp(v+clamp(target-v,-dt,dt),0,1)
end
local function reset(q)
	q.slide,q.wind,q.boost,q.dive,q.pitch=0,0,0,0,1
end
-- TurnOff keeps the last pitch and lowers the target to zero. A slider
-- affects the target before MoveTowards, never the size of its step.
function Mix.advance(q,index,dt,volume,speed,air,slide,wind,boost,dive)
	local cfg=index.effects
	if slide then q.pitch=curve(cfg.slide.pitchCurve,speed/index.maxSpeed) end
	local gust=if wind then curve(cfg.wind.volumeCurve,min(1,air/index.windRiseSeconds)) else 0
	q.slide=towards(q.slide,if slide then cfg.slide.gain*volume else 0,dt)
	q.wind=towards(q.wind,gust*volume,dt)
	q.boost=towards(q.boost,if boost then cfg.boost.gain*volume else 0,dt)
	q.dive=towards(q.dive,if dive then cfg.dive.gain*volume else 0,dt)
end
function Mix.new(index,slow)
	return setmetatable({index=index,players={},edges={},last=-1,interval=if slow then 1/30 else 0},Mix)
end
local function add(self,name)
	if name then table.insert(self.edges,name) end
end
function Mix:sample(sim,level)
	local now=sim.time
	if self.time==now then return end
	local dt=if self.time then clamp(now-self.time,0,.16) else 1/60
	self.time=now
	for i,p in sim.players do
		local q=self.players[i]
		if not q then
			q={boosting=false,landingId=p.landingId,bumpAt=p.bumpAt}
			self.players[i]=q
			p.soundEvents={}
		end
		if q.respawns~=p.respawns then
			reset(q)
			q.respawns=p.respawns
			add(self,"respawn")
		end
		-- Land and shatter can occur in the same step. Unity has already
		-- played the contact before OnCollisionEnter removes the body.
		if p.landingId~=q.landingId then add(self,"land") end
		if p.bumpAt~=q.bumpAt and p.bumpAt>=0 then add(self,"bump") end
		for _,kind in p.soundEvents do add(self,notices[kind]) end
		table.clear(p.soundEvents)
		local boost=p.mode=="ride" and p.boostTime>0
		if p.mode=="ride" and not p.awaitImpulse then
			if boost and not q.boosting then add(self,"thrust") end
			local slide=if p.slideLoop==nil then p.ground else p.slideLoop
			Mix.advance(q,self.index,dt,level,p.vel:Dot(p.frame.f),p.air,slide,not slide,boost,p.diving)
		else
			-- The loop sources are children of the shattered shell.
			reset(q)
		end
		q.boosting,q.landingId,q.bumpAt=boost,p.landingId,p.bumpAt
	end
end
local function quantize(x)
	return math.round(x*100000)
end
function Mix.signal(q)
	return string.format("%d,%d,%d,%d,%d",quantize(q.slide),quantize(q.wind),quantize(q.boost),quantize(q.dive),quantize(q.pitch))
end
function Mix:flush(emit)
	if not self.time then return end
	local edges=self.edges
	if #edges>0 or self.time+1e-7>=self.last+self.interval then
		local msg="ride "..Mix.signal(self.players[1])
		if self.players[2] then msg..=" "..Mix.signal(self.players[2]) end
		if msg~=self.lastMessage then
			self.lastMessage,self.last=msg,self.time
			emit(msg)
		end
	end
	-- Limit each line, not the number of pickups heard in a render frame.
	for i=1,#edges,10 do emit("hit "..table.concat(edges," ",i,min(#edges,i+9))) end
	table.clear(edges)
end
return Mix
