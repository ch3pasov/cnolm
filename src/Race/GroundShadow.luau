-- Orthographic shadow rays in the lounge frame. Both cameras share the
-- original floor textures. No extra parts, lights or individual blob decals.
local api=if game then nil else require("@lune/roblox")
local Roster=if game then require(script.Parent.Roster) else require("./Roster")
local V=(Vector3 or api.Vector3).new
local T=(Vector2 or api.Vector2).new
local floor,ceil,min,max=math.floor,math.ceil,math.min,math.max
local byte,short,word=buffer.readu8,buffer.readi16,buffer.readu16
local fill,copy=buffer.fill,buffer.copy
local Counter=if game then require(script.Parent.CounterLight) else require("./CounterLight")
local Shadow={}
Shadow.__index=Shadow

local function caster(info,data)
	local m={p={},a={},b={},w={},faces={},points={}}
	assert(buffer.len(data)==info.nv*12+info.nf*6)
	for i=1,info.nv do
		local t=(i-1)*12
		m.p[i]=V(short(data,t),short(data,t+2),short(data,t+4))*.0001
		m.a[i]=word(data,t+6)
		m.b[i]=word(data,t+8)
		m.w[i]=word(data,t+10)/255
	end
	for i=1,info.nf*3 do m.faces[i]=word(data,info.nv*12+2*i-2)+1 end
	return m
end

-- Project to the zero plane first. The two receivers then differ by
-- a constant translation, so the skin is posed only once per tick.
local function deform(m,rig,ray)
	local x0,x1,z0,z1=math.huge,-math.huge,math.huge,-math.huge
	local pts=m.points
	local poses=rig.poses
	local root=rig.at
	for i,p in m.p do
		local w=m.w[i]
		local v=poses[m.a[i]]*p
		if w>0 then v=v:Lerp(poses[m.b[i]]*p,w) end
		v=root*v
		if m.height then m.height[i]=v.Y end
		v-=ray*v.Y
		x0,x1=min(v.X,x0),max(v.X,x1)
		z0,z1=min(v.Z,z0),max(v.Z,z1)
		pts[i]=v
	end
	m.x0,m.x1,m.z0,m.z1=x0,x1,z0,z1
end
local function receiver(bank,key,light)
	local suffix=if bank.bar then "" else light.level
	local name=key..suffix
	local info=bank.index[name]
	local w,h=info.w,info.h
	local y,x,z,u,v=unpack(bank.meta.receivers[key])
	local ray=light.localSun/light.localSun.Y
	local du,dv=(y*ray.X-x)*u,(y*ray.Z-z)*v
	local lit=bank.media:buffer(name)
	local shade=bank.media:buffer(key.."Shade"..suffix)
	assert(w%4==0 and buffer.len(lit)==w*h*4 and buffer.len(shade)==w*h*3)
	local output=buffer.create(w*h*4)
	copy(output,0,lit)
	return {key=key,w=w,h=h,u=u,v=v,x=du,z=dv,ray=ray,height=y,
		pixels=output,image=bank:image(name),lit=lit,shade=shade,mask=buffer.create(w*h),
		lo=table.create(h,w),hi=table.create(h,-1),prevLo=table.create(h,w),prevHi=table.create(h,-1),prevMask=buffer.create(w*h),
		starts={},ends={},vx={},vz={},coverage=buffer.create(w*h)}
end
function Shadow.new(bank,ids,meta)
	local light=bank.paint
	local self=setmetatable({casters={},planes={},ray=light.localSun/light.localSun.Y,
		light=light,device=if bank.bar then nil else bank.index.Station.light.phoneShadow[tostring(light.level)]},Shadow)
	for _,id in ids do
		local key="Hero"..Roster.motion(id,meta).."Shadow"
		self.casters[id]=caster(bank.index[key],bank.media:buffer(key))
		if bank.bar then self.casters[id].height={} end
	end
	if bank.bar and bank.index.Lounge.lighting.panels then
		self.counter=Counter.receivers(bank,self.ray)
		if game then
			local ok,cache=pcall(require(script.Parent.IdleMask).load)
			if ok then self.idle=cache
			else warn("CNOLM | Projecting idle shadows live",cache) end
		end
	end
	local names=if bank.bar then {"LoungeFloor","Pavement"} else {"Paving","Stairs"}
	for _,key in names do self.planes[#self.planes+1]=receiver(bank,key,light) end
	return self
end

-- Rasterize the union at texel centres. Shared or hidden edges cannot
-- darken a pixel repeatedly. Keep a dirty interval and a spare edge
-- texel on each scan line for coverage filtering and the following tick.
local function triangle(r,a,b,c,d,e,f)
	if b>d then a,b,c,d=c,d,a,b end
	if d>f then c,d,e,f=e,f,c,d end
	if b>d then a,b,c,d=c,d,a,b end
	local y0,y1=max(1,ceil(b-.5)),min(r.h-1,ceil(f-.5))
	if y0>=y1 then return end
	local slope=(e-a)/(f-b)
	local first=if d>b then (c-a)/(d-b) else 0
	local last=if f>d then (e-c)/(f-d) else 0
	local w=r.w
	for y=y0,y1-1 do
		local q=y+.5
		local x=a+slope*(q-b)
		local u=if q<d then a+first*(q-b) else c+last*(q-d)
		if x>u then x,u=u,x end
		local low,high=max(1,ceil(x-.5)),min(w-1,ceil(u-.5))
		if low<high then
			fill(r.mask,w*y+low,1,high-low)
			local j=y+1
			r.lo[j]=min(low,r.lo[j])
			r.hi[j]=max(high-1,r.hi[j])
		end
	end
end
Shadow.triangle=triangle
local function draw(r,m)
	local x,z,u,v=r.x,r.z,r.u,r.v
	if m.x0*u+x>=r.w or m.x1*u+x<0 or m.z1*v+z>=r.h or m.z0*v+z<0 then return end
	local left,top=r.vx,r.vz
	for i,p in m.points do left[i],top[i]=p.X*u+x,p.Z*v+z end
	local f=m.faces
	for i=1,#f,3 do
		local a,b,c=f[i],f[i+1],f[i+2]
		triangle(r,left[a],top[a],left[b],top[b],left[c],top[c])
	end
end

-- The outline of a convex fragment consists of edges whose incident
-- face normals disagree about the light. A fan from its centre fills it.
local function ceramic(r,b,alpha)
	if b.broken or b.body.reach<.03 then return end
	local pos=if b.previous then b.previous:Lerp(b.pos,alpha) else b.pos
	local rot=if b.before then b.before:Lerp(b.rotation,alpha) else b.rotation
	local hull=b.body
	local pivot=pos+rot:VectorToWorldSpace(hull.com)
	if pivot.Y+hull.reach<r.height then return end
	local axis=rot:VectorToObjectSpace(r.ray)
	local cx=(pivot.X-r.ray.X*pivot.Y)*r.u+r.x
	local cz=(pivot.Z-r.ray.Z*pivot.Y)*r.v+r.z
	local size=hull.reach*max(r.u,-r.v)*r.ray.Magnitude
	if cx+size<0 or cz+size<0 or cx-size>=r.w or cz-size>=r.h then return end
	local planes=hull.planes
	for _,e in hull.edges do
		if (axis:Dot(planes[e.first].n)>0)==(axis:Dot(planes[e.last].n)>0) then continue end
		local p=rot:VectorToWorldSpace(e.p)
		local q=rot:VectorToWorldSpace(e.q)
		p-=r.ray*p.Y
		q-=r.ray*q.Y
		triangle(r,cx,cz,cx+p.X*r.u,cz+p.Z*r.v,cx+q.X*r.u,cz+q.Z*r.v)
	end
end

-- Fill between the two crossings of the projected device outline.
local function device(r,outline,scale)
	local center,poly=outline[1],outline[2]
	local x,z=center[1]*r.u+r.x,center[2]*r.v+r.z
	local ux,uz=scale*r.u,scale*r.v
	local prev=poly[#poly]
	local a,b=x+prev[1]*ux,z+prev[2]*uz
	local ymin,ymax=r.h,-1
	local left,right=r.starts,r.ends
	for _,q in poly do
		local c,d=x+q[1]*ux,z+q[2]*uz
		local i0=max(1,ceil(min(b,d)-.5))
		local i1=min(r.h-1,ceil(max(b,d)-.5))
		if i0<i1 then
			local step=(c-a)/(d-b)
			for y=i0,i1-1 do
				local k=ceil(a+(y+.5-b)*step-.5)
				if b<d then left[y+1]=k else right[y+1]=k end
			end
			ymin,ymax=min(i0,ymin),max(i1-1,ymax)
		end
		a,b=c,d
	end
	for y=ymin,ymax do
		local i=y+1
		local low,high=max(1,min(left[i],right[i])),min(r.w-1,max(left[i],right[i]))
		if low<high then
			fill(r.mask,r.w*y+low,1,high-low)
			r.lo[i]=min(low,r.lo[i])
			r.hi[i]=max(high-1,r.hi[i])
		end
	end
end

local function blend(pixels,lit,shade,i,n)
	local offset=i*4
	for k=0,2 do
		local c=byte(lit,offset+k)
		local dark=byte(shade,i*3+k)
		buffer.writeu8(pixels,offset+k,floor(c+(dark-c)*(n/8)+.5))
	end
end

local function update(r)
	local w,h,mask,pix,lit=r.w,r.h,r.mask,r.pixels,r.lit
	local x0,y0,x1,y1=w,h,-1,-1
	-- Diff four texels at a time. On an idle frame almost all spans
	-- match (pots and stationary fragments in particular). Include a
	-- one-texel margin around changes for the coverage filter.
	local lo,hi=r.lo,r.hi
	local old,starts,ends=r.prevMask,r.starts,r.ends
	local u32=buffer.readu32
	starts[1],ends[1],starts[h],ends[h]=w,-1,w,-1
	for j=2,h-1 do
		local left=min(lo[j],r.prevLo[j])
		local right=max(hi[j],r.prevHi[j])
		local l,rgt=w,-1
		if left<=right then
			local offset=(j-1)*w
			for col=floor(left*.25)*4,right,4 do
				local i=col+offset
				if u32(mask,i)~=u32(old,i) then
					if col<l then l=col end
					rgt=col+3
				end
			end
		end
		starts[j],ends[j]=l,rgt
	end
	r.prevLo,r.lo=lo,r.prevLo
	r.prevHi,r.hi=hi,r.prevHi
	r.prevMask,r.mask=mask,old
	for j=2,h-1 do
		local left=min(starts[j-1],starts[j],starts[j+1])-1
		local right=max(ends[j-1],ends[j],ends[j+1])+1
		if left>right then continue end
		left,right=max(floor(left*.25)*4,0),min(floor(right*.25)*4+3,w-1)
		local row=(j-1)*w
		-- Each byte stays in [0,8], so this sum performs four independent
		-- coverage filters without carries between neighbouring texels.
		local coverage,shaded=r.coverage,r.shade
		for i=row+left,row+right,4 do
			local n=4*u32(mask,i)+u32(mask,i-1)+u32(mask,i+1)+u32(mask,i-w)+u32(mask,i+w)
			if u32(coverage,i)==n then continue end
			buffer.writeu32(coverage,i,n)
			if n==0 then
				copy(pix,i*4,lit,i*4,16)
			elseif n==0x08080808 then
				for k=i,i+3 do buffer.writeu32(pix,k*4,bit32.bor(u32(shaded,k*3),0xff000000)) end
			else
				for k=i,i+3 do blend(pix,lit,shaded,k,byte(coverage,k)) end
			end
		end
		x0,x1=min(x0,left),max(x1,right)
		y0,y1=min(y0,j-1),j-1
	end
	if x0>x1 then return 0 end
	local width,height=x1-x0+1,y1-y0+1
	-- Round up into a few reusable staging sizes. At most one partial
	-- texture write per receiver and frame, independent of the player count.
	width=min(w,ceil(width/32)*32)
	height=min(h,ceil(height/32)*32)
	x0,y0=min(w-width,x0),min(h-height,y0)
	local size=width*height*4
	-- WritePixelsBuffer requires the exact byte count. Cache only
	-- the last two extents while a silhouette crosses a 32px boundary.
	local tmp=r.scratch
	if not tmp or buffer.len(tmp)~=size then
		tmp=r.spare
		if not tmp or buffer.len(tmp)~=size then tmp=buffer.create(size) end
		r.spare,r.scratch=r.scratch,tmp
	end
	for i=0,height-1 do copy(tmp,i*width*4,pix,((i+y0)*w+x0)*4,width*4) end
	r.image:WritePixelsBuffer(T(x0,y0),T(width,height),tmp)
	return size
end

function Shadow:draw(rigs,clay,alpha,tick)
	if self.tick==tick then return end
	self.tick=tick
	for id,m in self.casters do
		local rig=rigs[id]
		m.active=rig.at~=nil and rig.model.Parent~=nil and #rig.poses>0
		m.slot=if m.active and self.idle and rig.shadowPose then self.idle:slot(id,rig.shadowPose) else nil
		if m.slot then m.active=false end
		if m.active then deform(m,rig,self.ray) end
	end
	if self.counter then
		self.counter:cast(self.casters,triangle,tick)
		for _,m in self.casters do
			if m.slot then
				self.idle:apply(m.slot+8,self.counter.surfaces.CounterTop)
				self.idle:apply(m.slot+12,self.counter.surfaces.CounterLeft)
			end
		end
	end
	local total=0
	for i,r in self.planes do
		fill(r.mask,0,0)
		for i=1,r.h do r.lo[i],r.hi[i]=r.w,-1 end
		local scale=self.light.phoneScale
		if scale and scale>.02 then device(r,self.device,scale) end
		for _,m in self.casters do
			if m.active then draw(r,m)
			elseif m.slot then self.idle:apply(m.slot+(i-1)*4,r) end
		end
		if clay then
			for _,p in clay.pots do ceramic(r,p,alpha) end
			for _,p in clay.fragments do ceramic(r,p,alpha) end
		end
		total+=update(r)
	end
	self.written=total
end
return Shadow
