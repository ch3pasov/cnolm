-- Directional shadows from the actual lid and base. Compute their convex
-- silhouette in the light plane, then clip the receiving triangles in 3D.
-- This follows banked surfaces and leaves gaps clear on narrow platforms.
local R=if game then nil else require("@lune/roblox")
local Vector=Vector3 or R.Vector3
local V=Vector.new
local Contact=if game then require(script.Parent.Contact) else require("./Contact")
local Cast={}
Cast.__index=Cast
local min,max,abs=math.min,math.max,math.abs
local dot=Vector.zero.Dot

-- The 24 extreme vertices of Coffin_PLAYER/coffinBasic in local Roblox
-- coordinates. Include the lip, bottom and the small upper bevel.
local points={}
local function band(y,a,b,c,h,k)
	for _,s in {-1,1} do
		table.insert(points,V(a*s,y,-h))
		table.insert(points,V(b*s,y,-k))
		table.insert(points,V(c*s,y,h))
	end
end
band(-.14730,.24452,.48747,.24452,.96721,.43179)
band(.14307,.24532,.48907,.24532,.98724,.44073)
band(.17015,.24532,.48907,.24532,.98724,.44073)
band(.19492,.20476,.42427,.19258,.92474,.43258)
Cast.points=points
local function byX(a,b) return a.X<b.X or (a.X==b.X and a.Y<b.Y) end
local function extend(contour,n,p,base)
	while n>base do
		local b=contour[n]
		local a=contour[n-1]
		if (b.X-a.X)*(p.Y-a.Y)-(b.Y-a.Y)*(p.X-a.X)>1e-7 then break end
		n-=1
	end
	contour[n+1]=p
	return n+1
end
function Cast:outline(cf)
	local map=self.field
	local p,h,normals,offset=self.order,self.hull,self.normals,self.offset
	local u,v=cf:VectorToObjectSpace(map.u),cf:VectorToObjectSpace(map.v)
	for i,q in points do p[i]=V(dot(u,q),dot(v,q),0) end
	table.sort(p,byX)
	local n=0
	for _,q in p do n=extend(h,n,q,1) end
	local base=n
	for i=#p-1,1,-1 do n=extend(h,n,p[i],base) end
	n-=1
	local last=h[n]
	for i=1,n do
		local q=h[i]
		local x,y=last.Y-q.Y,q.X-last.X
		local norm=(x*x+y*y)^-.5
		normals[i]=(map.u*x+map.v*y)*norm
		offset[i]=-(q.X*x+q.Y*y)*norm
		last=q
	end
	self.count=n
	return h,n
end

function Cast.new(field)
	return setmetatable({field=field,order={},hull={},normals={},offset={},faces={},src={},dst={}},Cast)
end
-- Keep a pair of buffers across the clipping planes. No allocating a
-- second set of polygons for every penumbra pass.
local function clip(src,dst,count,normal,s)
	local a=src[count]
	local x=dot(a,normal)+s
	local size=0
	for j=1,count do
		local b=src[j]
		local y=dot(b,normal)+s
		if (x>=0)~=(y>=0) then
			size+=1
			dst[size]=a+(b-a)*(x/(x-y))
		end
		if y>=0 then size+=1 dst[size]=b end
		a,x=b,y
	end
	return size
end
function Cast:clip(a,b,c,edge)
	local src,dst=self.src,self.dst
	src[1],src[2],src[3]=a,b,c
	local count=3
	for i=1,self.count do
		count=clip(src,dst,count,self.normals[i],self.offset[i]+edge)
		if count<3 then return src,0 end
		src,dst=dst,src
	end
	return src,count
end
-- Integrate a soft edge across several parallel offsets. A single
-- silhouette is sufficient on the far side of a split view.
local samples={[1]={0,1},[2]={1,.4,-1,.6},[4]={1.43,.16,.4,.32,-.55,.34,-1.52,.18}}
function Cast:project(road,cf,emit,quality)
	local center,sun=cf.Position,self.field.sun
	local faces=self.faces
	local kernel=samples[quality or 2]
	table.clear(faces)
	Contact.beam(road,center,sun*-13,faces)
	if #faces==0 then return end
	self:outline(cf)
	for _,g in faces do
		local incidence=dot(sun,g.n)
		if incidence<.085 then continue end
		local a,b,c=g.a-center,g.c-center,g.b-center
		local t=-dot(a,g.n)/incidence
		if t<-.05 or t>14 then continue end
		-- Bound the patch before doing any clipping. Each projected
		-- triangle is an exact receiver, even across a strip seam.
		local rad=-1.12
		if dot(a:Cross(b),sun)<rad*(b-a).Magnitude or
			dot(b:Cross(c),sun)<rad*(c-b).Magnitude or
			dot(c:Cross(a),sun)<rad*(a-c).Magnitude then continue end
		local soft=min(.12,.029+.008*t)
		local origin=center+g.n*.013
		for j=1,#kernel,2 do
			local poly,size=self:clip(a,b,c,soft*kernel[j])
			if size<3 then break end
			emit(poly,size,origin,incidence,t,kernel[j+1])
		end
	end
end
return Cast
