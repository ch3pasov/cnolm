-- PhoneStencilMask writes 2. thumbMaterialhand (Ref 0, GEqual) must
-- stay IN FRONT of a selected person everywhere except the aperture.
-- Split each crossing triangle against the four planes from the eye.
-- MenuArm has one animated skin. Publish the grip, palm and thumb in
-- one vertex update so a delayed bone palette cannot tear the seams.
local api=if game then nil else require("@lune/roblox")
local V=(Vector3 or api.Vector3).new
local rgb=(Color3 or api.Color3).new
local zero=V()
local Rows=if script then require(script.Parent.GripRows) else require("./GripRows")
local Clip={}
Clip.__index=Clip

function Clip.new(screen)
	local localPoints={}
	for _,i in {1,4,2,3} do table.insert(localPoints,V(unpack(screen[i]))) end
	return setmetatable({corners=localPoints,bounds={},plane={},a={},b={},c={},d={},x={},y={},
		points={},colors={},count=0,scale=1},Clip)
end
local function triangle(self,a,b,c,r,g,v)
	local p,i=self.points,self.count
	local colors=self.colors
	local scale=self.scale
	p[i+1],p[i+2],p[i+3]=a*scale,b*scale,c*scale
	colors[i+1],colors[i+2],colors[i+3]=rgb(r.X,r.Y,r.Z),rgb(g.X,g.Y,g.Z),rgb(v.X,v.Y,v.Z)
	self.count=i+3
end

-- The remaining polygon is convex. Each outside piece is emitted once.
local function cut(self,a,b,c,r,g,v)
	if a.Z>=0 and b.Z>=0 and c.Z>=0 then return end
	if a:Dot(b:Cross(c))>=0 then return end
	local edge=false
	for _,n in self.plane do
		local x,y,z=n:Dot(a),n:Dot(b),n:Dot(c)
		if x<=0 and y<=0 and z<=0 then
			triangle(self,a,b,c,r,g,v)
			return
		end
		if x<0 or y<0 or z<0 then edge=true end
	end
	if not edge then return end
	local p,t,q,h,out,ink=self.a,self.b,self.c,self.d,self.x,self.y
	p[1],p[2],p[3]=a,b,c
	t[1],t[2],t[3]=r,g,v
	local length=3
	for _,n in self.plane do
		local x,y=p[length],t[length]
		local dx=n:Dot(x)
		local inside,left=0,0
		for i=1,length do
			local u,w=p[i],t[i]
			local du=n:Dot(u)
			if (du<0)~=(dx<0) then
				local k=dx/(dx-du)
				local point,tint=x:Lerp(u,k),y:Lerp(w,k)
				inside+=1
				q[inside],h[inside]=point,tint
				left+=1
				out[left],ink[left]=point,tint
			end
			if du<0 then
				left+=1
				out[left],ink[left]=u,w
			else
				inside+=1
				q[inside],h[inside]=u,w
			end
			x,y,dx=u,w,du
		end
		for j=3,left do
			triangle(self,out[1],out[j-1],out[j],ink[1],ink[j-1],ink[j])
		end
		if inside<3 then break end
		length=inside
		p,t,q,h=q,h,p,t
	end
end
local function surface(self,points,faces,solid)
	for i=1,#faces,3 do
		local a,b,c=points[faces[i]],points[faces[i+1]],points[faces[i+2]]
		if solid then
			-- thumbMaterial never tests the display stencil.
			triangle(self,a.live,b.live,c.live,a.last,b.last,c.last)
		else
			cut(self,a.live,b.live,c.live,a.last,b.last,c.last)
		end
	end
end
function Clip:project(center,points,faces,grip,thumb)
	self.count=0
	local bounds=self.bounds
	for i,p in self.corners do bounds[i]=center*p end
	for i,p in bounds do
		local n=p:Cross(bounds[i%4+1])
		self.plane[i]=if n:Dot(center.Position)<0 then -n else n
	end
	-- The thumb has fixed topology, including on interrupted swipes.
	if thumb then surface(self,thumb.items,thumb.triangles,true) end
	if grip then surface(self,grip.items,grip.triangles,false) end
	surface(self,points,faces,false)
	return self.count
end

Clip.capacity=1152
function Clip.bind(bank,parent,depth,rig)
	local hand=bank.paint and bank.paint.clothes.Hand
	if not hand or not (hand.palm and hand.grip and hand.thumb) then return nil end
	local batch=require(script.Parent.Splinters).surface(Clip.capacity)
	if not batch then return nil end
	local self=Clip.new(bank.index.Hand.screen)
	self.scale=depth*.5
	self.batch,self.hand=batch,hand
	self.fallback={}
	local part=batch.part
	part.Size=V(2,2,2)
	part.Color=rgb(1,1,1)
	part.Name="GrippingFingers"
	part.Parent=parent
	table.insert(bank.sources,batch.mesh)
	for _,name in {"Palm","Grip","Thumb"} do
		local source=rig.model[name]
		local skin=hand[string.lower(name)]
		self.fallback[skin]={part=source,alpha=source.Transparency}
		skin.clipped=true
		source.Transparency=1
	end
	return self
end
function Clip:draw(center,eye,field,view)
	local batch,hand=self.batch,self.hand
	-- Match the glass even when EditableMesh uploads reach the GPU one
	-- frame later. The pool has a unit bounding box and a size of two.
	batch.part.CFrame=eye*(center.Rotation+center.Position*(2*self.scale))
	local active=field and field.held>0
	if self.retired or (not active and not self.held and self.revision==hand.revision) then return end
	self.held=active
	if self.revision~=hand.revision then
		self.revision=hand.revision
		self:project(center,hand.palm.items,hand.palm.triangles,hand.grip,hand.thumb)
	end
	local n=self.count
	local points,colors=self.points,self.colors
	local vi,ci=batch.vi,batch.ci
	if n>#vi then
		-- A new artist-authored animation may require a larger pool.
		-- Leave the original skinned model behind the aperture.
		for skin,original in self.fallback do
			skin.clipped=false
			for _,v in skin.items do v.last=nil end
			original.part.Transparency=original.alpha
		end
		hand.eye=nil
		batch.part.Transparency=1
		self.retired=true
		return
	end
	if active then
		self.rows=self.rows or Rows.new()
		points,colors,n=self.rows:apply(points,colors,n,#vi,field,view,#hand.thumb.triangles)
	end
	-- Collapse unused triangles once. After that only positions left
	-- by a longer pose need clearing. Every new face gets fresh colours.
	-- Reuse the same staging arrays across swipes and tape slices.
	self.output=self.output or table.create(#vi)
	self.ids=self.ids or table.create(#vi)
	local out,ids=self.output,self.ids
	local endAt=math.max(n,self.written or #vi)
	if endAt==0 then return end
	table.clear(out)
	table.clear(ids)
	local back=center:Inverse()
	local translation=back.Position*self.scale
	for i=1,n do out[i]=back:VectorToWorldSpace(points[i])+translation end
	for i=n+1,endAt do out[i]=zero end
	table.move(vi,1,endAt,1,ids)
	batch.mesh:BatchSetValues(ids,out)
	self.written=n
	if n==0 then return end
	table.clear(out)
	table.clear(ids)
	table.move(ci,1,n,1,ids)
	table.move(colors,1,n,1,out)
	batch.mesh:BatchSetValues(ids,out)
end
return Clip
