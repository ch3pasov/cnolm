-- Convex cooking for a newly broken piece. Weld only in the collision
-- representation. Keep the exported geometry, normals and UV seams intact.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local abs,max=math.abs,math.max
local dot,cross=V().Dot,V().Cross
local zero=V()
local Hull={}

-- Choose off-axis supports so that opposing points on large flat
-- sides do not depend on the order of triangles in the render mesh.
local basis={V(1,.02,-.01), V(-.02,1,.01), V(.01,.02,-1)}
local directions={}
for i=0,71 do
	local angle=math.rad(5*i)
	directions[i]={math.cos(angle),math.sin(angle)}
end

-- Reject nearly flat input vertices unless a small rotation of the
-- support direction still resolves the same corner. Cache accepted
-- vertices and test only rivals that can overtake the current extreme.
local function corner(pts,idx,n,omit,cloud)
	local u=if abs(n.Z)<abs(n.Y) then V(n.Y,-n.X,0) else V(-n.Z,0,n.X)
	u=u.Unit
	local v=cross(n,u)
	local a=pts[idx]
	local limit=dot(a,n)-cloud.radius
	local dx,dy,dz=n.X,n.Y,n.Z
	local xs,ys,zs=cloud.x,cloud.y,cloud.z
	local bounds={}
	for j,b in pts do
		if idx==j or xs[j]*dx+ys[j]*dy+zs[j]*dz<limit or omit[j] then continue end
		local r=a-b
		local h=dot(r,n)
		if h*h<.000625*dot(r,r) then
			bounds[#bounds+1]={dot(v,r),dot(u,r),40*h}
		end
	end
	if #bounds<2 then return true end
	local function wins(i)
		local z=directions[i%72]
		for _,q in bounds do
			if q[1]*z[1]+q[2]*z[2]+q[3]<0 then return false end
		end
		return true
	end
	for i=0,63,9 do
		if wins(i) and (wins(i+1) or wins(i+71)) then return true end
	end
	local prev=false
	for i=0,72 do
		local win=wins(i)
		if win and prev then return true end
		prev=win
	end
	return false
end

local function peak(pts,n,accepted,minimum)
	local omit={}
	local dx,dy,dz=n.X,n.Y,n.Z
	local xs,ys,zs=accepted.x,accepted.y,accepted.z
	while true do
		local ix,height=nil,-math.huge
		for j=1,#pts do
			local h=xs[j]*dx+ys[j]*dy+zs[j]*dz
			if h>height-1e-6 and not omit[j] then
				-- Resolve ties at the same precision as the plane equation.
				h=dot(n,pts[j])
				if h>height then ix,height=j,h end
			end
		end
		if not ix or minimum and height<=minimum or accepted[ix] then return ix,height end
		if corner(pts,ix,n.Unit,omit,accepted) then
			accepted[ix]=true
			return ix,height
		end
		omit[ix]=true
	end
end

local function tetra(pts,size,accepted)
	local i=if size.Z>max(size.X,size.Y) then 3 elseif size.Y>size.X then 2 else 1
	local a=peak(pts,basis[i],accepted)
	local b=peak(pts,-basis[i],accepted)
	if a==b then return end
	local axis=pts[a]-pts[b]
	local u,v=cross(axis,basis[i%3+1]),cross(axis,basis[(i+1)%3+1])
	local dir=if dot(u,u)>dot(v,v) then u else v
	local c=peak(pts,dir,accepted)
	if c==a or c==b then c=peak(pts,-dir,accepted) end
	dir=cross(axis,pts[c]-pts[a])
	if dot(dir,dir)<1e-15 then return end
	dir=dir.Unit
	local d,h=peak(pts,dir,accepted)
	local ref=dot(dir,pts[a])
	if h-ref<1e-6 then
		d,h=peak(pts,-dir,accepted)
		if h+ref<1e-6 then return end
	end
	return a,b,c,d
end

-- Fall back on a well-separated tetrahedron if the off-axis supports
-- collapse on a paper-thin bevel.
local function longest(pts)
	local a,b=1,1
	for i,p in pts do
		if p.Z<pts[a].Z then a=i end
		if p.Z>pts[b].Z then b=i end
	end
	local c,d
	local start=pts[a]
	local e=pts[b]-start
	local best=1e-15
	for i,p in pts do
		local q=cross(p-start,e)
		local l=dot(q,q)
		if l>best then best,c=l,i end
	end
	if not c then return end
	local n=cross(e,pts[c]-start).Unit
	best=.00001
	for i,p in pts do
		local l=abs(dot(p-start,n))
		if l>best then best,d=l,i end
	end
	if d then return a,b,c,d end
end

local function surface(pts,size)
	local x,y,z=table.create(#pts),table.create(#pts),table.create(#pts)
	for i,v in pts do x[i],y[i],z[i]=v.X,v.Y,v.Z end
	local accepted={x=x,y=y,z=z,radius=size.Magnitude*.0251}
	local a,b,c,d=tetra(pts,size,accepted)
	if not a then a,b,c,d=longest(pts) end
	if not a then return end
	local origin=(pts[a]+pts[b]+pts[c]+pts[d])*.25
	local faces={}
	local function face(i,j,k)
		local v=pts[i]
		-- Evaluate sidedness with scalar precision. Long, thin bevels
		-- otherwise flip sign along the border of two visible faces.
		local s,t=pts[j],pts[k]
		local x1,y1,z1=s.X-v.X,s.Y-v.Y,s.Z-v.Z
		local x2,y2,z2=t.X-v.X,t.Y-v.Y,t.Z-v.Z
		local x,y,z=y1*z2-z1*y2,z1*x2-x1*z2,x1*y2-y1*x2
		local length=math.sqrt(x*x+y*y+z*z)
		if length<1e-14 then return end
		local h=x*v.X+y*v.Y+z*v.Z
		if x*origin.X+y*origin.Y+z*origin.Z>h then length=-length j,k=k,j end
		x,y,z=x/length,y/length,z/length
		faces[#faces+1]={i,j,k,n=V(x,y,z),x=x,y=y,z=z,limit=h/length}
	end
	face(a,b,c)
	face(a,b,d)
	face(a,c,d)
	face(b,c,d)
	local edges,order={},{}
	local stride=#pts+1
	local function boundary(i,j)
		local key=math.min(i,j)*stride+math.max(i,j)
		if edges[key] then
			edges[key]=nil
		else
			edges[key]=true
			order[#order+1]=key
		end
	end
	-- Evaluate each new plane once. Growing the hull at the largest
	-- remaining support distance also keeps small bevels from displacing
	-- the extremities of the much longer base and lid.
	local tolerance=math.max(2e-6,size.Magnitude*.001)
	local inserted={[a]=true,[b]=true,[c]=true,[d]=true}
	for _=1,#pts do
		local best,i=tolerance,nil
		for _,plane in faces do
			if not plane.rise then
				local j,height=peak(pts,plane.n,accepted,plane.limit+tolerance)
				plane.extreme=j
				plane.rise=height-plane.limit
			end
			if plane.rise>best and not inserted[plane.extreme] then
				best,i=plane.rise,plane.extreme
			end
		end
		if not i then break end
		inserted[i]=true
		local p=pts[i]
		if #faces>2*#pts+4 then return end
		for j=#faces,1,-1 do
			local f=faces[j]
			if f.x*p.X+f.y*p.Y+f.z*p.Z-f.limit<=1e-11 then continue end
			boundary(f[1],f[2])
			boundary(f[2],f[3])
			boundary(f[3],f[1])
			faces[j]=faces[#faces]
			faces[#faces]=nil
		end
		for _,key in order do
			if edges[key] then face(math.floor(key/stride),key%stride,i) end
		end
		table.clear(order)
		table.clear(edges)
	end
	return faces,origin
end

-- Exact first and second moments for the fan of tetrahedra between the
-- hull and its interior point. Use the full inverse inertia, including
-- products of inertia on long oblique cuts. All fragments have mass .05.
local function integrate(faces,origin,pts)
	local area,first=0,zero
	local xx,yy,zz=zero,zero,zero
	for _,f in faces do
		local a,b,c=pts[f[1]]-origin,pts[f[2]]-origin,pts[f[3]]-origin
		local w=dot(cross(a,b),c)
		local s=a+b+c
		area+=w
		first+=s*w
		xx+=(a*a.X+b*b.X+c*c.X+s*s.X)*w
		yy+=(a*a.Y+b*b.Y+c*c.Y+s*s.Y)*w
		zz+=(a*a.Z+b*b.Z+c*c.Z+s*s.Z)*w
	end
	if area<1e-10 then return end
	local center=first/(area*4)
	local u,v,w=xx/(area*20)-center*center.X,yy/(area*20)-center*center.Y,zz/(area*20)-center*center.Z
	local trace=u.X+v.Y+w.Z
	local x,y,z=V(trace,0,0)-u,V(0,trace,0)-v,V(0,0,trace)-w
	local a,b,c=cross(y,z),cross(z,x),cross(x,y)
	local det=dot(x,a)
	if det<1e-15 then return end
	local scale=20/det
	return origin+center,a*scale,b*scale,c*scale,area/6
end
function Hull.cook(fragment)
	local pts=fragment.points
	local faces,anchor=surface(pts,fragment.size or V(1,.3,2))
	if not faces then return end
	local center,x,y,z,volume=integrate(faces,anchor,pts)
	if not center then return end
	local used,vertices,planes={},{},{}
	local edgeGroups,edges={},{}
	local stride=#pts+1
	local reach=0
	for _,f in faces do
		local normal=f.n
		local faceId
		for i,plane in planes do
			if dot(normal,plane.n)>.9999995 then faceId=i break end
		end
		if not faceId then
			faceId=#planes+1
			planes[#planes+1]={n=normal,h=f.limit-dot(center,normal)}
		end
		for j=1,3 do
			local ix,nextIx=f[j],f[j%3+1]
			local k=math.min(ix,nextIx)*stride+math.max(ix,nextIx)
			local adjacent=edgeGroups[k]
			if adjacent and adjacent~=faceId then
				local mid=planes[adjacent].n+planes[faceId].n
				if dot(mid,mid)>1e-8 then
					local axis=pts[nextIx]-pts[ix]
					edges[#edges+1]={first=adjacent,last=faceId,axis=mid.Unit,
						p=pts[ix]-center,q=pts[nextIx]-center,dir=axis.Unit}
				end
			else
				edgeGroups[k]=faceId
			end
			if not used[ix] then
				local p=pts[ix]-center
				reach=max(reach,dot(p,p))
				vertices[#vertices+1]=p
				used[ix]=true
			end
		end
	end
	local radius=math.huge
	for _,plane in planes do radius=math.min(radius,plane.h) end
	return {sweepRadius=math.max(0,radius)*.75,center=center,com=center-fragment.pivot,support=vertices,planes=planes,edges=edges,x=x,y=y,z=z,
		reach=math.sqrt(reach),volume=volume}
end
return Hull
