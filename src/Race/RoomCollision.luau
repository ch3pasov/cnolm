-- Original active MeshColliders in the local axes of MiniVapeLounge.
-- Read only the triangles within reach of a moving body. One grid and
-- one set of lazy decoded faces are shared by both controllers.
local api=if game then nil else require("@lune/roblox")
local Solver=if game then require(script.Parent.Breakup) else require("./Breakup")
local V=(Vector3 or api.Vector3).new
local Y,O=V(0,1,0),V()
local floor,abs,min,max=math.floor,math.abs,math.min,math.max
local dot,cross=O.Dot,O.Cross
local f32,u16,u32=buffer.readf32,buffer.readu16,buffer.readu32
local Room={}
Room.__index=Room
local function vector(b,k)
	return V(f32(b,k),f32(b,k+4),f32(b,k+8))
end
function Room.new(b,bar)
	local start=24+1025*4
	local faces=start+12*u16(b,20)
	local base=faces+8*u16(b,22)
	local radius,span=f32(b,12),f32(b,16)
	local guard={center=vector(b,0),arm=Y*span,def={radius=radius,reach=radius+span},
		inv=0,x=O,y=O,z=O,v=O,w=O}
	return setmetatable({data=b,start=start,faces=faces,base=base,guard=guard,
		bar=bar,bias=if bar then 16 else 0,decoded={},bins={},picked={},tested={}},Room)
end
local function triangle(self,index)
	local b,at=self.data,self.faces+8*index
	local a=vector(b,self.start+12*u16(b,at))
	local c=vector(b,self.start+12*u16(b,at+2))
	local e=vector(b,self.start+12*u16(b,at+4))
	local n=cross(c-a,e-a).Unit
	local t={a,c,e,a,n=n,flags=buffer.readu8(b,at+6),shape=buffer.readu8(b,at+7),
		low=a:Min(c):Min(e),high=a:Max(c):Max(e)}
	for j=1,3 do t[4+j]=cross(n,t[j+1]-t[j]).Unit end
	t.a,t.b,t.c,t.x,t.y,t.z=a,c,e,t[5],t[6],t[7]
	self.decoded[index]=t
	return t
end
local function open(self,index)
	local b,k=self.data,24+4*index
	local l,h=u32(b,k),u32(b,k+4)
	local bin=table.create(h-l)
	for j=l,h-1 do
		local id=u16(b,self.base+2*j)
		bin[j-l+1]=self.decoded[id] or triangle(self,id)
	end
	self.bins[index]=bin
	return bin
end
-- Do not push the player twice at a UV seam. Keep both ends of a
-- parallel contact. The interaction can then use two friction anchors.
local function save(list,c,t,point,n,depth)
	local limit=.000001
	for _,x in list do
		if x.id==t.shape and dot(n,x.n)>.9999 and (x.pos-point).Magnitude<=limit then
			if depth>x.d then x.pos,x.n,x.d=point,n,depth end
			return
		end
	end
	list[#list+1]={pos=point,n=n,d=depth,id=t.shape}
end
local function slab(t,point,delta,lo,hi)
	for i=1,3 do
		local side=dot(t[4+i],point-t[i])
		local speed=dot(t[4+i],delta)
		if abs(speed)<1e-7 then
			if side< -1e-6 then return 2,1 end
		elseif speed>0 then lo=max(lo,-side/speed)
		else hi=min(hi,-side/speed) end
	end
	return lo,hi
end
-- If the rounded end is almost on an edge the closest-point direction
-- is unstable. Select the least overlap of the active separating axes.
local function nearAxis(t,center,span,s,q)
	local best=abs(q)-s
	local normal=t.n
	for i=1,3 do
		if not bit32.btest(t.flags,2^(i-1)) then continue end
		local edge=t[i+1]-t[i]
		local n=cross(span,edge)
		if dot(n,n)<1e-12 then continue end
		n=n.Unit
		local d=dot(n,center-t[i])
		local e=dot(n,t[(i+1)%3+1]-t[i])
		local depth=min(max(0,e)-d,d-min(0,e))
		if depth<best then
			best=depth
			normal=if d-e/3<0 then -n else n
		end
	end
	return normal
end
-- Test crossed edges before the two caps. The 1 cm extension is
-- applied in metres even when an arm is bent against the sill.
local function rounded(list,c,t,center,span,ss,radius,bar)
	local n=t.n
	local s,q=dot(n,center-t[1]),dot(n,span)
	local reach=radius+.02
	if s< -1e-6 or s-abs(q)>reach then return end
	local lo,hi=slab(t,center,span,-1,1)
	local j=if q>=0 then lo else hi
	local nearest=if lo<=hi then max(0,s+j*q) else math.huge
	local best=min(reach,nearest)^2
	local point,axis,active
	if lo>hi or (abs(q)>.000001 and abs(j)<1) then
		for i=1,3 do
			local delta,pos=Solver.segment(center,span,ss,t[i],t[i+1])
			local d=dot(delta,delta)
			if d<best then
				best,point,axis=d,pos,delta
				active=bit32.btest(t.flags,2^(i-1))
			end
		end
	end
	if not axis and nearest>=reach then return end
	local scale=1
	-- The near-edge threshold is a squared distance in scene metres.
	local deep=bar and ss>1e-10 and not c.frozen and best<.001
	if deep then
		n=nearAxis(t,center,span,s,q)
		local facing=dot(t.n,n)
		if facing<1e-5 then return end
		scale=1/facing
	elseif active and best>1e-6 then
		n=axis/math.sqrt(best)
		if c.frozen then
			save(list,c,t,point,n,radius-math.sqrt(best))
			return
		end
		local facing=dot(t.n,n)
		if facing<1e-5 then return end
		scale=1/facing
	end
	local h=s*scale
	local v=q*scale
	local p=center-n*h
	local e=span-n*v
	if c.frozen then
		local gap=(s+lo*q)*scale
		if lo>hi then return end
		if gap<=reach then save(list,c,t,p+e*lo,n,radius-gap) end
		gap=(s+hi*q)*scale
		if (hi-lo)^2*ss>.000001 and gap<=reach then save(list,c,t,p+e*hi,n,radius-gap) end
		return
	end
	if ss>1e-10 then
		local sign=if deep then -1 elseif not bar and best<1e-6 then 0 else 1
		local limit=1+.01/math.sqrt(ss)
		local a,b=slab(t,p,e,-limit,limit)
		if a<=b then
			local gap=h+v*a
			if abs(a)<limit and gap<reach and gap*sign>=0 then save(list,c,t,p+a*e,n,radius-gap) end
			gap=h+v*b
			if abs(b)<limit and gap<reach and gap*sign>=0 then save(list,c,t,p+b*e,n,radius-gap) end
		end
	end
	for i=1,-1,-2 do
		local u=p+e*i
		local dist=h+v*i
		if dist>reach then continue end
		if dot(t[5],u-t[1])< -1e-6 or dot(t[6],u-t[2])< -1e-6 or dot(t[7],u-t[3])< -1e-6 then continue end
		save(list,c,t,u,n,radius-dist)
	end
end
-- A box and a convex fragment follow the same hull/triangle rule.
-- Clip the incident polygon even at internal edges. A triangle crossing
-- the middle of a tilted box may constrain it without touching a corner.
local function solid(r,b,t)
	local n=t.n
	local d=dot(b.center-t.a,n)
	if d<0 or d>b.body.reach+.02 then return end
	local s=b.center
	Solver.triangle(r,b,t,d,dot(s-t.a,t.x),dot(s-t.b,t.y),dot(s-t.c,t.z))
end
function Room:polygon(r,b)
	local center=b.center
	local x,z=floor(center.X)+16,floor(center.Z)+self.bias
	if x<0 or x>=32 or z<0 or z>=32 then return end
	local low,high=center+b.lo-V(.02,.02,.02),center+b.hi+V(.02,.02,.02)
	local x0,x1,z0,z1=x,x,z,z
	local seen
	if b.body.reach>.53 then
		x0,x1=max(0,floor(low.X+.5)+16),min(31,floor(high.X-.5)+16)
		z0,z1=max(0,floor(low.Z+.5)+self.bias),min(31,floor(high.Z-.5)+self.bias)
		x0,x1,z0,z1=min(x0,x),max(x1,x),min(z0,z),max(z1,z)
		if x0~=x1 or z0~=z1 then
			seen=self.tested
			table.clear(seen)
		end
	end
	for i=z0,z1 do
		for j=x0,x1 do
			local key=i*32+j
			for _,t in self.bins[key] or open(self,key) do
				local l,h=t.low,t.high
				if l.Y>high.Y or h.Y<low.Y or l.Z>high.Z or h.Z<low.Z or l.X>high.X or h.X<low.X then continue end
				if seen then
					if seen[t] then continue end
					seen[t]=true
				end
				solid(r,b,t)
			end
		end
	end
end
function Room:touch(r,c)
	local center,span=c.center,c.arm or O
	local x,z=floor(center.X)+16,floor(center.Z)+self.bias
	if x<0 or x>=32 or z<0 or z>=32 then return end
	local key=z*32+x
	local bin=self.bins[key] or open(self,key)
	local radius=c.def.radius
	local isBox=c.def.box
	local extent=if isBox then V(1,1,1)*c.def.reach else V(abs(span.X),abs(span.Y),abs(span.Z))+V(1,1,1)*(radius+.02)
	local box
	local low,high=center-extent,center+extent
	local hits=self.picked
	table.clear(hits)
	local ss=dot(span,span)
	for _,t in bin do
		local l,h=t.low,t.high
		if l.Y>high.Y or h.Y<low.Y or l.Z>high.Z or h.Z<low.Z or l.X>high.X or h.X<low.X then continue end
		if isBox then
			box=box or Solver.boxProxy(c,c.def,center)
			solid(r,box,t)
		else rounded(hits,c,t,center,span,ss,radius,self.bar) end
	end
	if box and c.bar then Solver.flushBox(r,box) end
	for _,x in hits do
		Solver.add(r,c,Solver.wall,x.pos-center,O,x.n,x.d)
	end
end
-- Selectors use narrow-phase overlap of the rounded controller and its
-- axis-aligned trigger. The capsule relative to the room is upright.
function Room.selector(markers,occupied,c)
	local a=c.center
	local r=c.def.radius
	for i,b in markers do
		if occupied[i] then continue end
		local x=max(0,abs(a.X-b[1])-b[4]*.5)
		local y=max(0,abs(a.Y-b[2])-b[5]*.5-c.arm.Y)
		local z=max(0,abs(a.Z-b[3])-b[6]*.5)
		if x*x+y*y+z*z<=r*r then return i end
	end
	return nil
end
-- GoToLevel and CoffinSelectorTrigger accept the main capsule and the
-- chosen avatar's ragdoll. The latter has rotated capsules and a box.
local X,Z=V(1,0,0),V(0,0,1)
local axes={X,Y,Z}
local function obb(delta,half,c)
	local a=c.rot*c.def.boxRotation
	local box=c.def.box
	local function separates(axis)
		local p=abs(dot(delta,axis))
		local h=abs(axis.X)*half.X+abs(axis.Y)*half.Y+abs(axis.Z)*half.Z
		local l=a:VectorToObjectSpace(axis)
		return p>h+abs(l.X)*box.X+abs(l.Y)*box.Y+abs(l.Z)*box.Z+1e-7
	end
	for _,e in axes do
		if separates(e) then return false end
		local u=a:VectorToWorldSpace(e)
		if separates(u) then return false end
		for _,v in axes do
			if separates(cross(v,u)) then return false end
		end
	end
	return true
end
function Room.inside(box,c)
	local d=c.center-V(box[1],box[2],box[3])
	local r=c.def.reach
	local half=V(box[4],box[5],box[6])*.5
	if abs(d.X)>half.X+r or abs(d.Y)>half.Y+r or abs(d.Z)>half.Z+r then return false end
	if c.def.box then return obb(d,half,c) end
	local span=c.arm
	local rad=c.def.radius
	local x=max(0,abs(d.X)-abs(span.X)-half.X)
	local y=max(0,abs(d.Y)-abs(span.Y)-half.Y)
	local z=max(0,abs(d.Z)-abs(span.Z)-half.Z)
	if x*x+y*y+z*z>rad*rad then return false end
	if span.X==0 and span.Z==0 then return true end
	-- The squared distance from a point on the segment to a box is
	-- convex. Its directional derivative is monotone, even at edges.
	local l,h=-1,1
	for _=1,15 do
		local u=(l+h)*.5
		local p=d+span*u
		local gap=p-p:Max(-half):Min(half)
		if dot(gap,gap)<=rad*rad then return true end
		if dot(gap,span)>0 then h=u else l=u end
	end
	local p=d+span*math.round((l+h)*.5)
	local gap=p-p:Max(-half):Min(half)
	return dot(gap,gap)<=rad*rad
end
return Room
