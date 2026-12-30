-- Each run of repeated tape rows samples a single horizontal ray plane.
-- Intersect it with the actual scene triangles. Present the cut as a short
-- strip in the same camera and depth buffer as the rest of the scene.
local R=if game then nil else require("@lune/roblox")
local V,U=(Vector3 or R.Vector3).new,(Vector2 or R.Vector2).new
local min,max,abs=math.min,math.max,math.abs
local read,float,byte,signed=buffer.readu16,buffer.readf32,buffer.readu8,buffer.readi8
local Slice={}
Slice.__index=Slice
local span,group=10,16

local function bounds(vertices,raw,faces,nf)
	local blocks={}
	for i=1,nf,span do
		local first=faces+6*(i-1)
		local stop=faces+6*min(nf,i+span-1)
		local lo,hi=vertices[1+read(raw,first)],vertices[1+read(raw,first)]
		for j=first+2,stop-2,2 do
			local p=vertices[1+read(raw,j)]
			lo,hi=lo:Min(p),hi:Max(p)
		end
		blocks[#blocks+1]={center=(lo+hi)*.5,extent=(hi-lo)*.5,first=first,last=stop-6}
	end
	-- The spline exporter keeps neighbouring triangles close in the
	-- stream. Skip an entire run before visiting small groups of faces.
	local groups={}
	for a=1,#blocks,group do
		local b=min(#blocks,a+group-1)
		local lo,hi=blocks[a].center,blocks[a].center
		for j=a,b do
			local box=blocks[j]
			lo,hi=lo:Min(box.center-box.extent),hi:Max(box.center+box.extent)
		end
		groups[#groups+1]={center=(lo+hi)*.5,extent=(hi-lo)*.5,a=a,b=b}
	end
	return blocks,groups
end

function Slice.new(d,data,cast,base)
	local start,count=d.offset,d.nv
	local idx=start+20*count
	-- Only retain the lane data. The source block also carries distant
	-- scenery, lighting, character animation and level-specific props.
	local normals,rgb,faces=8*count,11*count,14*count
	local raw=buffer.create(faces+6*d.nf)
	buffer.copy(raw,normals,data,d.normals,3*count)
	buffer.copy(raw,rgb,data,d.rgb,3*count)
	buffer.copy(raw,faces,data,idx,6*d.nf)
	local vertices=table.create(count)
	for i=1,count do
		local j=start+(i-1)*20
		vertices[i]=V(float(data,j),float(data,j+4),float(data,j+8))
		buffer.copy(raw,(i-1)*8,data,j+12,8)
	end
	local blocks,groups=bounds(vertices,raw,faces,d.nf)
	local slots
	if cast then
		slots={}
		local at=base+d.occlusion.at
		for i=1,d.occlusion.count do slots[read(data,at+2*(i-1))+1]=i end
	end
	return setmetatable({p=vertices,data=raw,normals=normals,rgb=rgb,base=faces,blocks=blocks,groups=groups,
		steel=d.steel,matte=d.matte,cull=d.cull,slots=slots,cast=cast,stone=d.name and d.name:match("^TrackMatTile")~=nil},Slice)
end

-- Standard/Cool subdivides the pylon shafts and lights them per eye.
-- Read the final fixed topology once. Its IDs can be sparse, reordered
-- and unrelated to the packed file. The positions are rigid but the
-- light and the neutral shading normals change while the camera moves.
function Slice.live(mesh,cull,seams)
	local ids=mesh:GetVertices()
	assert(#ids<=65536,"support vertex count")
	local vertices,number,colors,normals=table.create(#ids),{},{},{}
	if not seams then
		for i,id in ids do
			vertices[i],number[id]=mesh:GetPosition(id),i-1
			colors[i]=assert(mesh:GetVertexColors(id)[1],"support color")
			normals[i]=assert(mesh:GetVertexNormals(id)[1],"support normal")
		end
	end
	local faces=mesh:GetFaces()
	local raw=buffer.create(6*#faces)
	for i,id in faces do
		local corners=mesh:GetFaceVertices(id)
		local tints=seams and mesh:GetFaceColors(id)
		local directions=seams and mesh:GetFaceNormals(id)
		for j=1,3 do
			-- The pylon shares positions at hard edges. Its individual
			-- colour handles retain the distinct normals on either side.
			local key=if seams then tints[j] else corners[j]
			if seams and not number[key] then
				local n=#vertices+1
				assert(n<=65536,"support corner count")
				number[key]=n-1
				vertices[n],colors[n],normals[n]=mesh:GetPosition(corners[j]),key,directions[j]
			end
			buffer.writeu16(raw,6*(i-1)+2*(j-1),number[key])
		end
	end
	local blocks,groups=bounds(vertices,raw,0,#faces)
	return setmetatable({p=vertices,data=raw,base=0,blocks=blocks,groups=groups,mesh=mesh,
		colors=colors,normals=normals,cull=cull},Slice)
end
local blank=U(0,0)
local function point(t,i,face)
	if t.mesh then
		local c=t.mesh:GetColor(t.colors[i])
		return blank,t.mesh:GetNormal(t.normals[i]),V(c.R,c.G,c.B)*63
	end
	local data=t.data
	local offset=(i-1)*8
	local uv=U(float(data,offset),float(data,offset+4))
	if t.steel then uv=t.steel:sample(face,uv) end
	local n=t.normals+(i-1)*3
	local normal=V(signed(data,n),signed(data,n+1),signed(data,n+2))
	if t.matte and normal.Z>100 then normal=V(.933,-.345,.10).Unit*127 end
	local s=t.rgb+(i-1)*3
	local slot=t.slots and t.slots[i]
	if slot then
		local tint=t.cast.values[slot]
		return uv,normal,V(tint.R,tint.G,tint.B)*63
	end
	return uv,normal,V(byte(data,s),byte(data,s+1),byte(data,s+2))
end
local function direction(q,v,fallback)
	return q:VectorToWorldSpace(if v:Dot(v)>.00001 then v else fallback).Unit
end

-- At the bridge, three simultaneous holds can cross nearly 300 faces.
-- Most belong to other columns behind the gate. Resolve visibility at
-- tape pixel centres before sampling colour or spending a pool slot.
local Coverage={}
Coverage.__index=Coverage
function Slice.coverage()
	return setmetatable({n=0,limit=math.huge,pool={},planes={},visible={}},Coverage)
end
function Coverage:begin(rows)
	self.n=0
	for i,row in rows do
		local plane=self.planes[i]
		if not plane then
			plane={depth={},owner={}}
			self.planes[i]=plane
		else
			table.clear(plane.depth)
			table.clear(plane.owner)
		end
		row.plane=plane
	end
end
function Coverage:claim(row,view,l,r,z,w)
	local inv,mid=1/view.slope,.5*view.columns+.5
	local a,b=max(1,math.ceil(l*inv+mid)),min(view.columns,math.ceil(r*inv+mid)-1)
	if b<a then return end
	local delta=(1/w-1/z)*view.slope/(r-l)
	local t=1/z+(a-mid-l*inv)*delta
	local depth,owner=row.plane.depth,row.plane.owner
	local item
	for x=a,b do
		if t>(depth[x] or 0) then
			if not item then
				self.n+=1
				item=self.pool[self.n] or {}
				self.pool[self.n]=item
				item.count=0
			end
			local old=owner[x]
			if old then old.count-=1 end
			depth[x],owner[x]=t,item
			item.count+=1
		end
		t+=delta
	end
	return item
end
function Coverage:resolve(out)
	local hits=self.visible
	table.clear(hits)
	for i=1,self.n do
		local t=self.pool[i]
		if t.count>0 then hits[#hits+1]=t end
	end
	-- Preserve broad surfaces first on very wide screens.
	if #hits>out.limit then table.sort(hits,function(a,b) return a.count>b.count end) end
	for i=1,min(#hits,out.limit) do
		local t=hits[i]
		local _,n,c=point(t.tile,t.i)
		local _,nl,cl=point(t.tile,t.j)
		local _,nr,cr=point(t.tile,t.k)
		out:quad(t.row,t.left,t.right,t.z,t.w,blank,blank,blank,blank,
			direction(t.frame,n:Lerp(nl,t.s),t.normal),direction(t.frame,n:Lerp(nr,t.v),t.normal),
			c:Lerp(cl,t.s)/63,c:Lerp(cr,t.v)/63)
	end
	return #hits
end

-- A line cuts two edges of a triangle. Keep the facing and interpolate
-- UV, tint and normal along those edges just as for a regular mesh pixel.
local function segment(self,view,row,out,face,i,j,k,a,b,c,da,db,dc)
	local s,w=da/(da-db),da/(da-dc)
	local l,r=a:Lerp(b,s)-view.eye,a:Lerp(c,w)-view.eye
	local zl,zr=l:Dot(view.depth),r:Dot(view.depth)
	if zl<view.near or zr<view.near or min(zl,zr)>view.far then return end
	local x,y=l:Dot(view.right),r:Dot(view.right)
	local left,right=x/zl,y/zr
	if min(left,right)>view.edge or max(left,right)<-view.edge then return end
	if abs(right-left)<view.slope then
		-- A subpixel span that misses all pixel centres adds no detail.
		local inv=1/view.slope
		local half=.5*(view.columns or 0)
		if math.ceil(left*inv+half-.5)==math.ceil(right*inv+half-.5) then return end
	end
	local edge,side=b-a,c-a
	local normal=edge:Cross(side)
	local distance=normal:Dot(l)
	if abs(distance)<1e-7 or (self.cull and distance>0) then return end
	-- In a plane, inverse depth varies linearly in screen space.
	-- Bias toward the closer boundary just enough to clear this
	-- face, keeping the strip *behind* nearby actors and pickups.
	local gradient=normal:Dot(view.up)/distance
	local dz=max(0,(row.top-row.sample)*gradient,(row.bottom-row.sample)*gradient)
	local bias=max(.80,.996/(1+dz*max(zl,zr)))
	if out.claim then
		if left>right then
			left,right,zl,zr=right,left,zr,zl
			j,k,s,w=k,j,w,s
		end
		local z,d=zl*view.scale,zr*view.scale
		local t=out:claim(row,view,left,right,z,d)
		if t then
			t.tile,t.frame,t.normal,t.row=self,view.frame,normal,row
			t.left,t.right,t.z,t.w=left,right,z*bias,d*bias
			t.i,t.j,t.k,t.s,t.v=i,j,k,s,w
		end
		return
	end
	local a0,n0,h0=point(self,i,face)
	local a1,n1,h1=point(self,j,face)
	local a2,n2,h2=point(self,k,face)
	local u,v=a0:Lerp(a1,s),a0:Lerp(a2,w)
	-- Keep a finite derivative across the sample, for the tangent basis
	-- of the normal map. Both edges stay within the same source row.
	local du=(a1-a0)*math.clamp(zl*view.slope*.01/(da-db),-.03,.03)
	local dv=(a2-a0)*math.clamp(zr*view.slope*.01/(da-dc),-.03,.03)
	local q=view.frame
	local nl=direction(q,n0:Lerp(n1,s),normal)
	local nr=direction(q,n0:Lerp(n2,w),normal)
	local cl,cr=h0:Lerp(h1,s)/63,h0:Lerp(h2,w)/63
	if left>right then
		left,right,zl,zr=right,left,zr,zl
		u,v,du,dv,nl,nr,cl,cr=v,u,dv,du,nr,nl,cr,cl
	end
	out:quad(row,left,right,zl*view.scale*bias,zr*view.scale*bias,u,v,du,dv,nl,nr,cl,cr)
end

local function cut(self,view,row,out,block,normal,dist)
	local data,points=self.data,self.p
	for index=block.first,block.last,6 do
		if out.n>=out.limit then return end
		local i,j,k=1+read(data,index),1+read(data,index+2),1+read(data,index+4)
		local a,b,c=points[i],points[j],points[k]
		local x,y,z=a:Dot(normal)-dist,b:Dot(normal)-dist,c:Dot(normal)-dist
		if (x>=0)==(y>=0) then
			if (z>=0)==(x>=0) then continue end
			segment(self,view,row,out,1+(index-self.base)/6,k,i,j,c,a,b,z,x,y)
		elseif (y>=0)==(z>=0) then
			segment(self,view,row,out,1+(index-self.base)/6,i,j,k,a,b,c,x,y,z)
		else
			segment(self,view,row,out,1+(index-self.base)/6,j,k,i,b,c,a,y,z,x)
		end
	end
end

function Slice:draw(frame,scale,view,rows,out)
	local inv=frame:Inverse()
	local eye,depth=inv.Position/scale,inv.LookVector
	view.frame,view.scale,view.near=frame,scale,view.clip/scale
	view.eye,view.depth,view.right,view.up=eye,depth,inv.RightVector,inv.UpVector
	local front=eye:Dot(depth)+view.near
	-- Marble lanes split the same face repeatedly to encode pigment
	-- boundaries. Use the ordinary shaded road once one tape pixel
	-- spans 9 cm of that mesh. This affects the extra row copy only.
	local farPlane=if self.stone then .09/view.slope else math.huge
	local back=eye:Dot(depth)+farPlane
	view.far=farPlane
	for _,r in rows do
		local n=inv.UpVector-depth*r.sample
		r.nd,r.dist=n,n:Dot(eye)
		r.ext=V(abs(n.X),abs(n.Y),abs(n.Z))
	end
	local side=view.right
	local lateral=V(abs(side.X),abs(side.Y),abs(side.Z))
	local look=V(abs(depth.X),abs(depth.Y),abs(depth.Z))
	local origin=eye:Dot(side)
	local at=eye:Dot(depth)
	local blocks=self.blocks
	for _,run in self.groups do
		local center,radius=run.center,run.extent
		local mid,rho=center:Dot(depth),radius:Dot(look)
		if mid-rho>back then continue end
		local far=mid+rho
		if far<front or abs(center:Dot(side)-origin)>radius:Dot(lateral)+view.edge*(far-at) then continue end
		for _,row in rows do
			local normal,dist,ext=row.nd,row.dist,row.ext
			if abs(normal:Dot(center)-dist)>ext:Dot(radius)+.00005 then continue end
			for k=run.a,run.b do
				local box=blocks[k]
				local m,r=box.center,box.extent
				if abs(normal:Dot(m)-dist)>ext:Dot(r)+.00002 then continue end
				local a,b=m:Dot(depth),r:Dot(look)
				if a-b>back then continue end
				local z=a+b
				if z<front or abs(m:Dot(side)-origin)>r:Dot(lateral)+view.edge*(z-at) then continue end
				cut(self,view,row,out,box,normal,dist)
				if out.n>=out.limit then return end
			end
		end
	end
end
return Slice
