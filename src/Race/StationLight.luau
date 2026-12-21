-- Live MiniVapeLounge shader. The mesh is in lounge space, the probe
-- and the sky are in scene space. The two frames differ in Baroness.
local api=if game then nil else require("@lune/roblox")
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local Costume=if game then require(script.Parent.Costume) else require("./Costume")
local V=(Vector3 or api.Vector3).new
local V2=(Vector2 or api.Vector2).new
local C=(CFrame or api.CFrame).new
local color=(Color3 or api.Color3).new
local Screen=if game then require(script.Parent.EntryScreen) else require("./EntryScreen")
local Sign=if game then require(script.Parent.StationSign) else require("./StationSign")
local LightPass={}
LightPass.__index=LightPass
local clamp,max=math.clamp,math.max
local one=V(1,1,1)
local bands=5
local projection=.5/math.tan(math.rad(25))

function LightPass.new(bank,level)
	local data=bank.index.Station.light
	local config=tostring(level)
	local env=Light.environment(data,bank.media:buffer("RoomReflections"))
	local light=env.lights[level]
	local basis=C(unpack(bank.meta.doors[level+1])).Rotation
	local localSun=V(unpack(data.suns[config])).Unit
	local sun=basis:VectorToWorldSpace(localSun)
	for name,row in data.materials do
		env.materials[name].ramp=row[10]
	end
	local costume={}
	for index,key in data.costume or {} do
		local m=env.materials[key]
		Light.warm(light,m.layer)
		costume[index]=m
	end
	local response=bank.meta.roomLight[level+1]
	local ambient,lamp=V(unpack(response[1])),V(unpack(response[2]))
	local groups={}
	for i=1,bands do groups[i]={} end
	return setmetatable({level=level,entry=bank.meta.entrySign,board=bank.meta.roomBoard,light=light,basis=basis,sun=sun,localSun=localSun,materials=env.materials,
		phone=C(unpack(bank.meta.miniPhone)),phoneScale=0,moving={},hidden={},
		ambient=ambient*ambient,lamp=lamp*lamp,wind={},rates=data.wind,groups=groups,eyes={},nextBand=1,costume=costume,clothes={}},LightPass)
end

local function response(self,nl)
	local k=self.ambient+self.lamp*nl
	return V(1/math.sqrt(k.X),1/math.sqrt(k.Y),1/math.sqrt(k.Z))
end
function LightPass:paint(which,n,view,height,pass,fixed)
	local light,sun,m=self.light,self.sun,self.materials[which]
	local nv=max(0,n:Dot(view))
	local nl=max(0,n:Dot(sun))
	local amount=0
	if m.ramp~=0 then
		local d=Light.diffuse(nl,nv,clamp(view:Dot(sun),-1,1),m.rough)*pass
		amount=if m.ramp==1 then Light.stepped(d) else Light.linear(d)
	end
	local mix=1-amount*m.effect
	local lit=if mix>0 then Light.standard(light,m,n,view,sun,pass)*mix else one*0
	if amount>0 then lit+=(m.lo+m.slope*height)*amount end
	if nv<.3 then lit+=one*(m.rim*Light.rim(nv)) end
	local k=self.ambient+self.lamp*(fixed or nl)
	return V(clamp(lit.X/math.sqrt(k.X),0,1),clamp(lit.Y/math.sqrt(k.Y),0,1),clamp(lit.Z/math.sqrt(k.Z),0,1))
end

function LightPass:surface(d,key,bytes)
	if self.board and d.tag=="Panel" then return {panel=self.board,center=V(unpack(d.center))} end
	if self.entry and d.tag=="Title" then return {inscription=Sign.basis(self),center=V(unpack(d.center))} end
	if d.patch then return {key=key,patch=d.patch[1],descriptor=d,raw=bytes} end
	if d.paint then
		Light.warm(self.light,self.materials[d.paint].layer)
		return {kind=d.paint,tag=d.tag,points={},normal={},mapped={},center=V(unpack(d.center))}
	end
	local side=tonumber(d.tag:match("^Tube(%d)$"))
	if side then return {wind=side} end
end

function LightPass:bind(mesh,part)
	if part.kind=="tinderCap" then
		self.screen=Screen.bind(self,mesh,part)
		return
	end
	if part.wind then
		local ids=mesh:GetUVs()
		local offsets=table.create(#ids)
		for i,key in ids do offsets[i]=mesh:GetUV(key) end
		local rate=self.rates[part.wind]
		table.insert(self.wind,{mesh=mesh,ids=ids,offsets=offsets,uv=table.create(#ids),du=rate[1],dv=-rate[2]})
		return
	end
	-- Compact meshes can renumber attribute IDs. Keep the source ordinal
	-- in a temporary colour until the immutable-size copy has been built.
	for i,id in mesh:GetColors() do
		local tag=mesh:GetColor(id)
		local serial=math.round(tag.R*255)+math.round(tag.G*255)*256
		if serial==0 then continue end
		local group=self.groups[i%bands+1]
		local normal=self.basis:VectorToWorldSpace(part.normal[serial])
		local item={mesh=mesh,id=id,point=part.center+part.points[serial],normal=normal,which=part.kind,tag=part.tag}
		if part.mapped[serial] then
			item.mapped=self.basis:VectorToWorldSpace(part.mapped[serial])
			item.coat=(normal+.1*item.mapped).Unit
			item.material=self.materials[part.kind]
			item.gain=response(self,max(0,normal:Dot(self.sun)))
		end
		group[#group+1]=item
	end
end

-- ScrollUVs runs at presentation time. One upload per surface keeps
-- its seam in phase even on frames that skip the room lighting pass.
function LightPass:scroll(t)
	if t==self.windTime then return end
	self.windTime=t
	for _,item in self.wind do
		local offset=V2(t*item.du%1,t*item.dv%1)
		for i,v in item.offsets do item.uv[i]=v+offset end
		item.mesh:BatchSetValues(item.ids,item.uv)
	end
end

function LightPass:update(eye,t,force)
	local tick=math.floor(t*60+1e-5)
	if tick==self.tick and not force then return end
	self.tick=tick
	Costume.update(self,eye,force)
	if self.screen then self.screen:update(eye,self.phoneScale,tick,force) end
	local pos,up,look=eye.Position,eye.UpVector,eye.LookVector
	local band=self.nextBand
	local all=force or not self.last or (self.last-pos).Magnitude>.6
	self.nextBand=band%bands+1
	self.last=pos
	for i,list in self.groups do
		if not all and band~=i then continue end
		local old=self.eyes[i]
		-- The shadow and animated material passes still run on their
		-- own clocks. Reuse the static BRDF while the eye moves less
		-- than a texel of the floor in a stable view.
		local reuse=not all and old and (old.Position-pos).Magnitude<.034
			and old.LookVector:Dot(look)>.999997 and old.UpVector:Dot(up)>.999997
		if not reuse then self.eyes[i]=eye end
		for _,item in list do
			if self.hidden[item.tag] then continue end
			if reuse and item.tag~="Portal" and not self.moving[item.tag] then continue end
			local point,normal=item.point,item.normal
			local shift=self.moving[item.tag]
			if shift then
				point=shift*point
				normal=self.basis:VectorToWorldSpace(shift:VectorToWorldSpace(self.basis:VectorToObjectSpace(normal)))
			elseif item.tag=="Portal" then
				point=self.phone.Position:Lerp(point,self.phoneScale)
			end
			local to=pos-point
			local depth=-look:Dot(to)
			if not all and depth<.01 then continue end
			local h=clamp(.5-projection*up:Dot(to)/max(.05,depth),0,1)
			local view=if to.Magnitude>.0001 then self.basis:VectorToWorldSpace(to.Unit) else -look
			local rgb
			if item.mapped then
				local c=Light.mapped(self.light,item.material,normal,item.mapped,item.coat,view,self.sun,h,1)*item.gain
				rgb=V(clamp(c.X,0,1),clamp(c.Y,0,1),clamp(c.Z,0,1))
			else
				rgb=self:paint(item.which,normal,view,h,1)
			end
			if not item.last or (rgb-item.last).Magnitude>1/255 then
				item.mesh:SetColor(item.id,color(rgb.X,rgb.Y,rgb.Z))
				item.last=rgb
			end
		end
	end
end
return LightPass
