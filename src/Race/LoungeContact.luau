-- Contact island used by avatars and fractured ceramics. All coordinates
-- are in the same lounge frame. Normals point from body B towards body A.
local api=if game then nil else require("@lune/roblox")
local Solver=if game then require(script.Parent.Breakup) else require("./Breakup")
local V=(Vector3 or api.Vector3).new
local abs,max,min,clamp=math.abs,math.max,math.min,math.clamp
local extra=.02
local Contact={}

function Contact.ground(r,c,room)
	if c.inv>0 then
		room:touch(r,c)
		Contact.pair(r,c,room.guard)
	end
end

-- Solve in the first shape's frame. Aligning the capsule endpoints in
-- world space first loses the small separations between adjacent limbs.
local floatStore=buffer.create(4)
local function single(x)
	buffer.writef32(floatStore,0,x)
	return buffer.readf32(floatStore,0)
end
local function place(r,a,b,u,v,radius,separation)
	local d=u-v
	local length=d.Magnitude
	local depth=a.def.radius+b.def.radius-(separation or length)
	if depth<=-extra or (radius and length<=.001) then return false end
	local n=if length>=.001 then d/length elseif a.arm.Magnitude>1e-6 then -a.arm.Unit else V(1,0,0)
	local point=a.center+(u-n*(radius or a.def.radius))
	Solver.add(r,a,b,point-a.center,point-b.center,n,depth)
	return true
end

local function sphere(r,a,b)
	-- The sphere centre is transformed relative to the capsule.
	local center=a.center-b.center
	local edge=-2*b.arm
	local t=if edge:Dot(edge)>0 then clamp((center-b.arm):Dot(edge)/edge:Dot(edge),0,1) else 0
	local d=center-(b.arm+edge*t)
	local h=d.Magnitude
	local depth=a.def.radius+b.def.radius-h
	if depth<=-extra then return end
	local normal=if h>0 then d/h else V(1,0,0)
	local point=(center+b.center)-normal*a.def.radius
	Solver.add(r,a,b,point-a.center,point-b.center,normal,depth)
end

local function capsules(r,a,b)
	local ax,by=a.arm,b.arm
	if ax:Dot(ax)<1e-12 then return sphere(r,a,b) end
	if by:Dot(by)<1e-12 then return sphere(r,b,a) end
	local offset=b.center-a.center
	local u,v=ax,by+offset
	local x,y=-2*ax,(offset-by)-v
	local len,span=x.Magnitude,y.Magnitude
	if len<=0 or span<=0 then return end
	local right,up=x/len,y/span
	local c=u+x*.5-(v+y*.5)
	local lateral,longitudinal=c:Dot(right),c:Dot(up)
	local m=right:Dot(up)
	local half,size=len*.5,span*.5
	if abs(m)>.9998 then
		local found=false
		for i=0,1 do
			local bPoint=v+y*i
			local s=(bPoint-u):Dot(right)
			if s>=-.001*len and s<=1.001*len and place(r,a,b,u+right*s,bPoint,b.def.radius) then found=true end
		end
		for i=0,1 do
			local aPoint=u+x*i
			local t=(aPoint-v):Dot(up)
			if t>=-.001*span and t<=1.001*span and place(r,a,b,aPoint,v+up*t,a.def.radius) then found=true end
		end
		if found then return end
	end
	local det=abs(1-single(m*m))
	local s,t
	if det<1e-6 then
		local sign=if m<0 then -1 else 1
		local d=clamp(-.5*(lateral+sign*longitudinal),-half-size,half+size)
		s=d*half/(half+size)
		t=-sign*d*size/(half+size)
	else
		s=clamp((m*longitudinal-lateral)/det,-half,half)
		t=clamp(longitudinal+m*s,-size,size)
		s=clamp(m*t-lateral,-half,half)
	end
	-- The minimum squared distance supplies the depth. The contact
	-- normal is estimated separately from interpolated witnesses.
	s,t=single(s),single(t)
	local minimum=math.max(0, c:Dot(c)+s*(s+2*lateral)+t*(t-2*longitudinal)-2*m*s*t)
	place(r,a,b,u+x*((s+half)/len),v+y*((t+size)/span),nil,math.sqrt(single(minimum)))
end

function Contact.pair(r,a,b)
	local x,y=a.def,b.def
	local d=a.center-b.center
	local bound=x.reach+y.reach
	if d:Dot(d)>bound*bound or (a.inv==0 and b.inv==0) then return end
	if x.box then
		Solver.bodyContact(r,Solver.boxProxy(a,x,a.center),b,y,b.center)
	elseif y.box then
		Solver.bodyContact(r,Solver.boxProxy(b,y,b.center),a,x,a.center)
	else capsules(r,a,b) end
end
function Contact.self(r,rig)
	local parts=rig.bodies
	for i=2,#parts do
		local a=parts[i]
		for j=1,i-1 do
			if a.def.parent~=j then Contact.pair(r,a,parts[j]) end
		end
	end
end
function Contact.between(r,rig,other)
	if (rig.hip-other.hip).Magnitude>4 then return end
	for _,a in rig.bodies do
		for _,b in other.bodies do Contact.pair(r,a,b) end
	end
end
function Contact.begin(dt,world)
	local r=world or {pieces={},hits={}}
	r.rate=1/dt
	table.clear(r.hits)
	return r
end
function Contact.prepare(r)
	for _,patch in r.hits do Solver.friction(r,patch) end
end
-- Build conflict-free batches from the joint rows and collision pairs.
-- Parallel contacts on different bodies share a batch. A collision can
-- therefore act before a distant joint, but never between its rows.
local function batch(a,b)
	local used=bit32.bor(a.mask,b.mask)
	if used==0xffffffff then
		local i=math.max(a.tail or 32,b.tail or 32)+1
		a.tail,b.tail=i,i
		return i
	end
	local j=bit32.countrz(bit32.bnot(used))
	local bit=bit32.lshift(1,j)
	a.mask,b.mask=bit32.bor(a.mask,bit),bit32.bor(b.mask,bit)
	return j+1
end
local function schedule(r,rigs)
	local pages=r.pages or {}
	r.pages=pages
	local count=0
	local function page(i)
		while count<i do
			count+=1
			local p=pages[count]
			if p then
				p.n=0
			else
				pages[count]={rows={},n=0,hits={},pieces={}}
			end
		end
		return pages[i]
	end
	for _,c in r.pieces do c.mask,c.tail=0,nil end
	for _,rig in rigs do
		for _,c in rig.bodies do c.mask,c.tail=0,nil end
		local i=1
		while i<=(rig.n or 0) do
			local q=rig.rows[i]
			local p=page(batch(q.a,q.c))
			local j=i+1
			while j<=rig.n and rig.rows[j].c==q.c do j+=1 end
			table.move(rig.rows,i,j-1,p.n+1,p.rows)
			p.n+=j-i
			i=j
		end
	end
	for i=#r.hits,1,-1 do
		local h=r.hits[i]
		if h.a.inv~=0 and h.b.inv~=0 then
			local p=page(batch(h.a,h.b))
			p.hits[#p.hits+1]=h
		end
	end
	-- A static or kinematic object never receives an impulse. Its pairs
	-- come last and do not require exclusive access to the wall.
	local fixed=page(count+1)
	for _,h in r.hits do
		if h.a.inv==0 or h.b.inv==0 then fixed.hits[#fixed.hits+1]=h end
	end
	fixed.pieces=r.pieces
	return pages,count
end
local Joint=if game then require(script.Parent.Ragdoll) else require("./Ragdoll")
local empty={}
function Contact.solve(r,rigs,dt)
	Contact.prepare(r)
	local grouped=false
	for _,h in r.hits do
		if h.b.inv~=0 and h.a.inv~=0 then grouped=true break end
	end
	if grouped then
		local pages,count=schedule(r,rigs)
		for pass=1,7 do
			for i=1,count do
				local p=pages[i]
				if p.n>0 then Joint.linkPass(p,pass<7) end
				if #p.hits>0 or i==count then Solver.pass(p,pass) end
			end
			if pass==6 then for _,rig in rigs do rig:predict() end end
		end
		pages[count].pieces=empty
		for i=1,count do
			local p=pages[i]
			table.clear(p.rows)
			table.clear(p.hits)
		end
	else
		for pass=1,7 do
			for _,rig in rigs do rig:pass(pass) end
			Solver.pass(r,pass)
			if pass==6 then for _,rig in rigs do rig:predict() end end
		end
	end
	for _,rig in rigs do rig:finish(dt) end
end
return Contact
