-- A single opaque ribbon mesh per camera. Each view looks at the same
-- pair of histories, including the other rider in a two-player race.
local service=game:GetService("AssetService")
local Wake=require(script.Parent.Wake)
local Cards=require(script.Parent.CardMesh)
local View={}
View.__index=View
local perRider=304 -- two sockets x (2.5 s at 60 Hz + a free tip and a spare)
local zero=Vector3.zero
-- In the PC run H7IufWizOVA (00:35, 00:43 and 05:29) the unlit strips
-- are black on light and dark courses. Two D3D9 runs on Wine gave different
-- white and violet outputs for identical camera poses and an unchanged
-- Standard/Cool material. Avoid coupling this colour to the weather.
local black=Color3.new(0,0,0)
function View.prime(players)
	Cards(perRider*(players or 1),Vector3.zAxis,true)
end
local function allocate(self)
	local mesh,ids,colors=Cards(self.count,Vector3.zAxis)
	self.mesh,self.ids=mesh,ids
	for _,id in colors do mesh:SetColor(id,black) end
	local part=service:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	self.part=part
	part.Name="CoffinTrail"
	part.Anchored=true
	part.CanCollide,part.CanQuery,part.CanTouch,part.CastShadow=false,false,false,false
	part.Material=Enum.Material.Neon
	part.Color=black
	pcall(function() part.DoubleSided=true end)
end
local function emit(self,a,b,c,d)
	local i=self.used
	if i>=4*self.count then return end
	local v=self.points
	v[i+1],v[i+2],v[i+3],v[i+4]=a,b,c,d
	self.used=i+4
end
function View.new(world,camera,players)
	local count=perRider*(players or 1)
	local self=setmetatable({world=world,count=count,last=4*count,used=0,cut=.52,
		points=table.create(4*count,zero),changed={},stream={}},View)
	local ok,err=pcall(allocate,self)
	if not ok then
		self:destroy()
		warn("CNOLM | ribbon mesh",err)
		return
	end
	pcall(function() self.cut=math.max(.201,math.abs(camera.NearPlaneZ)+.01) end)
	self.emit=function(a,b,c,d) emit(self,a,b,c,d) end
	return self
end
function View:begin(camera)
	self.camera=camera.CFrame
	self.used=0
end
function View:add(p,cf)
	Wake.emit(p.wake,self.camera,self.cut,self.emit,cf)
end
function View:finish()
	local n=self.used
	if n==0 then self.part.Parent=nil return end
	-- The seed has large placeholder quads. Clear them all once,
	-- then include the old tail only when the visible ribbon shrinks.
	local stop=math.max(n,self.last)
	for i=n+1,self.last do self.points[i]=zero end
	self.last=n
	if stop==#self.ids then
		self.mesh:BatchSetValues(self.ids,self.points)
	else
		table.clear(self.changed)
		table.clear(self.stream)
		table.move(self.ids,1,stop,1,self.changed)
		table.move(self.points,1,stop,1,self.stream)
		self.mesh:BatchSetValues(self.changed,self.stream)
	end
	self.part.CFrame=self.camera
	if self.part.Parent~=self.world then self.part.Parent=self.world end
end
function View:destroy()
	if self.part then self.part:Destroy() end
	if self.mesh then self.mesh:Destroy() end
end
return View
