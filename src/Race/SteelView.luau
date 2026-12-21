-- One road, one material and one depth test. Only the UVs that cross
-- a sampling threshold need updating. Geometry, collision, the camera
-- and the fixed-step rider never change with filtering.
local SteelView={}
SteelView.__index=SteelView
local api=if not Vector3 then require("@lune/roblox") else nil
local V,U=(Vector3 or api.Vector3).new,(Vector2 or api.Vector2).new
local min,floor=math.min,math.floor
local function uv(desc,coord,level)
	local l=if level==0 then desc.indirect elseif level==-1 then desc.ceiling else desc.levels[level]
	if desc.vertical then
		return U(coord.X,(l.start+l[2]*coord.Y)/desc.h)
	else
		return U((l.start+l[1]*coord.X)/desc.w,coord.Y)
	end
end
function SteelView.new(desc,center)
	return setmetatable({layout=desc,center=V(unpack(center)),points={},blocks={},byKey={},eyes={},faces={},shifts={},serial=0},SteelView)
end
-- Keep the actual directional shadow, even on a curved face with a
-- bright reflection. Mesh data is released immediately after assembly.
function SteelView:occlusion(raw,offset,count)
	assert(self.layout.indirect)
	local shade=table.create(count)
	for i=0,count-1 do shade[i+1]=bit32.extract(buffer.readu8(raw,offset+floor(i/8)),i%8) end
	self.shade=shade
end
local function add(self,block,coord,key)
	local existing=block.codes[key]
	if existing then return existing end
	-- A fixed copy can reorder attributes and combine identical ones.
	-- Encode the ordinal in two exact eight-bit fractions until the
	-- final mesh returns its own handles. No mesh is displayed yet.
	local index=self.serial
	assert(index<65536)
	self.serial=index+1
	local code=self.mesh:AddUV(U((index%256)/256,floor(index/256)/256))
	block.codes[key]=code
	block.ids[#block.ids+1]=index+1
	block.coords[#block.coords+1]=coord
	return code
end
function SteelView:face(mesh,face,coords,a,b,c)
	self.mesh=mesh
	local p,q,r=self.points[a],self.points[b],self.points[c]
	local center=(p+q+r)/3
	local shade=self.shade
	local dark=shade and shade[a]+shade[b]+shade[c]>=2
	local ceiling=dark and (q-p):Cross(r-p).Y<0
	local key=if ceiling then "ceiling" elseif dark then "ambient" else V(floor(center.X/3),floor(center.Y/3),floor(center.Z/3))
	local block=self.byKey[key]
	if not block then
		block={pos=center+self.center,level=if ceiling then -1 elseif dark then 0 else #self.layout.levels,codes={},ids={},coords={}}
		self.byKey[key]=block
		if not dark then self.blocks[#self.blocks+1]=block end
	end
	local x,y,z=coords[a],coords[b],coords[c]
	local shift=if self.layout.vertical then U(0,floor(min(x.Y,y.Y,z.Y)-.125))
		else U(floor(min(x.X,y.X,z.X)-.125),0)
	local n=#self.faces+1
	self.faces[n],self.shifts[n]=block,shift
	local index=(shift.X+shift.Y)*65536
	mesh:SetFaceUVs(face,{add(self,block,x-shift,index+a),add(self,block,y-shift,index+b),add(self,block,z-shift,index+c)})
end
function SteelView:sample(face,point)
	return uv(self.layout,point-self.shifts[face],self.faces[face].level)
end
function SteelView:seal(fixed)
	local handles,values={},{}
	for _,id in fixed:GetUVs() do
		local marker=fixed:GetUV(id)
		local index=1+math.round(marker.X*256)+256*math.round(marker.Y*256)
		assert(index<=self.serial and not handles[index],"Ambiguous fixed road UV")
		handles[index]=id
	end
	self.mesh=fixed
	for _,block in self.byKey do
		block.codes=nil
		for i,index in block.ids do
			block.ids[i]=assert(handles[index],"Missing fixed road UV")
			values[index]=uv(self.layout,block.coords[i],block.level)
		end
	end
	assert(#values==self.serial)
	fixed:BatchSetValues(handles,values)
	self.points,self.byKey,self.shade=nil,nil,nil
end
local ratio=360/math.tan(math.rad(25))
function SteelView:draw(eye,tangent,height,viewer)
	if height<2 then return end
	local scale=tangent*ratio/height
	local pos,dir=eye.Position,eye.LookVector
	local record=self.eyes[viewer]
	if record and record.scale==scale and (record.pos-pos).Magnitude<.08 and record.dir:Dot(dir)>.99995 then return end
	if not record then record={} self.eyes[viewer]=record end
	record.scale,record.pos,record.dir=scale,pos,dir
	local other=self.eyes[3-viewer]
	local mesh,layout=self.mesh,self.layout
	local levels=layout.levels
	for _,b in self.blocks do
		local z=dir:Dot(b.pos-pos)
		local depth=if z>-6 then z*scale else math.huge
		if other then
			local second=other.dir:Dot(b.pos-other.pos)
			if second>-6 then depth=min(depth,second*other.scale) end
		end
		if depth==math.huge then continue end
		local level=b.level
		-- A small overlap stops a moving patch changing back and forth
		-- at the edge of two levels during a jump.
		while level<#levels and depth>levels[level][3]*1.05 do level+=1 end
		while level>1 and depth<levels[level-1][3]*.95 do level-=1 end
		if b.level==level then continue end
		b.level=level
		for k,id in b.ids do mesh:SetUV(id,uv(layout,b.coords[k],level)) end
	end
end
return SteelView
