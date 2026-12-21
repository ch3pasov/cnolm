-- The actual three planes of vapeEnvironment/pCube5. Only the mask
-- is shared. Each camera has its own screen gradient, rim and specular.
local api=if game then nil else require("@lune/roblox")
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local V=(Vector3 or api.Vector3).new
local T=(Vector2 or api.Vector2).new
local one=V(1,1,1)
local read,write=buffer.readu8,buffer.writeu32
local min,max,clamp=math.min,math.max,math.clamp
local Counter={}
Counter.__index=Counter
local function vec(v) return V(v[1],v[2],v[3]) end

function Counter.receivers(bank,ray)
	local env=bank.index.Lounge.lighting
	local r=setmetatable({ray=ray,material=Light.material(env.counter),surfaces={}},Counter)
	assert(env.counter[10]==0)
	for name,row in env.panels do
		local q=bank.index[name]
		local w,h=q.w,q.h
		local p={name=name,anchor=vec(row[1]),normal=vec(row[2]),dx=row[3],dz=row[4],w=w,h=h,
			top=name=="CounterTop"}
		local key=name.."Cover"
		if bank.index[key] then
			p.fixed=bank.media:buffer(key)
			assert(buffer.len(p.fixed)==w*h)
			p.mask=buffer.create(w*h)
			p.lo,p.hi=table.create(h,w),table.create(h,-1)
		end
		r.surfaces[name]=p
	end
	return r
end

-- Clip a crossing face to the lit half space. The sole of a shoe
-- beneath the counter must never project across its upper face.
local function clip(r,triangle,x,y,d,a,b,c)
	local x1,y1,u=x[a],y[a],d[a]
	local x2,y2,v=x[b],y[b],d[b]
	local x3,y3,w=x[c],y[c],d[c]
	if u>0 and v>0 and w>0 then
		triangle(r,x1,y1,x2,y2,x3,y3)
		return
	end
	if u<=0 and v<=0 and w<=0 then return end
	-- Rotate so only the first vertex is on a different side.
	if (u>0)==(v>0) then
		x1,x3,y1,y3,u,w=x3,x1,y3,y1,w,u
	elseif (u>0)==(w>0) then
		x1,x2,y1,y2,u,v=x2,x1,y2,y1,v,u
	end
	local ab,ac=u/(u-v),u/(u-w)
	local ax,ay=x1+(x2-x1)*ab,y1+(y2-y1)*ab
	local bx,by=x1+(x3-x1)*ac,y1+(y3-y1)*ac
	if u>0 then
		triangle(r,x1,y1,ax,ay,bx,by)
	else
		triangle(r,x2,y2,ax,ay,bx,by)
		triangle(r,x2,y2,x3,y3,bx,by)
	end
end

function Counter:cast(casters,triangle,tick)
	self.tick=tick
	local ray=self.ray
	for _,r in self.surfaces do
		if not r.mask then continue end
		buffer.fill(r.mask,0,0)
		local origin=r.anchor
		local h=origin.Y
		for _,m in casters do
			if not m.active then continue end
			if r.top and (m.x1+ray.X*h<origin.X or m.x0+ray.X*h>origin.X+r.dx*r.w) then continue end
			local x,y,z=m.mapX,m.mapY,m.distance
			if not x then x,y,z={},{},{} m.mapX,m.mapY,m.distance=x,y,z end
			local front=false
			for i,p in m.points do
				local height=if r.top then h else (origin.X-p.X)/ray.X
				x[i]=if r.top then (p.X+ray.X*height-origin.X)/r.dx else (height-h)/r.dx
				y[i]=(origin.Z-p.Z-ray.Z*height)/r.dz
				z[i]=m.height[i]-height
				if z[i]>0 then front=true end
			end
			if front then
				local f=m.faces
				for i=1,#f,3 do
					local a,b,c=f[i],f[i+1],f[i+2]
					if z[a]>0 or z[b]>0 or z[c]>0 then clip(r,triangle,x,y,z,a,b,c) end
				end
			end
		end
	end
end

function Counter:attach(pass,media,part)
	local r=self.surfaces[part.Name]
	if not r then return end
	local image=media:load(pass.prefix..r.name,r.w,r.h)
	if game then part.TextureContent=Content.fromObject(image) end
	local target={r=r,image=image,bytes=buffer.create(4*r.w*r.h),dimensions=T(r.w,r.h),lit={},dark={},nodes={}}
	if r.mask then target.lastMask=buffer.create(r.w*r.h) end
	if not pass.faces then pass.faces={} end
	table.insert(pass.faces,target)
end

-- _Ramp is unassigned here, hence the white sample even under the key
-- light. The additive lamps do not receive directional shadows.
local proj=.5/math.tan(math.rad(25))
function Counter:sample(pass,p,n,eye,rays)
	local v=(eye.Position-p).Unit
	local g=clamp(.5-proj*v:Dot(eye.UpVector)/max(.001,-v:Dot(eye.LookVector)),0,1)
	local mat=self.material
	local tone=mat.lo+mat.slope*g+one*(mat.rim*Light.rim(n:Dot(v)))
	local fill=if rays then pass:fixedFill(rays,v,mat,n) else pass:fill(p,v,self,n)
	local base=tone+fill
	local full=base+Light.standard(pass.light,mat,n,v,pass.sun,1)*(1-mat.effect)
	local dark=base+Light.standard(pass.light,mat,n,v,pass.sun,0)*(1-mat.effect)
	if pass.channels then
		full=V(pass.channels(full.X,full.Y,full.Z,pass.signalQ))
		dark=V(pass.channels(dark.X,dark.Y,dark.Z,pass.signalQ))
	end
	return full*255,dark*255
end

-- Interpolate radiance on a coarse regular grid, then apply the full
-- resolution moving silhouette. No objects are created while the eye moves.
local function rgba(c)
	return 4278190080+math.round(min(255,c.X))+256*math.round(min(255,c.Y))+65536*math.round(min(255,c.Z))
end
-- Intersect the receiver's long axis with each plane of the camera.
-- Keep a cell of overlap for filtering. A newly visible row is refreshed
-- even when the camera has moved less than the lighting threshold.
local function plane(lo,hi,d,slope)
	if slope>1e-8 then lo=max(lo,-d/slope)
	elseif slope< -1e-8 then hi=min(hi,-d/slope)
	elseif d<0 then return 1,0 end
	return lo,hi
end
function Counter.span(r,eye,width)
	if not width then return 0,r.h end
	local a=eye:PointToObjectSpace(r.anchor)
	local b=eye:PointToObjectSpace(r.anchor+(if r.top then V(r.dx*r.w,0,0) else V(0,r.dx*r.w,0)))
	local u=eye:VectorToObjectSpace(V(0,0,-r.dz))
	local lo,hi=plane(0,r.h,max(-a.Z,-b.Z),-u.Z)
	local k=.5/proj
	lo,hi=plane(lo,hi,max(a.X-width*a.Z,b.X-width*b.Z),u.X-width*u.Z)
	lo,hi=plane(lo,hi,max(-a.X-width*a.Z,-b.X-width*b.Z),-u.X-width*u.Z)
	lo,hi=plane(lo,hi,max(a.Y-k*a.Z,b.Y-k*b.Z),u.Y-k*u.Z)
	lo,hi=plane(lo,hi,max(-a.Y-k*a.Z,-b.Y-k*b.Z),-u.Y-k*u.Z)
	if lo>hi then return 0,0 end
	local stride=if r.top then 8 else 4
	return max(0,math.floor(lo/stride-1)*stride),min(r.h,math.ceil(hi/stride+1)*stride)
end

local function refresh(self,pass,s,eye)
	local r=s.r
	local w,lit,dark=r.w,s.lit,s.dark
	local grid=if r.top then 8 else 4
	local anchor=r.anchor
	local i=s.first/grid*(w/grid+1)
	for y=s.first,s.limit,grid do
		for x=0,w,grid do
			i+=1
			local node=s.nodes[i]
			if not node then
				local p=anchor+(if r.top then V(r.dx*x,0,-r.dz*y) else V(0,r.dx*x,-r.dz*y))
				node={p,pass:fixedLamps(p,r.normal)}
				s.nodes[i]=node
			end
			lit[i],dark[i]=self:sample(pass,node[1],r.normal,eye,node[2])
		end
	end
end
local function maskChanged(s,w,y)
	local mask,old=s.r.mask,s.lastMask
	for j=y*w,y*w+w-4,4 do
		if buffer.readu32(mask,j)~=buffer.readu32(old,j) then return true end
	end
	return false
end
local function paint(s,all)
	local r=s.r
	local w,lit,dark=r.w,s.lit,s.dark
	local bytes,mask,cover=s.bytes,r.mask,r.fixed
	local grid=if r.top then 8 else 4
	local across=w/grid+1
	local dirty=false
	for y=s.first,s.limit-1 do
		if not all and not maskChanged(s,w,y) then continue end
		dirty=true
		local i=1+math.floor(y/grid)*across
		local f=(.5+y%grid)/grid
		local j=y*w
		local bright=lit[i]:Lerp(lit[i+across],f)
		local shade=dark[i]:Lerp(dark[i+across],f)
		for x=0,w-1,grid do
			i+=1
			local a=lit[i]:Lerp(lit[i+across],f)
			local b=dark[i]:Lerp(dark[i+across],f)
			local du,dv=(a-bright)/grid,(b-shade)/grid
			local left,right=bright+du*.5,shade+dv*.5
			for k=j,j+grid-1 do
				if mask and read(mask,k)~=0 then
					write(bytes,k*4,rgba(right))
				else
					local t=if cover then read(cover,k) else 0
					write(bytes,k*4,rgba(if t==0 then left else left:Lerp(right,t/255)))
				end
				left+=du
				right+=dv
			end
			j+=grid
			bright,shade=a,b
		end
	end
	if dirty then
		if mask then buffer.copy(s.lastMask,0,mask) end
		s.image:WritePixelsBuffer(T(),s.dimensions,bytes)
	end
end

function Counter:update(pass,eye)
	local last=pass.counterEye
	local refreshAll=not last or (last.Position-eye.Position).Magnitude>.009
		or last.UpVector:Dot(eye.UpVector)<.99999 or last.LookVector:Dot(eye.LookVector)<.99999
	if refreshAll then pass.counterEye=eye end
	for _,s in pass.faces do
		local r=s.r
		local facing=r.normal:Dot(eye.Position-r.anchor)>0
		if not facing then s.valid=false continue end
		local first,limit=Counter.span(r,eye,pass.width)
		if limit<=first then s.valid=false continue end
		local all=refreshAll or not s.valid or first~=s.first or limit~=s.limit
		if all then
			s.first,s.limit=first,limit
			refresh(self,pass,s,eye)
			s.valid=true
		elseif not r.mask or s.tick==self.tick then continue end
		paint(s,all)
		s.tick=self.tick
	end
end
return Counter
