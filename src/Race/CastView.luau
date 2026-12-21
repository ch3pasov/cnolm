-- Batch clipped polygon fans into a single fixed mesh. A full quad stores
-- two neighbouring triangles. The last triangle can have a repeated tip.
local service=game:GetService("AssetService")
local Cast=require(script.Parent.Cast)
local Sun=require(script.Parent.Sun)
local View={}
View.__index=View
local capacity=112
local zero=Vector3.zero
local min,max,clamp=math.min,math.max,math.clamp
local function allocate(self)
	local mesh,ids,colors=require(script.Parent.CardMesh)(capacity,Vector3.yAxis)
	self.mesh,self.ids,self.colors=mesh,ids,colors
	for _,id in colors do
		mesh:SetColor(id,Color3.new(0,0,0))
		mesh:SetColorAlpha(id,0)
	end
	local p=service:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	self.part=p
	p.Name="SunShadow"
	p.Anchored=true
	p.CanCollide,p.CanQuery,p.CanTouch,p.CastShadow=false,false,false,false
	p.Material=Enum.Material.SmoothPlastic
	p.Color=Color3.new(0,0,0)
	p.Transparency=.001
	pcall(function() p.DoubleSided=true end)
end

-- Approximate the difference of direct and ambient on a translucent
-- receiver. The sun is weaker on light marble than on the metal strips.
local energy={[0]=.48,.54,.63,.52,.63,3.60,3.14,2.98,2.77}
local function emit(self,poly,n,at,light,t,weight)
	local level=self.road.level
	local soft=level==3 or level==5 or level==7 or level==8
	local d=energy[level]*(if soft then math.sqrt(light) else light)
	local alpha=self.weight*clamp(d/(1+d),.015,.82)*clamp((14-t)*.5,0,1)
	local opacity=1-(1-alpha)^weight
	local origin=at-self.origin
	for j=2,n-1,2 do
		local i=self.used+1
		if i>capacity then return end
		local index=4*i
		local q=self.points
		q[index-3]=origin+poly[1]
		q[index-2]=origin+poly[j]
		q[index-1]=origin+poly[j+1]
		q[index]=origin+poly[min(n,j+2)]
		self.mesh:SetColorAlpha(self.colors[i],opacity)
		self.used=i
	end
end
function View.new(road,world)
	if not road.sun then return end
	local self=setmetatable({projection=Cast.new(road.sun),world=world,road=road,
		points=table.create(capacity*4,zero),last=0,used=0},View)
	local ok,err=pcall(allocate,self)
	if not ok then
		self:destroy()
		warn("CNOLM | plane shadow",err)
		return
	end
	self.emit=function(...) emit(self,...) end
	return self
end
function View:begin(camera)
	self.origin=camera.Position
	self.forward=camera.LookVector
	self.used=0
end
function View:drop(cf,weight)
	local q=cf.Position-self.origin
	if q:Dot(self.forward)<-2 or q.Magnitude>32 or self.used>=capacity then return end
	self.weight=(weight or Sun.visible(self.road.sun,cf.Position))*clamp((32-q.Magnitude)*.2,0,1)
	if self.weight>0 then self.projection:project(self.road,cf,self.emit,if self.used>55 or q.Magnitude>13 then 1 elseif self.used==0 then 4 else 2) end
end
function View:finish()
	local n=self.used
	if n==0 then
		self.part.Parent=nil
		return
	end
	for i=n+1,self.last do self.mesh:SetColorAlpha(self.colors[i],0) end
	for j=4*n+1,4*self.last do self.points[j]=zero end
	self.last=n
	self.mesh:BatchSetValues(self.ids,self.points)
	self.part.CFrame=CFrame.new(self.origin)
	self.part.Parent=self.world
end
function View:destroy()
	if self.part then self.part:Destroy() end
	if self.mesh then self.mesh:Destroy() end
end
return View
