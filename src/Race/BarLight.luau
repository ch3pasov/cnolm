-- VapeScene forward base and additive lamps from the scene file.
-- Each player's eye supplies its own projected colour ramp and rim.
-- The static architecture uses tools/bar_light.py in Unity coordinates.
local api=if game then nil else require("@lune/roblox")
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local Tape=if game then require(script.Parent.Tape) else require("./Tape")
local Wall=if game then require(script.Parent.BarWalls) else require("./BarWalls")
local Costume=if game then require(script.Parent.Costume) else require("./Costume")
local V=(Vector3 or api.Vector3).new
local C=(CFrame or api.CFrame).new
local white,zero=V(1,1,1),V()
local max,clamp=math.max,math.clamp
local Bar={}
Bar.__index=Bar
local function vec(v)
	return V(v[1],v[2],v[3])
end
function Bar.new(bank,lane)
	local data=bank.index.Lounge.lighting
	local uniforms=bank.index.Station.light
	local a,b,c=vec(data.sky)*data.env,vec(data.middle)*data.env,vec(data.floor)*data.env
	local q=a+c-2*b
	local light={a=b+q*.0885,b=(a-c)*.47,c=q*.4415}
	local self=setmetatable({light=light,basis=C(),ambient=white,lamp=zero,lane=lane,lamps={},clothes={},
		level=1,costume={},prefix="Bar"..lane.."/"},Bar)
	self.cookie=data.cookie
	self.reduced=bank.light==true
	self.reflection=data.reflection
	if bank.index.BarDepth and bank.media then
		bank.sunDepth=bank.sunDepth or bank.media:buffer("BarDepth")
		self.depth=bank.sunDepth
		self.field=bank.index.BarDepth
	end
	if data.tones then self.wall=Wall.new(data) end
	if bank.signal then self.channels=Tape.channels self.signalQ=bank.signal.signalShiftQ end
	self.scale=bank.index.Hand.scale
	self.glass=bank.index.Hand.glass
	self.hand={}
	for i,row in bank.index.Hand.light do
		local m=Light.material(row)
		m.ramp=row[10]
		self.hand[i]=m
	end
	for index,name in uniforms.costume do
		local row=uniforms.materials[name]
		local m=Light.material(row)
		m.ramp=row[10]
		self.costume[index]=m
	end
	for _,src in data.lights do
		local gain=vec(src.color)*src.energy
		if src.mode=="Directional" then
			self.sun=-vec(src.to).Unit
			self.localSun=self.sun
			light.key=gain
		else
			local bound=math.cos(math.rad(.5*src.cone))
			table.insert(self.lamps,{at=vec(src.at),direction=-vec(src.to).Unit,
				radius2=src.reach^2,inner=bound,slope=math.tan(math.rad(.5*src.cone)),spot=src.mode=="Spot",
				light={a=zero,b=zero,c=zero,key=gain}})
		end
	end
	return self
end
function Bar:visibility(p)
	local field=self.field
	local u=math.floor(field.scale*(p.X-field.ray[1]*p.Y-field.x))
	local v=math.floor(field.scale*(-p.Z-field.ray[2]*p.Y-field.z))
	if u<0 or v<0 or u>=field.width or v>=field.height then return 1 end
	local y=buffer.readi16(self.depth,2*(v*field.width+u))
	return if y>p.Y*1000+22 then 0 else 1
end
function Bar:bind(mesh,surface)
	self.wall:bind(mesh,surface)
end
function Bar:surface(d,key,bytes)
	if d.paint and self.wall then
		return {kind=d.paint,points={},normal={},reach=table.create(d.nv,0),raw=bytes,direct=d.direct,center=vec(d.center)}
	end
	if d.patch and self.palette then return self.palette:surface(d,key,bytes) end
	if d.patch then return {key=key,patch=d.patch[1],descriptor=d,raw=bytes} end
end
-- Unity's legacy attenuation texture holds 1/(1+25r²) until
-- r=.8. Only the last fifth of the range fades to zero.
function Bar.attenuation(fraction)
	return clamp((1-fraction)/.36,0,1)/(1+25*fraction)
end
function Bar.projector(samples,cosine,slope)
	if cosine<=0 then return 0 end
	local u=math.sqrt(max(0,1-cosine*cosine))/(cosine*slope)
	if u<=.6 then return 1 elseif u>=1 then return 0 end
	local pos=(u-.6)*25
	local i=math.min(9,math.floor(pos))
	local a=samples[i+1]
	return a+(samples[i+2]-a)*(pos-i)
end
local function incident(self,lamp,p,n)
	local delta=lamp.at-p
	local d2=delta:Dot(delta)
	if d2>=lamp.radius2 or d2<1e-8 or delta:Dot(n)<=0 then return end
	local dir=delta/math.sqrt(d2)
	local gain=Bar.attenuation(d2/lamp.radius2)
	if lamp.spot then
		local cosine=dir:Dot(lamp.direction)
		if cosine<=lamp.inner then return end
		gain*=Bar.projector(self.cookie,cosine,lamp.slope)
	end
	return dir,gain
end

-- Only the direction, cone and falloff are fixed on the architecture.
-- Leave the specular lobe and the view-dependent diffuse term live.
local noLamps={}
function Bar:fixedLamps(p,n)
	local rays
	for _,lamp in self.lamps do
		local dir,gain=incident(self,lamp,p,n)
		if dir and gain>0 then
			if not rays then rays={} end
			local i=#rays
			rays[i+1],rays[i+2],rays[i+3]=lamp.light,dir,gain
		end
	end
	return rays or noLamps
end

function Bar:fixedFill(rays,view,m,n)
	local result=zero
	for i=1,#rays,3 do
		result+=(Light.standard(rays[i],m,n,view,rays[i+1],1)-m.emission)*rays[i+2]
	end
	return result
end

function Bar:fill(p,view,item,n)
	local m,result=item.material,zero
	for _,lamp in self.lamps do
		local dir,gain=incident(self,lamp,p,n)
		if dir then result+=(Light.standard(lamp.light,m,n,view,dir,1,item.base)-m.emission)*gain end
	end
	return result
end
function Bar:wrist(poses,eye,deferred)
	if self.palette then self.palette:wrist(poses,eye,deferred) return end
	Costume.hand(self,poses,eye)
end
function Bar:update(eye,t,force)
	local previous=self.eye
	local tick=math.floor(t*60+1e-5)
	if not force and tick==self.tick and previous==eye then return end
	-- A fast dolly crosses the frame in 27 ticks. Do not let the last
	-- camera's rim live for four extra frames after a swipe.
	local all=force or not previous or (previous.Position-eye.Position).Magnitude>.38
		or previous.LookVector:Dot(eye.LookVector)<.98
	self.eye,self.tick=eye,tick
	if self.wall then self.wall:update(self,eye,all,previous~=nil and not force and self.reduced) end
	if self.palette then self.palette:update(eye) else Costume.update(self,eye,all) end
end
return Bar
