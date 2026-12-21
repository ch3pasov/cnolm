-- World-space systems carried by the two visual prefabs. Simulation uses
-- the same fixed clock as steering. Every viewport observes the same dots.
local R=if game then nil else require("@lune/roblox")
local V,C=Vector3 or R.Vector3,CFrame or R.CFrame
local Data=if game then require(script.Parent.VapourData) else require("./VapourData")
local Boost=if game then require(script.Parent.Boost) else require("./Boost")
local Road=if game then require(script.Parent.Road) else require("./Road")
local PlayerRandom=if game then require(script.Parent.PlayerRandom) else require("./PlayerRandom")
local Vapour={}
local word=buffer.create(4)
local function f32(x)
	buffer.writef32(word,0,x)
	return buffer.readf32(word,0)
end
local dt=f32(1/60)
local function curve(keys,t)
	local i=if t<=keys[2][1] then 1 else 2
	local a,b=keys[i],keys[i+1]
	local d=b[1]-a[1]
	local u=math.clamp((t-a[1])/d,0,1)
	return a[2]+(b[2]-a[2])*u*u*(3-2*u)+d*u*(1-u)*(a[4]*(1-u)-b[3]*u)
end

Vapour.curve=curve
function Vapour.appearance(d,t)
	local keys=d.alpha
	local a=keys[1]
	local alpha=0
	for i=2,#keys do
		local b=keys[i]
		if t<=b[1] then
			alpha=a[2]+(b[2]-a[2])*math.clamp((t-a[1])/(b[1]-a[1]),0,1)
			break
		end
		a=b
	end
	local function channel(i)
		local c=d.tint[i]
		return d.color[i]*(c+(255-c)*t)/65025
	end
	return d.scale*curve(d.size,t),alpha,channel(1),channel(2),channel(3)
end

function Vapour.new(kind,seed)
	local d=Data[kind]
	seed=seed or 1
	return {kind=kind,d=d,last=V.new(unpack(d.prefab)),dots={},serial=0,
		phase=0,credit=0,init=PlayerRandom.new(seed),shape=PlayerRandom.new(seed+1)}
end
local function advance(d,p,h)
	local world=V.new(0,0,-curve(d.worldZ,p.age/p.life))
	local v=p.v+world
	if d.gravity then
		-- The velocity limiter acts on the combined velocity, including
		-- wind. Only the persistent component is stored for the next step.
		v-=V.yAxis*(9.81*d.gravity*h)
		local speed=v.Magnitude
		if speed>d.limit then v*=1-d.dampen*(1-d.limit/speed) end
		p.v=v-world
	end
	p.drawVelocity=v
	p.pos+=v*h
	p.age+=h
end
local function birth(s,cf,h,draw)
	local d=s.d
	s.serial+=1
	-- Separate initial and shape streams. The ring emits from its edge,
	-- the cone from its disk. Size and direction must not consume life draws.
	local life=f32(d.shortest+f32(s.init:value()*(d.longest-d.shortest)))
	s.init:discard(1)
	local x,y
	if draw then
		x,y,life=draw(s.serial)
	elseif s.kind=="boost" then
		local phi=s.shape:range(0,6.2831854820251465)
		x,y=d.radius*math.cos(phi),d.radius*math.sin(phi)
	else
		local uv=s.shape:disk()
		x,y=d.radius*uv.X,d.radius*uv.Y
	end
	local radial=cf.RightVector*x+cf.UpVector*y
	local v=(cf.LookVector+radial*(d.cone/d.radius)).Unit*d.initial
	local delta=cf.Position-s.last
	local dot={serial=s.serial,seed=s.init.d,pos=cf.Position+radial-delta*(h/dt),life=life,age=0,
		v=v+delta*(d.inherit/dt)}
	advance(d,dot,h)
	table.insert(s.dots,dot)
end

function Vapour.step(s,cf,enabled,draw)
	local list=s.dots
	local count=0
	for _,dot in list do
		if dot.age+dt<dot.life then
			advance(s.d,dot,dt)
			count+=1
			list[count]=dot
		end
	end
	for i=#list,count+1,-1 do list[i]=nil end
	-- The loop clock keeps running when emission is disabled. In the
	-- player the phase is a float and .25 is still the end of the loop.
	-- Rounding the rate to 1.25 dots per tick shifts the 24th birth.
	local before=s.phase
	local phase=f32(before+dt)
	local burst=before==0 or before==s.d.period
	if phase>s.d.period then phase=f32(phase-s.d.period) end
	s.phase=phase
	if enabled then
		local elapsed=if phase<before then f32(phase+(s.d.period-before)) else f32(phase-before)
		s.credit=f32(s.credit+f32(s.d.rate*elapsed))
		local n=math.floor(s.credit)
		s.credit-=n
		for j=0,n-1 do birth(s,cf,(s.credit+j)/s.d.rate,draw) end
		if burst then
			for _=1,s.d.burst do birth(s,cf,0,draw) end
		end
	end
	s.last=cf.Position
end

function Vapour.transform(kind,base)
	local offset=Data[kind].offset
	if kind=="boost" then
		return base*C.new(unpack(offset))*C.Angles(0,math.pi,0)
	end
	local f=base.LookVector*V.new(1,0,1)
	if f.Magnitude<1e-6 then f=-V.xAxis end
	return Road.lookAt(base.Position,base.Position+f,V.yAxis)*C.new(unpack(offset))*C.Angles(math.pi*.5,0,0)
end

function Vapour.tick(p,enabled)
	if not enabled or p.mode~="ride" then p.vapour=nil return end
	if not p.vapour or p.respawns~=p.vapour.spawn then p.vapour={spawn=p.respawns} end
	for i,kind in {"boost","dive"} do
		local on=if kind=="boost" then p.boostTime>0 else p.diving
		local s=p.vapour[kind]
		if not s then
			if not on then continue end
			-- The native seed depends on emitter creation order. Use the
			-- first single-player pair and isolate additional riders.
			s=Vapour.new(kind,4940+(if i==1 then 4 else 0)+(p.id-1)*8+p.respawns*16)
			p.vapour[kind]=s
		end
		local follow=if i==1 then Boost.sight(p) elseif p.body then p.body.rotation+p.pos
			elseif p.flight then p.flight.cf else Road.lookAt(p.pos,p.pos+p.frame.f)
		Vapour.step(s,Vapour.transform(kind,follow),on)
	end
end
return Vapour
