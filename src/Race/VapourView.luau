-- ViewportFrame cannot render ParticleEmitters. Keep one set of world-space
-- cards in the same depth buffer as the rider, the gates and the road.
local Vapour=require(script.Parent.Vapour)
local Spark=require(script.Parent.Spark)
local AssetService=game:GetService("AssetService")
local View={}
View.__index=View
local limit=112
local maximum=192
local zero=Vector3.zero
local tiles={}
for k=1,8 do
	local x,y=((k-1)%4)*.25,math.floor((k-1)/4)*.5
	tiles[k]={Vector2.new(x,y+.5),Vector2.new(x+.25,y+.5),Vector2.new(x+.25,y),Vector2.new(x,y)}
end
function View.prime()
	require(script.Parent.CardMesh)(limit,Vector3.yAxis,true)
	require(script.Parent.CardMesh)(maximum,Vector3.yAxis,true,"frames")
end
local function allocate(self,texture)
	local mesh,ids,colors,uv=require(script.Parent.CardMesh)(self.capacity,Vector3.yAxis,false,if self.atlas then "frames" else nil)
	if uv then
		self.uv,self.frames,self.coords=uv,{},{}
	end
	self.mesh,self.ids,self.colors=mesh,ids,colors
	for _,cid in colors do mesh:SetColorAlpha(cid,0) end
	local part=AssetService:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	self.part=part
	part.Anchored=true
	part.CanCollide=false
	part.CanQuery=false
	part.CanTouch=false
	part.CastShadow=false
	part.Name="CoffinBoostParticle"
	part.Color=Color3.new(1,1,1)
	part.Material=Enum.Material.SmoothPlastic
	part.Transparency=.001
	part.TextureContent=if self.atlas then self.atlas.texture else texture
	pcall(function() part.DoubleSided=true end)
end
function View.new(world,texture,atlas,display)
	local capacity=if atlas then maximum else limit
	local self=setmetatable({world=world,display=display,capacity=capacity,atlas=atlas,
		ids={},colors={},points=table.create(capacity*4,zero),
		active=0,paint={},tints={}},View)
	local ok,err=pcall(allocate,self,texture)
	if not ok then
		self:destroy()
		warn("CNOLM | simple jets",err)
		if atlas then return View.new(world,texture) end
		return nil
	end
	return self
end

-- The two materials use one unlit source sprite. Leave its colour
-- independent of the direction and brightness of the track's key light.
local function neutral(self)
	local view=self.display.view
	local sun=-view.LightDirection.Unit
	local side=sun:Cross(if math.abs(sun.Y)>.98 then Vector3.xAxis else Vector3.yAxis).Unit
	local a,b=view.Ambient,view.LightColor
	local function response(ambient,direct)
		-- n.l is applied to linear light. The baron's dim key cannot
		-- reach white. Its sheet compensates the residual in the map.
		local power=direct*direct
		-- The overbright key on Match & Distance clips near 1.23 on
		-- the transparent pass (paired grey-background frames).
		return math.max(0,1-ambient*ambient)/math.clamp(power,.0001,1.51)
	end
	local x=math.min(1,math.max(response(a.R,b.R),response(a.G,b.G),response(a.B,b.B)))
	local cap=math.sqrt(a.G*a.G+b.G*b.G)
	self.fade=1/math.clamp(cap,.85,1)
	self.mesh:SetNormal(self.mesh:GetNormals()[1],sun*x+side*math.sqrt(1-x*x))
	self.neutral=true
end

local function tint(self,s,t,i)
	local knots=self.atlas[s.kind]
	local slot=1
	while slot<#knots and knots[slot]<t do slot+=1 end
	local frame=if s.kind=="boost" then slot else slot+#self.atlas.boost
	if self.frames[i]~=frame then
		self.frames[i]=frame
		local corners=tiles[frame]
		for j=1,4 do self.coords[4*(i-1)+j]=corners[j] end
		self.dirty=true
	end
	local c=s.d.tint
	local k=math.max(0,knots[slot]-t)
	return Color3.new(1-k*(255-c[1])/(c[1]+(255-c[1])*knots[slot]),
		1-k*(255-c[2])/(c[2]+(255-c[2])*knots[slot]),
		1-k*(255-c[3])/(c[3]+(255-c[3])*knots[slot]))
end
local function render(self,s,cam,focal,aspect,partial,used)
	local d=s.d
	for _,p in s.dots do
		if used==self.capacity then break end
		local t=(p.age+partial)/p.life
		if t>=1 then continue end
		local position=p.pos-cam.Position+p.drawVelocity*partial
		local z=position:Dot(cam.LookVector)
		if z<=.17 or z>70 then continue end
		local width,alpha,r,g,b=Vapour.appearance(d,t)
		width=math.min(width,d.maximum*z/focal)
		if alpha<.004 or width<.004 then continue end
		local x,y=cam.RightVector*(width*.5),cam.UpVector*(width*.5)
		if d.stretch~=0 then
			-- Stretched billboards use the particle velocity. The source
			-- dive has a *negative* velocity scale, leaving the thin end
			-- at the tail of the upward spray.
			local velocity=p.drawVelocity
			local right=velocity:Cross(position)
			if right.Magnitude>.0001 then
				x=right.Unit*(width*.5)
				y=velocity.Unit*((width+d.stretch*velocity.Magnitude)*.5)
				position-=y
				if x:Cross(y):Dot(cam.LookVector)>0 then x=-x end
			end
		end
		local radius=x.Magnitude+y.Magnitude
		if math.abs(position:Dot(cam.UpVector))>z*.5/focal+radius
			or math.abs(position:Dot(cam.RightVector))>z*.5*aspect/focal+radius then continue end
		local j=4*used
		local pts=self.points
		pts[j+1],pts[j+2],pts[j+3],pts[j+4]=position-x-y,position+x-y,position+x+y,position-x+y
		used+=1
		local cid=self.colors[used]
		self.paint[used]=if self.atlas then tint(self,s,t,used) else Color3.new(r,g,b)
		self.tints[used]=cid
		self.mesh:SetColorAlpha(cid,math.min(1,alpha*(if self.atlas then self.fade else 1.418)))
	end
	return used
end

local function drawSparks(self,sim,cam,focal,aspect,partial)
	local used=0
	local right,up,dir=cam.RightVector,cam.UpVector,cam.LookVector
	for j=#sim.sparks,1,-1 do
		local group=sim.sparks[j]
		for _,p in ipairs(group) do
			local t=sim.time-group.since+partial-p.delay
			if t<-.000001 or t>=p.life then continue end
			local width,opacity,rgb=Spark.look(group.kind,t/p.life)
			if opacity<.004 or width*p.size<.002 then continue end
			local pos=Spark.sample(p,t)-cam.Position
			local z=pos:Dot(dir)
			if z<=.2 or z>100 then continue end
			local radius=.5*math.min(width*p.size,3.77*z/focal)
			if math.abs(pos:Dot(up))>z*.5/focal+radius*1.42 or
				math.abs(pos:Dot(right))>z*.5*aspect/focal+radius*1.42 then continue end
			local x=(right*p.cos-up*p.sin)*radius
			local y=(right*p.sin+up*p.cos)*radius
			local pts,a=self.points,4*used
			pts[a+1],pts[a+2],pts[a+3],pts[a+4]=pos-x-y,pos+x-y,pos+x+y,pos-x+y
			used+=1
			local cid=self.colors[used]
			self.paint[used]=Color3.new(rgb.X,rgb.Y,rgb.Z)
			self.tints[used]=cid
			self.mesh:SetColorAlpha(cid,opacity)
			if used==limit then return used end
		end
	end
	return used
end

function View:draw(sim,camera,size)
	local cam=camera.CFrame
	local factor=.5/math.tan(math.rad(camera.FieldOfView)*.5)
	local aspect=size.X/math.max(1,size.Y)
	local partial=sim.renderRemainder or 0
	local count=0
	if self.atlas and not self.neutral then neutral(self) end
	if self.sparks then
		count=drawSparks(self,sim,cam,factor,aspect,partial)
	else
		for _,actor in sim.players do
			if actor.vapour and actor.mode=="ride" then
				for _,kind in {"boost","dive"} do
					local s=actor.vapour[kind]
					if s then count=render(self,s,cam,factor,aspect,partial,count) end
				end
			end
		end
	end
	if count==0 and self.active==0 then return end
	for i=count+1,self.active do
		self.mesh:SetColorAlpha(self.colors[i],0)
		self.tints[i],self.paint[i]=nil,nil
	end
	for j=4*count+1,4*self.active do self.points[j]=zero end
	self.active=count
	if count==0 then self.part.Parent=nil return end
	if self.dirty then
		if #self.coords<#self.uv then
			for j=#self.coords+1,#self.uv do self.coords[j]=Vector2.zero end
		end
		self.mesh:BatchSetValues(self.uv,self.coords)
		self.dirty=false
	end
	self.mesh:BatchSetValues(self.tints,self.paint)
	self.mesh:BatchSetValues(self.ids,self.points)
	self.part.CFrame=CFrame.new(cam.Position)
	if self.part.Parent~=self.world then self.part.Parent=self.world end
end
function View:destroy()
	if self.part then self.part:Destroy() end
	if self.mesh then self.mesh:Destroy() end
end
return View
