-- A small, fixed pool of cards, depth-tested against the bar, street,
-- moving panes and players. No screen overlay and no Workspace effects.
local Mist=require(script.Parent.BarMist)
local Assets=game:GetService("AssetService")
local zero=Vector3.zero
local focal=.5/math.tan(math.rad(25))
local View={}
View.__index=View
function View.new(bank,window)
	local data=bank.index.Lounge.mist
	local count=math.ceil(data.rate*data.life[2])+2
	for _,b in data.bursts do count+=b[2]*math.ceil(data.life[2]/data.period) end
	local mesh,ids,colors=require(script.Parent.CardMesh)(count,Vector3.yAxis)
	table.insert(bank.sources,mesh)
	for _,id in colors do mesh:SetColorAlpha(id,0) end
	local part=Assets:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	part.Name="ParticleContainer"
	part.Anchored=true
	part.CanCollide,part.CanQuery,part.CanTouch,part.CastShadow=false,false,false,false
	part.Material=Enum.Material.SmoothPlastic
	part.Color=Color3.new(1,1,1)
	part.TextureContent=Content.fromObject(bank:image("BarCloud"))
	part.Transparency=.001
	part.Parent=window
	return setmetatable({mesh=mesh,ids=ids,colors=colors,points=table.create(4*count,zero),
		part=part,window=window,paint={},tints={},active=0},View)
end
function View:draw(mist,eye,alpha)
	local d=mist.data
	local aspect=self.window.AbsoluteSize
	local right,up,look=eye.RightVector,eye.UpVector,eye.LookVector
	local width=aspect.X/math.max(1,aspect.Y)*.5/focal
	local partial=(alpha-1)/60
	local used=0
	-- The plume never reaches the phone in the close-up.
	local rel=mist.origin.Position-eye.Position
	if math.abs(rel:Dot(right))<5+width*(math.max(0,rel:Dot(look))+5) then
		for _,p in mist.dots do
			local at=p.pos+p.velocity*partial
			local delta=at-eye.Position
			local z=delta:Dot(look)
			if z<=.1 or math.abs(delta:Dot(up))>z*.5/focal+1.3 or math.abs(delta:Dot(right))>z*width+1.3 then continue end
			local size,a,r,g,b=Mist.appearance(d,p,math.max(0,(p.age+partial)/p.life))
			if a<.003 or size<.003 then continue end
			local h=math.min(size,d.maximum*z/focal)*.5
			local x,y=right*h,up*h
			local j=4*used
			local points=self.points
			points[j+1],points[j+2],points[j+3],points[j+4]=at-x-y,at+x-y,at+x+y,at-x+y
			used+=1
			local id=self.colors[used]
			self.tints[used]=id
			self.paint[used]=Color3.new(r,g,b)
			self.mesh:SetColorAlpha(id,math.min(1,a))
		end
	end
	if used==0 and self.active==0 then return end
	for i=used+1,self.active do
		self.mesh:SetColorAlpha(self.colors[i],0)
		self.paint[i],self.tints[i]=nil,nil
	end
	for i=4*used+1,4*self.active do self.points[i]=zero end
	if used>0 then self.mesh:BatchSetValues(self.tints,self.paint) end
	self.mesh:BatchSetValues(self.ids,self.points)
	self.active=used
end
return View
