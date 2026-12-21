-- One reserved triangle list for all generations. Changing topology
-- never yields in a collision callback or opens another viewport.
local Pool=require(script.Parent.Splinters)
local V=Vector3.new
local origin=V(0,0,18)
local unit=32
local stride=3
local projection=.5/math.tan(math.rad(25))
local Pottery={}
Pottery.__index=Pottery
function Pottery.new(parent,paint)
	local batch,why=Pool.surface(3650)
	if not batch then batch,why=Pool.surface(1720) end
	if not batch then warn("CNOLM | ceramic mesh",why) return end
	local p=batch.part
	p.Name=if paint.glass then "BrokenGlass" else "Glaze"
	p.Transparency=1
	p.Size=V(unit,unit,unit)
	p.CFrame=CFrame.new(if paint.glass then V(0,3,5) else origin)
	p.Color=Color3.new(1,1,1)
	p.Parent=parent
	batch.paint=paint
	batch.origin=if paint.glass then V(0,3,5) else origin
	batch.positions,batch.colors,batch.points,batch.ink={},{},{},{}
	batch.active={}
	batch.limit,batch.last,batch.band=#batch.vi,#batch.vi,1
	return setmetatable(batch,Pottery)
end
local function recent(b)
	return not b.asleep or b.asleep<.5
end
local function resize(self,clay,eye)
	local order=table.clone(clay.fragments)
	local wanted=0
	for _,b in order do wanted+=#b.shape.indices end
	if wanted>self.limit then
		-- If a second impact exhausts the mobile allocation, keep the
		-- largest visible shards closest to this camera intact.
		local function rank(o)
			local ray=o.pos-eye
			return o.shape.size.Magnitude^2/(.02+ray:Dot(ray))
		end
		table.sort(order,function(a,b) return rank(a)>rank(b) end)
	end
	table.clear(self.active)
	local n=0
	for _,b in order do
		local shape=b.shape
		if n+#shape.indices>self.limit then continue end
		local samples={}
		local ids={}
		local chart={}
		for j,index in shape.indices do
			local key=chart[index]
			if not key then
				key=#samples+1
				local v=shape.vertices[index]
				samples[key]={v.p-shape.pivot,v.n}
				chart[index]=key
			end
			ids[j]=key
		end
		table.insert(self.active,{b=b,offset=n,indices=ids,pts=samples,at={},tint={}})
		n+=#ids
	end
	if self.last>n then
		local tail,blank={},{}
		for i=n+1,self.last do
			tail[#tail+1]=self.vi[i]
			blank[#blank+1]=Vector3.zero
		end
		self.mesh:BatchSetValues(tail,blank)
	end
	self.last=n
	self.part.Transparency=if n>0 then (if self.paint.glass then .32 else 0) else 1
	self.part:SetAttribute("Triangles",n/3)
	self.part:SetAttribute("Requested",wanted/3)
	self.part:SetAttribute("Pieces",#self.active)
	self.revision=clay.revision
end
function Pottery:draw(clay,eye,alpha)
	local changed=clay.revision~=self.revision
	if changed then resize(self,clay,eye.Position) end
	if self.last==0 then return end
	local light=self.paint
	local prepare=changed or not self.eye or (self.eye-eye.Position).Magnitude>.36
	local turns=not self.eye or (self.eye-eye.Position).Magnitude>.005
	if turns then self.eye=eye.Position end
	local up,forward=eye.UpVector,eye.LookVector
	local view=eye.Position
	local flat=math.max(0,light.sun.Y)
	local vertices,inks,points,shades=self.positions,self.colors,self.points,self.ink
	table.clear(vertices) table.clear(inks) table.clear(points) table.clear(shades)
	for i,entry in self.active do
		local b=entry.b
		local moving=recent(b)
		local write=changed or moving or entry.awake
		local tint=prepare or ((turns or moving or entry.awake) and i%stride+1==self.band)
		entry.awake=moving
		if not write and not tint then continue end
		local pos=if b.previous and moving then b.previous:Lerp(b.pos,alpha) else b.pos
		local rot=if b.before and moving then b.before:Lerp(b.rotation,alpha) else b.rotation
		for j,p in entry.pts do
			local point=pos+rot:VectorToWorldSpace(p[1])
			if write then entry.at[j]=(point-self.origin)/unit end
			if tint then
				local ray=view-point
				local dir=if ray.Magnitude>.0001 then light.basis:VectorToWorldSpace(ray.Unit) else -forward
				local normal=light.basis:VectorToWorldSpace(rot:VectorToWorldSpace(p[2]))
				local h=math.clamp(.5-projection*up:Dot(ray)/math.max(.05,-forward:Dot(ray)),0,1)
				local c=light:paint("Vase",normal,dir,h,1,flat)
				entry.tint[j]=Color3.new(c.X,c.Y,c.Z)
			end
		end
		for j,id in entry.indices do
			local k=entry.offset+j
			if write then
				vertices[#vertices+1]=self.vi[k]
				points[#points+1]=entry.at[id]
			end
			if tint then
				inks[#inks+1]=self.ci[k]
				shades[#shades+1]=entry.tint[id]
			end
		end
	end
	if #vertices>0 then self.mesh:BatchSetValues(vertices,points) end
	if #inks>0 then self.mesh:BatchSetValues(inks,shades) end
	self.band=self.band%stride+1
end
function Pottery:destroy()
	self.part:Destroy()
	self.mesh:Destroy()
end
return Pottery
