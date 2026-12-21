-- Initial orientation is applied at the start of the ray. Project
-- the origin onto a simplex in the difference of triangle and hull.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local Sweep={}
-- Ray fractions use the same precision as the two transforms. This
-- matters when two neighbouring triangles meet the same edge.
local epsilon=.0015
local tmp=buffer.create(4)
local function round(x)
	buffer.writef32(tmp,0,x)
	return buffer.readf32(tmp,0)
end
local zero=V()
local dot,cross=zero.Dot,zero.Cross
local function segment(a,b)
	local v=b-a
	local d=dot(v,v)
	local n=-dot(a,v)
	if d<=1.1920929e-7 then return a,a end
	return a+v*math.clamp(n/d,0,1),a,b
end
local function triangle(a,b,c)
	local ab,ac=b-a,c-a
	local n=cross(ab,ac)
	local length=dot(n,n)
	if length<1.1920929e-7 then return segment(a,b) end
	local e,f,g=dot(n,cross(a,b)),dot(n,cross(c,a)),dot(n,cross(b,c))
	if e>=0 and f>=0 and g>=0 then return n*(dot(a,n)/length),a,b,c end
	local da,db=-dot(ab,a),-dot(ac,a)
	if da<=0 and db<=0 then return a,a end
	local dc,dd=-dot(ab,b),-dot(ac,b)
	if dc>=0 and dd<=dc then return b,b end
	if e<=0 and da>=0 and dc<=0 then return segment(a,b) end
	local de,df=-dot(ab,c),-dot(ac,c)
	if df>=0 and de<=df then return c,c end
	if f<=0 and db>=0 and df<=0 then return segment(a,c) end
	if g<=0 and dd>=dc and de>=df then return segment(b,c) end
	return segment(a,b)
end
local function tetra(a,b,c,d)
	local n=cross(b-a,c-a)
	local area=dot(n,n)
	local height=dot(d-a,n)
	if height*height<1e-8*area then return triangle(a,b,c) end
	local best,x,y,z
	local function side(i,j,k,l)
		local u=cross(j-i,k-i)
		local h=dot(u,i)
		if h*dot(u,l-i)<0 then return end
		local p,q,r,s=triangle(i,j,k)
		if not best or dot(p,p)<dot(best,best) then best,x,y,z=p,q,r,s end
	end
	side(a,b,c,d)
	side(a,c,d,b)
	side(a,d,b,c)
	side(b,d,c,a)
	return best or zero,x,y,z
end
local function extreme(u,v,w,n)
	local x,y,z=dot(u,n),dot(v,n),dot(w,n)
	local corner=if x>y and x>z then u elseif y>z then v else w
	local best,index=math.huge,1
	local j=if n.Y<0 then 2 else 1
	for i=1,6 do
		local p=dot(n,Hull.rim[i])
		if p<best then index,best=i,p end
	end
	return corner-Hull.vertices[index*2+j-2]
end
local function cast(pose,delta,a,b,c)
	local p=pose.Position-delta
	local u,v,w=pose:VectorToObjectSpace(a-p),pose:VectorToObjectSpace(b-p),pose:VectorToObjectSpace(c-p)
	local travel=pose:VectorToObjectSpace(delta)
	local start=pose:VectorToObjectSpace(p)
	local x=extreme(u,v,w,if dot(start,start)>1e-7 then start else V(1,0,0))
	local y,z
	local vector=-x
	local distance=dot(vector,vector)
	local t=0
	for _=1,32 do
		if distance<=epsilon*epsilon then break end
		local n=vector.Unit
		local corner=extreme(u,v,w,n)
		local point=corner-travel*t
		local gap=-dot(point,n)
		if gap>0 then
			local rate=-dot(n,travel)
			if rate<=0 then return end
			local old=t
			t=round(t+round(gap/rate))
			if t>=1 then return end
			local shift=travel*t-travel*old
			x-=shift
			if y then y-=shift end
			if z then z-=shift end
			point=corner-travel*t
			distance=math.huge
		end
		local q
		if z then q,x,y,z=tetra(x,y,z,point)
		elseif y then q,x,y,z=triangle(x,y,point)
		else q,x,y=segment(x,point) end
		vector=-q
		local current=dot(q,q)
		if current>=distance then break end
		distance=current
	end
	return t
end
-- One continuous step in this build uses the last translation and
-- the integrated orientation. The ray selects the struck triangle.
-- The PC player then removes speed along its face normal, even when
-- it was an edge pair that first touched.
local threshold=.1125
Sweep.limit=threshold
function Sweep.pick(target,delta,a,b,c,n,best,rank,solid)
	local along=-dot(delta,n)
	if along<threshold then return best end
	local f=cast(target,delta,a,b,c)
	if not f or f>=1 then return best end
	if best and (f>best.time or f==best.time and rank>=best.priority) then return best end
	return {time=f,n=n,priority=rank,along=along,solid=solid,a=a,b=b,c=c}
end
function Sweep.resolve(hit,v,w,advance,turn)
	local n=hit.n
	local slide=v-n*math.min(0,dot(v,n))
	local t=hit.time
	-- Treat the first 1/80 of the step (~0.2 ms at 60 Hz) as an
	-- initial overlap. This approximates the native stopping tolerance
	-- at grazing incidence. See the angled plane trials in tests/sweep.
	if t<1/80 then
		return slide,w,slide*(.15*threshold/hit.along),w*(.15*threshold/hit.along),hit
	end
	return slide,w,advance*t,turn*t,hit
end
return Sweep
