-- Narrow phase for the original convex coffin against the rendered road.
-- The render coordinates and collision coordinates share the same rings.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local Obstacles=if game then require(script.Parent.Obstacles) else require("./Obstacles")
local Facet=if game then require(script.Parent.Facet) else require("./Facet")
local Sweep=if game then require(script.Parent.Sweep) else require('./Sweep')
local Contact={}
local abs,min,max,floor=math.abs,math.min,math.max,math.floor
local dot,cross=V().Dot,V().Cross
local radius=1.51 -- outermost sphere centre plus .33
local step=8

-- Bound pairs of rings in world space. Sections can cross one another and
-- the camera spline can extend a considerable distance past the last face.
local function index(road)
	local bins={}
	for _,chunk in road.chunks do
		local rings=chunk.strips
		if not (chunk.solid and chunk.shell and rings) then continue end
		local function bound(row)
			local lo,hi=row.vertices[1],row.vertices[1]
			for _,p in row.vertices do lo=lo:Min(p) hi=hi:Max(p) end
			return lo,hi
		end
		local low,high=bound(rings[1])
		for i=2,#rings do
			local l,h=bound(rings[i])
			local a,b=low:Min(l),high:Max(h)
			local cell={i=i-1,first=floor((a.Z-radius)/step),chunk=chunk,center=(a+b)*.5,half=(b-a)*.5+V(radius,radius,radius)}
			for z=floor((a.Z-radius)/step),floor((b.Z+radius)/step) do
				local bin=bins[z]
				if not bin then bin={} bins[z]=bin end
				bin[#bin+1]=cell
			end
			low,high=l,h
		end
	end
	road.contactBins=bins
	return bins
end

-- A concave fold cannot separate a convex body from this face.
-- Treat edges at a mesh boundary as active, and ignore very slight bends.
local function faces(cell)
	local ch,i=cell.chunk,cell.i
	local base=(i-1)*#ch.edges*2
	local order=ch.sequence
	local u,v=ch.strips[i].vertices,ch.strips[i+1].vertices
	local list={}
	local function add(a,b,c,cap,index)
		local ab,bc,ca=b-a,c-b,a-c
		local n=cross(c-a,ab)
		if dot(n,n)<1e-12 then return end
		n=n.Unit
		local x,y,z=cross(ab,n).Unit,cross(bc,n).Unit,cross(ca,n).Unit
		local lo,hi=a:Min(b):Min(c),a:Max(b):Max(c)
		local priority,flags=99999,7
		if index and order then
			-- Original indices run A,B from left to right. The contact
			-- sweep is ordered separately from the visual winding.
			local k=(base+index)*2
			if ch.active then flags=string.byte(ch.active,base+index)-65 end
			local hi,lo=string.byte(order,k-1,k)
			if hi and lo then priority=(hi-32)*95+lo-32 end
		end
		list[#list+1]={a=a,b=b,c=c,n=n,x=x,y=y,z=z,cap=cap,priority=priority,
			e1=bit32.btest(flags,1),e2=bit32.btest(flags,2),e3=bit32.btest(flags,4),
			center=(lo+hi)*.5,half=(hi-lo)*.5+V(radius,radius,radius)}
	end
	-- The cooker traverses the four-way R-tree in collider local space.
	for j=#ch.edges,1,-1 do
		local e=ch.edges[j]
		local l,r=e[1],e[2]
		add(v[l],v[r],u[r],false,j*2)
		add(u[l],v[l],u[r],false,j*2-1)
	end
	if ch.caps then
		if i==1 then
			local first=(#ch.strips-1)*#ch.edges*2
			for j,tri in ch.caps[1] do add(u[tri[1]],u[tri[2]],u[tri[3]],true,first+j) end
		end
		if i+1==#ch.strips then
			local last=#ch.edges*2+#ch.caps[1]
			for j,tri in ch.caps[2] do add(v[tri[1]],v[tri[2]],v[tri[3]],true,last+j) end
		end
	end
	cell.faces=list
	return list
end
-- Clip the face of the coffin facing the triangle against its three edge
-- planes. Keep the points on the body (the solver uses their moment arms).
local function clip(poly,dir,d)
	if #poly==0 then return poly end
	local last=poly[#poly]
	local h=dot(last,dir)+d
	local out={}
	for _,pt in poly do
		local v=dot(pt,dir)+d
		if (v>=0)~=(h>=0) then out[#out+1]=last+(pt-last)*(h/(h-v)) end
		if v>=0 then out[#out+1]=pt end
		h,last=v,pt
	end
	return out
end
local function support(axis)
	local x,z=abs(axis.X),axis.Z
	return .15*abs(axis.Y)+max(.249310121*x+.980967*abs(z),.492840052*x+.4313968*z)
end
-- Separating axes of the supporting faces, and the active edges only.
-- The mesh midphase intersects triangles with the hull's padded local
-- bounds before SAT. A sloped triangle can miss the box even when the
-- entire infinite plane is less than a contact margin away.
local extent=V(.492840052+.02,.15+.02,.980967+.02)
local function separates(x,y,s,t,u,v,w,h)
	local p=x*t-y*s
	local q=u*t-v*s
	local limit=w*abs(t)+h*abs(s)
	return min(p,q)>limit or max(p,q)<-limit
end
local function misses(a,b,c)
	local d=b-a
	return separates(a.X,a.Y,d.X,d.Y,c.X,c.Y,extent.X,extent.Y)
		or separates(a.X,a.Z,d.X,d.Z,c.X,c.Z,extent.X,extent.Z)
		or separates(a.Y,a.Z,d.Y,d.Z,c.Y,c.Z,extent.Y,extent.Z)
end
local function outside(a,b,c)
	local lo=a:Min(b):Min(c)
	local hi=a:Max(b):Max(c)
	if lo.X>extent.X or lo.Y>extent.Y or lo.Z>extent.Z or hi.X< -extent.X or hi.Y< -extent.Y or hi.Z< -extent.Z then return true end
	return misses(a,b,c) or misses(b,c,a) or misses(c,a,b)
end
local up=V(0,1,0)
local bits=buffer.create(4)
local function f32(x)
	buffer.writef32(bits,0,x)
	return buffer.readf32(bits,0)
end
local function witness(g,cf,axis,gap,d)
	local p=cf.Position
	local a,b,c=cf:VectorToObjectSpace(g.a-p),cf:VectorToObjectSpace(g.b-p),cf:VectorToObjectSpace(g.c-p)
	if outside(a,b,c) then return 1,axis end
	local mid=(a+b+c)/3
	local value,best=-math.huge,axis
	local normal,height
	local edgeActive=g.e1 or g.e2 or g.e3
	local mask=0
	-- Unity's SAT compares intervals after adding the translated
	-- projection in mesh space. A tie keeps the face contact immediate,
	-- allowing it to mask secondary contacts along the same ridge.
	local function project(n,localN)
		local x,y,z=dot(n,g.a),dot(n,g.b),dot(n,g.c)
		local off=dot(n,p)
		return max(min(x,y,z)-f32(off+support(-localN)),f32(off-support(localN))-max(x,y,z))
	end
	gap=project(g.n,axis)
	local function interval(n)
		return project(cf:VectorToWorldSpace(n),n)
	end
	local function face(n,h,bits)
		mask=bit32.bor(mask,bits)
		local sep=interval(n)
		if sep>value then value,normal,height=sep,n,h end
	end
	if mid.Y>=.15 then face(up,.15,1)
	elseif mid.Y<=-.15 then face(-up,.15,2) end
	for j,n in Hull.normals do
		local h=dot(Hull.rim[j],n)
		if dot(mid,n)>=h then face(n,h,bit32.lshift(1,j+1)) end
	end
	-- A small triangle's centroid can be inside the hull. There is
	-- then no facing polygon. Test all hull faces, including its lid.
	if mask==0 then
		face(if mid.Y>=0 then up else -up,.15,255)
		for _,n in Hull.normals do face(n,support(-n),0) end
	end
	if value>.02 then return value,axis end
	if normal and value>=gap+.0001 then best=normal else value=gap end
	local delayed=best~=axis
	if edgeActive and normal then
		local marked=cf:VectorToObjectSpace(normal)
		local boundary=height+dot(cf:PointToObjectSpace(V()),marked)+.02
		local function edge(s,t,l,r)
			if min(dot(l,marked),dot(r,marked))>boundary then return end
			local function line(v)
				local q=cross(l-r,cf:VectorToWorldSpace(v))
				if dot(q,q)<1e-12 then return end
				q=q.Unit
				local face=q
				q=cf:VectorToObjectSpace(q)
				local sep=project(face,q)
				if sep>value then value,best,delayed=sep,q,true end
			end
			for i,v in Hull.rim do
				local j=i%6+1
				local side=bit32.lshift(1,i+1)
				local prev=if i==1 then 128 else bit32.rshift(side,1)
				local distance=d+dot(v,axis)
				if bit32.btest(mask,side+prev) and distance-.15*abs(axis.Y)<=.02 then
					line(up)
				end
				local base=min(distance,d+dot(Hull.rim[j],axis))
				if bit32.btest(mask,1+side) and base+.15*axis.Y<=.02
					or bit32.btest(mask,2+side) and base-.15*axis.Y<=.02 then
					line(Hull.edges[i])
				end
			end
		end
		if g.e1 then edge(a,b,g.a,g.b) end
		if g.e2 then edge(b,c,g.b,g.c) end
		if g.e3 then edge(c,a,g.c,g.a) end
	end
	if delayed and dot(Hull.com-mid,best)<0 then best=-best end
	return value,best
end
-- Original convex cooker order. Relative impulses matter for the first
-- velocity iteration when only the narrow rim touches the surface.
local narrow={{3,4,2,1},{3,5,6,4},{7,8,6,5},{7,9,10,8},{10,9,11,12},{2,12,11,1}}
Contact.rimOrder=narrow
local function manifold(g,p,d,cf,points,ranks,hits,separation)
	local n=g.n
	local axis=cf:VectorToObjectSpace(n)
	local best=axis
	if not g.solid then
		separation,best=witness(g,cf,axis,separation,d)
		if separation>.02 then return end
		return Facet.project(g,p,cf,points,hits,separation,axis,best)
	end
	local late=best~=axis
	local low=abs(best.Y)
	local side=0
	for i,v in Hull.normals do
		local s=-dot(best,v)
		if s>low then low,side=s,i end
	end
	local poly={}
	if side==0 then
		local k=if best.Y>=0 then 1 else 2
		for j=1,6 do poly[j]=points[2*j+k-2] end
	else
		local l,r=2*side,2*(side%6)+2
		poly[1],poly[2],poly[3],poly[4]=points[l-1],points[r-1],points[r],points[l]
	end
	local x,y,z=g.x,g.y,g.z
	local scale=1
	if late and side==0 and low>abs(dot(axis,best)) then
		n=if best.Y>0 then cf.UpVector else -cf.UpVector
		local k=dot(n,g.n)
		if k<=.15 then return end
		scale=1/k
		x-=g.n*(dot(n,x)*scale)
		y-=g.n*(dot(n,y)*scale)
		z-=g.n*(dot(n,z)*scale)
	end
	poly=clip(poly,x,dot(p-g.a,x))
	poly=clip(poly,y,dot(p-g.b,y))
	poly=clip(poly,z,dot(p-g.c,z))
	local minimum,offset=math.huge,#hits
	for _,arm in poly do
		local gap=(d+dot(g.n,arm))*scale
		-- Move a separated pair into shallow overlap for clipping. The
		-- solver still receives the original separation, including its sign.
		if gap<.01+max(0,separation) then
			minimum=min(minimum,gap)
			-- Interior vertices are processed before edge intersections
			-- on the same triangle. Keep the mesh traversal order at seams.
			local rank=ranks[arm]
			if side~=0 then
				rank=nil
				for i,j in narrow[side] do if arm==points[j] then rank=i break end end
			end
			if not rank and side==0 then
				local v=cf:VectorToObjectSpace(arm)
				for j=1,6 do
					if abs(dot(v-Hull.rim[j],Hull.normals[j]))<.00001 then
						rank=if j==6 then 16 else 16-j
						break
					end
				end
			end
			rank=rank or 20
			local i=#hits+1
			while i>1 and hits[i-1].rank>rank and hits[i-1].face==g do
				hits[i]=hits[i-1]
				i-=1
			end
			hits[i]={point=if scale~=1 then arm-n*gap else arm,n=n,gap=gap,cap=g.cap,face=g,rank=rank,late=late,
				priority=(g.priority or 0)+(if late then 100000 else 0)}
		end
	end
	if minimum>.02 then
		for j=#hits,offset+1,-1 do hits[j]=nil end
	end
end

local function inside(delta,size)
	return abs(delta.X)<size.X and abs(delta.Y)<size.Y and abs(delta.Z)<size.Z
end
local winding={6,5,4,3,2,1}
-- Only adjacent normals merge in the public contact list. In the solver
-- a later, parallel set can also head an earlier patch. Preserve order
-- inside each set. A single flat patch needs no temporary tables.
-- When a separating axis comes from the hull or a ridge, the
-- immediate face contacts can already account for its nearest feature.
local function covered(g,p,hs,m)
	local v=Obstacles.closest(p,g.a,g.b,g.c)
	local a,b
	if v==g.a or v==g.b or v==g.c then
		a=v
	elseif abs(dot(v-g.a,g.x))<.00004 then a,b=g.a,g.b
	elseif abs(dot(v-g.b,g.y))<.00004 then a,b=g.b,g.c
	elseif abs(dot(v-g.c,g.z))<.00004 then a,b=g.c,g.a
	else return false end
	for j=1,m do
		local t=hs[j].face
		if (a==t.a or a==t.b or a==t.c) and (not b or b==t.a or b==t.b or b==t.c) then return true end
	end
	return false
end
local function removeCovered(hits,p)
	local m=0
	while m<#hits and not hits[m+1].late do m+=1 end
	if m==0 or m==#hits then return end
	local prev,skip=nil,false
	local last=m
	for i=m+1,#hits do
		local q=hits[i]
		if prev~=q.face then
			prev=q.face
			skip=covered(prev,p,hits,m)
		end
		if not skip then last+=1 hits[last]=q end
	end
	for j=#hits,last+1,-1 do hits[j]=nil end
end
local function orderContacts(hits,cf)
	for i=2,#hits do
		local j,h=i,hits[i]
		while j>1 and hits[j-1].priority>h.priority do
			hits[j]=hits[j-1]
			j-=1
		end
		hits[j]=h
	end
	removeCovered(hits,cf*Hull.com)
	local first=hits[1].n
	local split=false
	for i=2,#hits do
		if dot(first,hits[i].n)<=.999 then split=true break end
	end
	if not split then
		for i=2,#hits do hits[i].n=first end
		return
	end
	local groups={}
	local current
	for _,q in hits do
		if not current or dot(current.n,q.n)<=.999 then
			current={n=q.n}
			local patch
			for _,g in groups do
				if dot(g.n,q.n)>.999 then patch=g break end
			end
			if not patch then
				patch={n=q.n}
				table.insert(groups,patch)
			end
			patch.normal=q.n
			table.insert(patch,1,current)
		end
		table.insert(current,q)
	end
	local i=0
	for _,patch in groups do
		for _,segment in ipairs(patch) do
			for _,q in ipairs(segment) do
				i+=1
				q.n=patch.normal
				hits[i]=q
			end
		end
	end
end
function Contact.query(road,cf,weights)
	local p=cf.Position
	local hits,sensors={},{}
	local bin=(road.contactBins or index(road))[floor(p.Z/step)]
	if not bin then return hits,sensors end
	local points,probes,ranks
	local radiusOn=.33
	for _,cell in bin do
		if not inside(p-cell.center,cell.half) then continue end
		for _,g in cell.faces or faces(cell) do
			if not inside(p-g.center,g.half) then continue end
			local from=p-g.a
			local d=dot(from,g.n)
			if abs(d)>radius or dot(from,g.x)<-radius or dot(p-g.b,g.y)<-radius or dot(p-g.c,g.z)<-radius then continue end
			if not probes then
				probes=table.create(12)
				for i,detector in weights or Hull.weights do probes[i]=cf*detector.sensor end
			end
			for i,v in probes do
				-- CollisionCache owns the six-tick grace period. Inflating a
				-- live sphere again delays the first available boost.
				local sr=radiusOn
				if sensors[i] or abs(dot(v-g.a,g.n))>sr then continue end
				local r=v-Obstacles.closest(v,g.a,g.b,g.c)
				if dot(r,r)<sr*sr then sensors[i]=true end
			end
			local localN=cf:VectorToObjectSpace(g.n)
			if d+dot(Hull.com,localN)<0 then continue end
			local separation=d-support(localN)
			if separation>.02 then continue end
			-- End caps have no continuous strip neighbour.
			if g.cap then
				local n,depth=Hull.triangle(cf,g.a,g.b,g.c,V())
				if not n or (dot(n,g.n)<.9 and depth<-.65*separation) then continue end
			end
			if not points then
				points=table.create(12)
				ranks={}
				for i,v in Hull.vertices do
					local arm=cf:VectorToWorldSpace(v)
					points[i]=arm
					ranks[arm]=winding[floor((i+1)/2)]
				end
			end
			manifold(g,p,d,cf,points,ranks,hits,separation)
		end
	end
	if #hits>1 then orderContacts(hits,cf) end
	return hits,sensors
end

-- Only test faces within a hull radius. The sensors are evaluated
-- separately and may see the reverse side of an open mesh as well.
function Contact.scenery(list,cf,hits)
	local p=cf.Position
	local points,ranks
	for _,h in list do
		Obstacles.triangles(h,p,Hull.radius+.02,function(a,b,c)
			local ab,bc,ca=b-a,c-b,a-c
			local n=cross(c-a,ab)
			if dot(n,n)<1e-12 then return end
			n=n.Unit
			local d=dot(p-a,n)
			if d<-.001 then return end
			local gap=d-support(cf:VectorToObjectSpace(n))
			if gap>.02 then return end
			if gap<-.11 then
				local normal,depth=Hull.triangle(cf,a,b,c,V())
				if not normal or (dot(normal,n)<.9 and depth<-.65*gap) then return end
			end
			if not points then
				points=table.create(12)
				ranks={}
				for i,v in Hull.vertices do
					local arm=cf:VectorToWorldSpace(v)
					points[i]=arm
					ranks[arm]=winding[floor((i+1)/2)]
				end
			end
			local g={a=a,b=b,c=c,n=n,x=cross(ab,n).Unit,y=cross(bc,n).Unit,z=cross(ca,n).Unit,solid=h}
			manifold(g,p,d,cf,points,ranks,hits,gap)
		end)
	end
end

-- Sequential impulses for a unit-mass body with a frictionless material.
-- Resolve penetration in the pose update. The last velocity pass removes
-- the separation bias so it cannot become a free launch off the track.
local inverse=V(1,1,1)/Hull.inertia
local function solve(hits,rot,v,w,dt)
	if #hits==0 then return v,w,v,w end
	local offset=rot:VectorToWorldSpace(Hull.com)
	local inv=1/dt
	for _,h in hits do
		local twist=cross(h.point-offset,h.n)
		local spin=rot:VectorToWorldSpace(rot:VectorToObjectSpace(twist)*inverse)
		h.twist,h.spin,h.mass=twist,spin,1/(1+dot(twist,spin))
		h.target=-inv*h.gap*.8
		h.force=0
	end
	local advance,turn
	for it=1,7 do
		if it==7 then advance,turn=v,w end
		for _,h in hits do
			local target=if it==7 then min(0,h.target) else h.target
			local impulse=max(-h.force,(target-dot(v,h.n)-dot(w,h.twist))*h.mass)
			if impulse~=0 then
				h.force+=impulse
				v+=h.n*impulse
				w+=h.spin*impulse
			end
		end
	end
	return v,w,advance,turn
end
-- Reuse the actual track triangles for small moving volumes. AABB bins
-- include 1.51 units of padding. Keep arms relative to the body's centre.
function Contact.near(road,p,reach,visit,back)
	local bin=(road.contactBins or index(road))[floor(p.Z/step)]
	if not bin then return end
	for _,cell in bin do
		if not inside(p-cell.center,cell.half) then continue end
		for _,g in cell.faces or faces(cell) do
			if not inside(p-g.center,g.half) then continue end
			local a=p-g.a
			local gap=dot(a,g.n)
			if gap<(back or -.0001) or gap>reach then continue end
			local x,y,z=dot(a,g.x),dot(p-g.b,g.y),dot(p-g.c,g.z)
			if min(x,y,z)<-reach then continue end
			visit(g,gap,x,y,z)
		end
	end
end

-- Sweep after the discrete solver. A second face can stop motion
-- even on a tick which was already sliding along a different normal.
function Contact.resolve(road,cf,hits,v,w,dt,list)
	local rot=cf.Rotation
	local velocity,spin,advance,turn=solve(hits,rot,v,w,dt)
	local travel=advance*dt
	if travel.Magnitude<=.106 then return velocity,spin,advance,turn end
	local rate=turn.Magnitude
	local aim=if rate>1e-6 then (CF.fromAxisAngle(turn/rate,rate*dt)*rot):Orthonormalize() else rot
	local start=cf.Position
	local pivot=start+travel+rot:VectorToWorldSpace(Hull.com)-aim:VectorToWorldSpace(Hull.com)
	local delta=pivot-start
	local length=delta.Magnitude
	if length<Sweep.limit then return velocity,spin,advance,turn end
	local target=aim+pivot
	local center=start+delta*.5
	local radius=Hull.radius+length*.5+.01
	local best
	Contact.near(road,center,radius,function(g,d)
		local along=-dot(delta,g.n)
		if along<Sweep.limit then return end
		if d-support(target:VectorToObjectSpace(g.n))>along*.5+.01 then return end
		best=Sweep.pick(target,delta,g.a,g.b,g.c,g.n,best,g.priority)
	end,-radius)
	if list then
		for _,h in list do
			Obstacles.triangles(h,center,radius,function(a,b,c)
				local n=cross(c-a,b-a)
				if dot(n,n)<1e-12 then return end
				best=Sweep.pick(target,delta,a,b,c,n.Unit,best,100000,h)
			end)
		end
	end
	if best then
		if best.solid then best.point=Obstacles.closest(start+delta*best.time,best.a,best.b,best.c) end
		return Sweep.resolve(best,velocity,spin,advance,turn)
	end
	return velocity,spin,advance,turn
end

-- PlayerCamera casts a one-sided segment against Ground, not against
-- the pickup colliders or the road's local height function. Test the
-- same triangles as the chassis. No per-frame list of faces is needed.
function Contact.ground(road,p,delta,any)
	local bins=road.contactBins or index(road)
	local span=delta:Abs()*.5
	local center=p+delta*.5
	local first=floor((center.Z-span.Z)/step)
	-- Collision bounds include the chassis sweep. A segment only needs
	-- its own extents and a small allowance for coincident vertices.
	local padding=radius-.0003
	local margin=span-V(padding,padding,padding)
	local t,normal=1,nil
	for j=first,floor((center.Z+span.Z)/step) do
		local bin=bins[j]
		if not bin then continue end
		for _,cell in bin do
			if (j~=first and cell.first<j) or not inside(center-cell.center,cell.half+margin) then continue end
			for _,g in cell.faces or faces(cell) do
				if not inside(center-g.center,g.half+margin) then continue end
				local along=-dot(delta,g.n)
				if along<1e-7 then continue end
				local d=dot(p-g.a,g.n)
				if d<=0 or d>=along*t then continue end
				local alpha=d/along
				local q=p+delta*alpha
				if min(dot(q-g.a,g.x),dot(q-g.b,g.y),dot(q-g.c,g.z))>=-.00001 then
					if any then return true end
					t,normal=alpha,g.n
				end
			end
		end
	end
	if normal then return t,normal end
	return nil
end

-- Query a finite light beam against the same physical rings. Each cell
-- can straddle two Z bins. Visit it only on the first intersecting bin.
function Contact.beam(road,p,reach,out)
	local bins=road.contactBins or index(road)
	local half=reach:Abs()*.5
	local center=p+reach*.5
	local first=floor((center.Z-half.Z)/step)
	for j=first,floor((center.Z+half.Z)/step) do
		local bin=bins[j]
		if not bin then continue end
		for _,cell in bin do
			if j~=first and cell.first<j then continue end
			if not inside(center-cell.center,cell.half+half) then continue end
			for _,g in cell.faces or faces(cell) do
				if not g.cap and inside(center-g.center,g.half+half) then out[#out+1]=g end
			end
		end
	end
end

function Contact.clip(poly,g,x,y,z)
	return clip(clip(clip(poly,g.x,x),g.y,y),g.z,z)
end

-- Keep the order of the two friction anchors. An incoming
-- sample can stretch the existing segment by replacing either endpoint.
function Contact.anchors(rows,field)
	local a,b=rows[1],nil
	local span=.025^2
	for i=2,#rows do
		local q=rows[i]
		local x=q[field]-a[field]
		local d=x:Dot(x)
		if b then
			local y=q[field]-b[field]
			local e=y:Dot(y)
			if e>=d and e>span then
				a,span=q,e
			elseif d>span then
				b,span=q,d
			end
		elseif d>span then
			b,span=q,d
		end
	end
	return a,b
end
return Contact
