-- The five camera shots after the heart. The first four use the measured
-- 60 Hz tracks. The last one orbits indefinitely while counting live scores.
local api=if game then nil else require("@lune/roblox")
local CF=CFrame or api.CFrame
local Road=if game then require(script.Parent.Road) else require("./Road")
local C=CF.new
local Finale={}
Finale.__index=Finale
local dt=1/60
local clamp=math.clamp
local function unit(k) return clamp(k,0,1) end

function Finale.new(meta,level,count,points)
	local limit=0
	for i=1,count do limit=math.max(limit,points[i]) end
	local pivot=C(unpack(meta.spin))
	local eye=C(unpack(meta.eye))
	return setmetatable({meta=meta,level=level,count=count,points=points,limit=limit,
		scene="Finale",time=0,frames=0,cut=1,index=0,cues={},pivot=pivot,spin=pivot,eye=eye,
		previous=eye,rate=0,ready=false,total=0},Finale)
end

-- The camera moves towards the previous spin, then arms a two-second
-- delay once it first comes within 8.6 metres of the throne.
function Finale:orbit()
	local t=(self.index+1)*dt
	local focus=self.pivot.Position
	local p=self.eye.Position
	local near=(p-focus).Magnitude<8.6
	self.rate=math.min(4,self.rate+dt*.5)
	p=p:Lerp(focus+self.spin.LookVector*5,self.rate*dt)
	if near then
		if not self.boom then
			self.boom=self.index
			self.countAt=self.index+121
			table.insert(self.cues,{"court"})
		end
		self.spin=C(focus)*CF.fromEulerAnglesYXZ(-math.rad(math.sin(t*4)*10),-math.rad(105+math.sin(t*2)*25),0)
	end
	self.previous=self.eye
	self.eye=Road.lookAt(p,focus)
	if self.countAt then
		self.total=clamp(self.index-self.countAt+1,0,self.limit)
		self.ready=self.index>=self.countAt+self.limit
		local a,b=self.points[1],self.points[2] or 0
		if self.total>math.min(a,b) and not self.champion then
			self.champion=if a>b then 1 else 2
			self.crowned=self.index
		end
	end
end
function Finale:tick()
	self.frames+=1
	self.time=self.frames*dt
	self.index+=1
	if self.cut<5 and self.index>=self.meta.frames[self.cut] then
		self.cut+=1
		self.index=0
	end
	if self.cut==5 then self:orbit() end
end
function Finale:skip()
	-- Do not advance thousands of skeleton samples on skip. Only the small
	-- camera integrator has history and it runs for a bounded interval.
	if self.ready then return end
	if self.cut~=5 then
		self.cut=5
		self.index=0
		self.frames=0
		for _,n in self.meta.frames do self.frames+=n end
		self:orbit()
	end
	while self.index<412 do self:tick() end
	self.total=self.limit
	local a,b=self.points[1],self.points[2] or 0
	if a~=b then self.champion=if a>b then 1 else 2 end
	self.crowned=self.index-40
	self.countAt=self.index-self.limit-30
	self.ready=true
end
function Finale:sample(remainder)
	local t=math.max(0,self.index*dt+remainder-dt)
	local fov=self.meta.fov[self.cut]
	if self.cut==4 and t+dt>=5.2-1.e-8 then
		fov=64-63*unit((t+dt-5.7)*.5)^2
	end
	return t,fov
end
function Finale:scale(t)
	if not self.countAt or self.index<self.countAt then return 0,0 end
	local k=unit((t-self.countAt*dt)/.4)-1
	local text=1+2.70158*k^3+1.70158*k*k
	if not self.champion then return math.max(0,text),0 end
	local u=unit((t-self.crowned*dt)/.6)
	local bounce
	if u<1/2.75 then bounce=7.5625*u*u
	elseif u<2/2.75 then bounce=7.5625*(u-1.5/2.75)^2+.75
	elseif u<2.5/2.75 then bounce=7.5625*(u-2.25/2.75)^2+.9375
	else bounce=7.5625*(u-2.625/2.75)^2+.984375 end
	return math.max(0,text),bounce
end
return Finale
