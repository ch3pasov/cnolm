-- Level 1's ParticleContainer. It is prewarmed and never stops when the
-- player moves the camera away. Both lenses share the particle clock.
local api=if game then nil else require("@lune/roblox")
local Random=if game then require(script.Parent.PlayerRandom) else require("./PlayerRandom")
local Vapour=if game then require(script.Parent.Vapour) else require("./Vapour")
local V=(Vector3 or api.Vector3).new
local C=(CFrame or api.CFrame).new
local curve=Vapour.curve
local h=1/60
local Mist={}
Mist.__index=Mist

function Mist.advance(d,p,dt)
	-- Velocity over Lifetime acts in world coordinates. It is added
	-- after integration and is not part of the next frame's velocity.
	local wind=curve(d.drift,p.age/p.life)
	p.v+=V(0,d.gravity*dt,0)
	p.velocity=p.v+V(0,0,wind)
	p.pos+=p.velocity*dt
	p.age+=dt
end

local function emit(s,age)
	local seed,d=s.rng,s.data
	local point=V(seed:range(-.5,.5),seed:range(-.5,.5),seed:range(-.5,.5))
	local p=table.remove(s.pool) or {}
	p.size=seed:range(d.initial[1],d.initial[2])
	p.life=seed:range(d.life[1],d.life[2])
	p.age,p.pos,p.v=0,s.origin*(s.box*point),s.velocity
	Mist.advance(d,p,age)
	s.dots[#s.dots+1]=p
end

function Mist:tick()
	local d=self.data
	local count=0
	for _,p in self.dots do
		if p.age+h>=p.life then
			self.pool[#self.pool+1]=p
		else
			Mist.advance(d,p,h)
			count+=1
			self.dots[count]=p
		end
	end
	for i=count+1,#self.dots do self.dots[i]=nil end
	local phase=self.frame%self.period
	for _,b in d.bursts do
		if phase==math.round(b[1]*60) then
			for _=1,b[2] do emit(self,h) end
		end
	end
	self.credit+=d.rate*h
	while self.credit>=1-1e-10 do
		self.credit-=1
		emit(self,math.max(0,self.credit/d.rate))
	end
	self.frame+=1
end

function Mist.new(d,seed)
	local origin=C(unpack(d.origin))
	local period=math.round(60*d.period)
	local self=setmetatable({data=d,origin=origin,velocity=origin.LookVector*d.speed,period=period,
		box=V(unpack(d.box)),rng=Random.new(seed),credit=0,dots={},pool={},frame=0},Mist)
	-- Round up to full cycles to keep the two emission bursts in phase.
	for _=1,period*math.ceil(60*d.life[2]/period)+2 do self:tick() end
	return self
end

local function sample(keys,u)
	local i=2
	while i<#keys and u>keys[i][1] do i+=1 end
	local a,b=keys[i-1],keys[i]
	return a,b,math.clamp((u-a[1])/(b[1]-a[1]),0,1)
end
function Mist.appearance(d,p,t)
	local a,b,k=sample(d.hue,t)
	local x,y,f=sample(d.opacity,t)
	local alpha=x[2]+f*(y[2]-x[2])
	return curve(d.size,t)*p.size,alpha,a[2]+k*(b[2]-a[2]),a[3]+k*(b[3]-a[3]),a[4]+k*(b[4]-a[4])
end
return Mist
