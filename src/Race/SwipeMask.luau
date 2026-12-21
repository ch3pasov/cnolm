-- The original SuperSimpleCull material tests the display stencil.
-- In MenuArm the cross exits through just one edge (+X in glass space).
-- Clip those triangles against the plane through the eye and that edge.
-- Keep the ordinary static mesh until the first vertex crosses it.
local api=if game then nil else require("@lune/roblox")
local V=(Vector3 or api.Vector3).new
local zero=V()
local Mark={}
Mark.__index=Mark

function Mark.new(info,raw)
	local edge=-math.huge
	for _,p in info.screen do edge=math.max(edge,p[1]) end
	local self=setmetatable({edge=edge,vertices={},faces={},points={},depth={},output={}},Mark)
	for _,d in info.surfaces do
		if d.tag~="No" then continue end
		local origin,step=V(unpack(d.center)),V(unpack(d.step))
		local read=buffer.readi16
		for i=1,d.nv do
			local p=d.at+(i-1)*6
			self.vertices[i]=origin+V(read(raw,p),read(raw,p+2),read(raw,p+4))*step
		end
		local tri=d.at+8*d.nv
		for j=1,3*d.nf do self.faces[j]=buffer.readu16(raw,tri+2*(j-1))+1 end
		return self
	end
end
local function append(out,n,a,b,c)
	out[n+1],out[n+2],out[n+3]=a,b,c
	return n+3
end
local function crossing(a,b,da,db)
	return a:Lerp(b,da/(da-db))
end
-- Rotate each vertex list so the odd corner is first, retaining winding.
local function cut(out,n,a,b,c,da,db,dc)
	if da<=0 then
		return append(out,n,a,crossing(a,b,da,db),crossing(a,c,da,dc))
	end
	local left,right=crossing(a,b,da,db),crossing(a,c,da,dc)
	n=append(out,n,left,b,c)
	return append(out,n,left,c,right)
end
function Mark:clip(glass,icon,scale)
	local eye=glass:PointToObjectSpace(zero)
	local pose=glass:ToObjectSpace(icon)
	local slope=(eye.X-self.edge)/eye.Z
	local points,d=self.points,self.depth
	local visible=0
	for i,p in self.vertices do
		local at=pose*p
		points[i]=at*scale
		d[i]=at.X-self.edge-at.Z*slope
		if d[i]<=0 then visible+=1 end
	end
	if visible==#points then return -1 end
	if visible==0 then return 0 end
	local out,f,n=self.output,self.faces,0
	for j=1,#f,3 do
		local a,b,c=f[j],f[j+1],f[j+2]
		local x,y,z=d[a],d[b],d[c]
		if (x<=0)==(y<=0) then
			if (x<=0)==(z<=0) then
				if x<=0 then n=append(out,n,points[a],points[b],points[c]) end
			else n=cut(out,n,points[c],points[a],points[b],z,x,y) end
		elseif (x<=0)==(z<=0) then n=cut(out,n,points[b],points[c],points[a],y,z,x)
		else n=cut(out,n,points[a],points[b],points[c],x,y,z) end
	end
	return n
end

Mark.capacity=240
function Mark.bind(bank,part,scale)
	local self=Mark.new(bank.index.Hand,bank.media:buffer("Hand"))
	if not self then return end
	local slot=require(script.Parent.Splinters).surface(Mark.capacity)
	self.original,self.scale=part,scale
	if not slot then return self end
	self.slot=slot
	table.insert(bank.sources,slot.mesh)
	slot.mesh:BatchSetValues(slot.ci,table.create(#slot.ci,Color3.new(1,1,1)))
	slot.part.Name="SwipeEdge"
	slot.part.Size=V(1,1,1)
	slot.part.Color=part.Color
	slot.part.Transparency=1
	slot.part.Parent=part.Parent
	return self
end
function Mark:draw(glass,icon,lens,opacity)
	local slot=self.slot
	local n=if opacity>0 then self:clip(glass,icon,self.scale) else 0
	self.original.Transparency=if n<0 then 1-opacity else 1
	if not slot then return end
	if n<=0 or n>#slot.vi then
		slot.part.Transparency=1
		return
	end
	for i=n+1,#slot.vi do self.output[i]=zero end
	slot.mesh:BatchSetValues(slot.vi,self.output)
	slot.part.CFrame=lens*(glass.Rotation+glass.Position*self.scale)
	slot.part.Transparency=1-opacity
end
return Mark
