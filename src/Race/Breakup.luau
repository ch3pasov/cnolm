-- The detached shell pieces start at rest in world axes. Their separation
-- comes from the initial overlap between the lid, base, skeleton, intact body and road.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local Fracture=if game then require(script.Parent.Fracture) else require("./Fracture")
local Hull=if game then require(script.Parent.FragmentHull) else require("./FragmentHull")
local Contact=if game then require(script.Parent.Contact) else require("./Contact")
local Obstacles=if game then require(script.Parent.Obstacles) else require("./Obstacles")
local ChassisShape=if game then require(script.Parent.Hull) else require('./Hull')
local Sweep=if game then require(script.Parent.PanelSweep) else require('./PanelSweep')
local Breakup={}
local dot,cross=V().Dot,V().Cross
local abs,min,max,clamp=math.abs,math.min,math.max,math.clamp
local zero,gravity=V(),V(0,-9.81,0)
local wall={w=zero,v=zero,x=zero,y=zero,z=zero,inv=0}
local identity=CF.new()
local margin=.02

local function limited(v)
	local q=dot(v,v)
	if q>49 then return v*(7/math.sqrt(q)) end
	return v
end
local function inverse(body,torque)
	return body.x*torque.X+body.y*torque.Y+body.z*torque.Z
end
local function transform(b)
	local body=b.body
	local r=b.rotation
	local x=r:VectorToWorldSpace(body.x)
	local y=r:VectorToWorldSpace(body.y)
	local z=r:VectorToWorldSpace(body.z)
	local u,v,w=r.RightVector,r.UpVector,r.ZVector
	b.x=x*u.X+y*v.X+z*w.X
	b.y=x*u.Y+y*v.Y+z*w.Y
	b.z=x*u.Z+y*v.Z+z*w.Z
	local low,high=zero,zero
	for i,vertex in body.support do
		local p=r:VectorToWorldSpace(vertex)
		b.vertices[i]=p
		low=low:Min(p)
		high=high:Max(p)
	end
	b.lo,b.hi=low,high
	for i,plane in body.planes do b.axes[i]=r:VectorToWorldSpace(plane.n) end
end

-- Destruction of the intact rigidbody is deferred to the end of the
-- frame. The contact log shows its velocity on each new shard for a
-- single step. It can exchange momentum, then disappears completely.
local intact=Hull.cook({points=ChassisShape.vertices,pivot=zero})
intact.x,intact.y,intact.z=intact.x*.05,intact.y*.05,intact.z*.05
function Breakup.new(p,cf,time,contact,planes)
	local serial=(p.breakCount or 0)+1
	p.breakCount=serial
	local seed=1+(math.round(time*60)*19211+(p.id or 0)*77237+serial*13331)%2147483646
	local point=if contact then cf:PointToObjectSpace(contact) else zero
	local shards=Fracture.cut(point,planes or Fracture.planes(seed,cf))
	local pieces={}
	for _,shape in shards do
		local body=Hull.cook(shape)
		if body then
			local pos=cf.Position+(shape.offset+shape.pivot)
			pieces[#pieces+1]={name=shape.name,shape=shape,size=shape.size,body=body,
				pos=pos,center=pos+body.com,rotation=identity,vertices={},axes={},
				inv=20,v=zero,w=zero,vel=zero,spin=zero}
		end
	end
	if #pieces<2 then return nil end
	local original={center=cf*intact.com,body=intact,rotation=cf.Rotation,vertices={},axes={},
		inv=1,v=p.vel or zero,w=if p.body then p.body.omega or zero else zero}
	-- Rendering is one integration behind the rigid body. When available,
	-- use the chassis solver's positional corrections as well as velocity.
	if p.body and p.body.position==cf.Position and p.body.velocity==p.vel then
		original.advance,original.turn=p.body.advance,p.body.turn
	end
	return {dynamic=true,original=original,id=p.id or 1,t=time,pieces=pieces,age=0,hits={},seed=seed,point=point}
end

-- Early exit when this face cannot improve the separating gap.
local function support(b,n,cut)
	local best=math.huge
	for _,p in b.vertices do
		local q=dot(n,p)
		if q<best then
			best=q
			if cut and best<=cut then return best end
		end
	end
	return best
end

local function row(a,b,ra,rb,n)
	local u,v=cross(ra,n),cross(rb,n)
	local x,y=inverse(a,u),inverse(b,v)
	local mass=a.inv+b.inv+dot(x,u)+dot(y,v)
	return {u=u,v=v,n=n,x=x,y=y,eff=1/max(mass,1e-7),acc=0}
end

-- Normal points from b towards a. Levers are relative to the mass centres.
local function hit(r,a,b,ra,rb,n,depth)
	if depth< -margin then return end
	a,b=a.owner or a,b.owner or b
	-- Compound colliders share a mass tensor. Translate the levers
	-- from each child collider to the owning rigid body's centre.
	if a.rigid then ra+=a.offset a=a.rigid end
	if b.rigid then rb+=b.offset b=b.rigid end
	local patch=r.hits[#r.hits]
	if not patch or patch.a~=a or patch.b~=b or dot(patch.n,n)<.9999 then
		patch={a=a,b=b,n=n,rows={}}
		r.hits[#r.hits+1]=patch
	end
	local q=row(a,b,ra,rb,n)
	q.goal=depth*.8*r.rate
	q.arm=ra
	q.other=rb
	patch.rows[#patch.rows+1]=q
end

local function impulse(a,b,q,goal,cap)
	local n=q.n
	local velocity=dot(a.v-b.v,n)+dot(a.w,q.u)-dot(b.w,q.v)
	local value=q.acc+(goal-velocity)*q.eff
	local nextValue=if cap then clamp(value,-cap,cap) else max(0,value)
	local d=nextValue-q.acc
	q.acc=nextValue
	if d==0 then return end
	a.v+=n*(d*a.inv)
	a.w+=q.x*d
	if b.inv~=0 then
		b.v-=n*(d*b.inv)
		b.w-=q.y*d
	end
end

-- Depth is the smaller overlap of the two projected intervals. Computing
-- the far endpoint for every plane roughly doubles hull creation time.
-- Only evaluate it when the centre bound can still beat the best gap.
local function opposite(body,plane)
	if not plane.low then
		local low=math.huge
		for _,p in body.support do low=min(low,dot(p,plane.n)) end
		plane.low=low
	end
	return plane.low
end
-- Orient the contact from the relative centres. A fragment enveloped
-- by the shell can otherwise be ejected through the wrong side.
local function axes(a,b,d,record)
	for i,n in a.axes do
		local d0=dot(n,d)
		if d0<0 then continue end
		local delta=d0-a.body.planes[i].h
		local gap=delta+support(b,n,record.gap-delta)
		local target=max(record.gap,gap)
		if -d0>target then
			local back=opposite(a.body,a.body.planes[i])-d0
			if back>target then gap=max(gap,back+support(b,-n,target-back)) end
		end
		if gap>margin then return false end
		if gap>record.gap then
			record.gap,record.n,record.d=gap,n,d
			record.a,record.b,record.face=a,b,i
		end
	end
	return true
end

-- Gather the extreme feature on each convex body. Reducing to one
-- witness throws away the angular constraint along a long fresh cut.
local function outline(body,plane)
	local n,h=plane.n,plane.h
	local pts={}
	local x=if abs(n.X)<.707 then V(0,-n.Z,n.Y) else V(-n.Y,n.X,0)
	x=x.Unit
	local y=cross(n,x)
	for ix,v in body.support do
		if h-dot(v,n)<.001 then
			pts[#pts+1]={index=ix,x=dot(x,v),y=dot(y,v)}
		end
	end
	if #pts<3 then return pts end
	table.sort(pts,function(a,c) return (a.x<c.x) or (a.x==c.x and a.y<c.y) end)
	local hull={}
	local function push(q,left)
		while #hull>left do
			local a,c=hull[#hull-1],hull[#hull]
			if (c.x-a.x)*(q.y-a.y)-(c.y-a.y)*(q.x-a.x)>1e-9 then break end
			hull[#hull]=nil
		end
		hull[#hull+1]=q
	end
	for _,q in pts do push(q,1) end
	local start=#hull
	for i=#pts-1,1,-1 do push(pts[i],start) end
	hull[#hull]=nil
	return hull
end

-- An outline is invariant in mass space. Compute it once per used
-- plane, then reuse the rigid body's transformed support points.
local function patchFace(b,i,origin)
	local plane=b.body.planes[i]
	if not plane.outline then plane.outline=outline(b.body,plane) end
	local out=table.create(#plane.outline)
	for j,q in plane.outline do out[j]=b.vertices[q.index]+origin end
	return out
end
local function intersect(a,b,n)
	if #a<3 or #b<2 then return nil end
	local out=b
	local start=a[#a]
	for _,point in a do
		local edge=cross(n,point-start)
		local clip={}
		local v=out[#out]
		local before=dot(v-start,edge)
		for _,w in out do
			local after=dot(w-start,edge)
			local previousInside=before>=-1e-6
			local inside=after>=-1e-6
			if previousInside~=inside then
				clip[#clip+1]=v+(w-v)*clamp(before/(before-after),0,1)
			end
			if inside then clip[#clip+1]=w end
			v,before=w,after
		end
		start=point
		if #clip==0 then return nil end
		out=clip
	end
	return out
end

-- The edge bisector may be a closer match than either adjacent plane.
-- Of those two, take the one facing the other body more directly.
local function incident(b,n)
	local choice,alignment=1,1
	for i,axis in b.axes do
		local cosine=dot(n,axis)
		if cosine<alignment then choice,alignment=i,cosine end
	end
	if alignment>-.99999 then
		local dir=b.rotation:VectorToObjectSpace(n)
		for _,edge in b.body.edges do
			local cos=dot(dir,edge.axis)
			if cos<alignment then
				alignment=cos
				local i,j=edge.first,edge.last
				choice=if dot(b.axes[i],n)<dot(b.axes[j],n) then i else j
			end
		end
	end
	return choice
end

local function pair(r,x,y)
	local d=y.center-x.center
	if d.X>x.hi.X-y.lo.X+margin or d.Y>x.hi.Y-y.lo.Y+margin or d.Z>x.hi.Z-y.lo.Z+margin
		or d.X<x.lo.X-y.hi.X-margin or d.Y<x.lo.Y-y.hi.Y-margin or d.Z<x.lo.Z-y.hi.Z-margin then return end
	local record={gap=-math.huge}
	if not axes(x,y,d,record) or not axes(y,x,-d,record) then return end
	local n=record.n
	if not n then return end
	local a,b,delta=record.a,record.b,record.d
	local function build(face,choice)
		local height=a.body.planes[face].h
		local qa=patchFace(a,face,zero)
		local qb=patchFace(b,choice,delta)
		local contacts=intersect(qa,qb,n)
		if not contacts then return false end
		local found=false
		local function submit(v,gap)
			if gap>=.01+max(0,record.gap) then return end
			hit(r,b,a,v-delta,v,n,-gap)
			found=true
		end
		local insideA,insideB,crossings={},{},{}
		local prev=contacts[#contacts]
		for _,v in contacts do
			if #contacts>1 and (v-prev).Magnitude<.00001 then continue end
			prev=v
			local gap=dot(n,v)-height
			local q=v-n*gap
			local contained=false
			for i,p in qa do
				local d=p-q
				if dot(d,d)<1e-10 then
					insideA[i]={p,gap}
					contained=true
					break
				end
			end
			if contained then continue end
			for j,p in qb do
				local d=p-v
				if dot(d,d)<1e-10 then
					insideB[j]={p,gap}
					contained=true
					break
				end
			end
			if not contained then
				crossings[#crossings+1]={v,gap}
			end
		end
		-- The solver is sensitive to the winding of the impulse rows.
		-- Start halfway around the sorted outline and walk it backwards
		-- after the coordinate reflection. Keep four distributed points
		-- and the deepest one when a flat face has many vertices.
		local function vertices(rows,count)
			local ordered={}
			for j=1,count do
				local q=rows[(math.floor(count*.5)+1-j)%count+1]
				if q then ordered[#ordered+1]=q end
			end
			if #ordered<=4 then
				for _,q in ordered do submit(q[1],q[2]) end
			else
				local lowest=ordered[1]
				for _,v in ordered do if v[2]<lowest[2] then lowest=v end end
				local present=false
				for j=0,3 do
					local v=ordered[1+math.floor(#ordered*j/4)]
					submit(v[1],v[2])
					present=present or v==lowest
				end
				if not present then submit(lowest[1],lowest[2]) end
			end
		end
		vertices(insideA,#qa)
		vertices(insideB,#qb)
		-- Visit the two edges in the order of the incident outline,
		-- preserving the order on the reference face when both crossings
		-- fall on the same incident edge.
		if #crossings>1 then
			local function edge(poly,v)
				local best,rank=math.huge,0
				local count=#poly
				local a=poly[1+math.floor(count*.5)]
				for j=1,count do
					local p=poly[(math.floor(count*.5)-j)%count+1]
					local d=p-a
					local t=math.clamp(dot(v-a,d)/max(1e-12,dot(d,d)),0,1)
					local q=(v-a)-d*t
					local dist=dot(q,q)
					if dist<best then best,rank=dist,j end
					a=p
				end
				return rank
			end
			for _,q in crossings do
				q[3]=edge(qb,q[1])*256+edge(qa,q[1]-n*q[2])
			end
			table.sort(crossings,function(a,b) return a[3]<b[3] end)
		end
		for _,q in crossings do
			submit(q[1],q[2])
		end
		return found
	end
	if build(record.face,incident(b,n)) then return end
	local sep,gap=Sweep.witness(x,y,record.gap,margin)
	if not sep then return end
	local fx,fy=incident(x,-sep),incident(y,sep)
	local nx,ny=x.axes[fx],y.axes[fy]
	record.gap=gap
	if dot(nx,sep)>-dot(ny,sep) then
		a,b,delta,n=x,y,d,nx
		build(fx,fy)
	else
		a,b,delta,n=y,x,-d,ny
		build(fy,fx)
	end
end

local Facet=if game then require(script.Parent.Facet) else require("./Facet")
-- Classify a contact against a shared triangle edge only once. A tilted
-- box can reach a second triangle at the same floor seam on every step.
local function adjacent(b,g,faces,count)
	local v,w,dist=nil,nil,math.huge
	for i=1,3 do
		local a,z=g[i],g[i+1]
		local d=b.center-a
		local edge=z-a
		if dot(g[4+i],d)<0 then
			local t=clamp(dot(d,edge)/dot(edge,edge),0,1)
			local delta=d-edge*t
			local h=dot(delta,delta)
			if h<dist then
				dist=h
				v=if t==1 then z else a
				w=if t==0 or t==1 then nil else z
			end
		end
	end
	if not v then return false end
	for i=1,count do
		local f=faces[i].face
		if f.shape==g.shape and (v==f.a or v==f.b or v==f.c) and (not w or w==f.a or w==f.b or w==f.c) then return true end
	end
	return false
end
function Breakup.flushBox(r,b)
	local hits=b.deck
	if not hits then return end
	local k=0
	for i,m in hits do
		if not m.late then k+=1 hits[i],hits[k]=hits[k],hits[i] end
	end
	for i,m in hits do
		if i<=k or not adjacent(b,m.face,hits,k) then hit(r,b,wall,m.point,zero,m.n,-m.gap) end
	end
	table.clear(hits)
end
-- The hips and chest can catch on a bevel of the dumpster. A box
-- face test alone misses an edge against an edge. Internal triangle
-- seams do not create a new separating direction.
local function roomBox(b,g,n,sep,u,v,w)
	if g.flags~=0 then
		local rot=b.rotation
		local half=b.owner.def.box
		for i=1,3 do
			if not bit32.btest(g.flags,2^(i-1)) then continue end
			local d=g[i+1]-g[i]
			for dim=1,3 do
				local basis=if dim==1 then rot.RightVector elseif dim==2 then rot.UpVector else rot.ZVector
				local edgeAxis=cross(d,basis)
				if dot(edgeAxis,edgeAxis)<1e-10 then continue end
				local axis=edgeAxis.Unit
				local localAxis=rot:VectorToObjectSpace(axis)
				local limit=half.X*abs(localAxis.X)+half.Y*abs(localAxis.Y)+half.Z*abs(localAxis.Z)
				local a0,a1,a2=dot(axis,u),dot(axis,v),dot(axis,w)
				local lo=min(a0,a1,a2)
				local hi=max(a0,a1,a2)
				local depth=max(lo,-hi)-limit
				if depth>margin then return end
				if depth>sep+1e-6 then
					sep=depth
					n=if lo> -hi then -axis else axis
				end
			end
		end
	end
	b.deck=b.deck or {}
	local plane=incident(b,n)
	local poly=patchFace(b,plane,zero)
	Facet.polygon(g,b.center,b.deck,sep,n,poly,b.axes[plane],n~=g.n,true)
end
local function triangle(r,b,g,gap,x,y,z)
	local s=b.center
	local n=g.n
	local sep=gap+support(b,n)
	if sep>margin then return end
	local u,v,w=g.a-s,g.b-s,g.c-s
	local center=(u+v+w)/3
	for j,axis in b.axes do
		local plane=b.body.planes[j]
		if dot(axis,center)<plane.h then continue end
		local a0,a1,a2=dot(axis,u),dot(axis,v),dot(axis,w)
		local d=min(a0,a1,a2)-plane.h
		local hi=max(a0,a1,a2)
		if -hi>max(sep,d) then d=max(d,opposite(b.body,plane)-hi) end
		if d>margin then return end
		if d>sep+.0001 then
			sep,n=d,-axis
		end
	end
	if b.owner and b.owner.bar then return roomBox(b,g,n,sep,u,v,w) end
	local scale=dot(g.n,n)
	-- Avoid projecting through the back of a one-sided strip.
	if scale<.1 then return end
	local face=incident(b,n)
	local poly=patchFace(b,face,zero)
	local crop=g
	if n~=g.n then
		local function project(axis) return axis-g.n*(dot(n,axis)/scale) end
		crop={x=project(g.x),y=project(g.y),z=project(g.z)}
		x,y,z=-dot(crop.x,u),-dot(crop.y,v),-dot(crop.z,w)
	end
	local cut=Contact.clip(poly,crop,x,y,z)
	for _,arm in cut do
		local d=(gap+dot(g.n,arm))/scale
		if d<.01+max(0,sep) then
			if n~=g.n then arm-=n*d end
			hit(r,b,wall,arm,zero,n,-d)
		end
	end
end
Breakup.triangle=triangle

-- Clip support samples to the real track triangles. Contacts beyond a
-- jump lip must not hold up the remaining half of a broken panel.
local function ground(r,road,b)
	local s=b.center
	Contact.near(road,s,min(b.body.reach+margin,1.5),function(g,gap,x,y,z)
		triangle(r,b,g,gap,x,y,z)
	end)
	Obstacles.limbs(road,b,r.t+r.age,function(_,_,probe)
		local n,depth=probe(s,clamp(b.size.Magnitude*.14,.025,.22))
		if n then
			local bestGap=support(b,n)
			local q=zero
			for _,v in b.vertices do
				if dot(v,n)<=bestGap+1e-5 then q=v break end
			end
			hit(r,b,wall,q,zero,n,min(depth,.18))
		end
	end)
end

-- The centre line of a bone is a segment, with the head as its
-- zero-length case. A point outside a bevel can be closer to an edge
-- than to any of the finite faces.
local function distanceToEdge(center,span,length,a,b)
	local edge=b-a
	local offset=center-a
	local l2=dot(edge,edge)
	local m=dot(span,edge)
	local s=dot(offset,span)
	local t=dot(offset,edge)
	local den=length*l2-m*m
	local alpha=if den>1e-15 then clamp((m*t-s*l2)/den,-1,1) else 0
	local beta=clamp((t+alpha*m)/l2,0,1)
	if length>1e-12 then alpha=clamp((m*beta-s)/length,-1,1) end
	local q=a+edge*beta
	return center+span*alpha-q,q
end

-- Clip a ray from one endpoint against the complete hull. A negative
-- entry is possible when the segment already crosses the shell.
local function toSurface(b,origin,n,limit)
	local lo,hi=-math.huge,limit
	for i,axis in b.axes do
		local d=dot(origin,axis)-b.body.planes[i].h
		local k=dot(axis,n)
		if k>1e-7 then lo=max(lo,d/k)
		elseif k< -1e-7 then hi=min(hi,d/k)
		elseif d>.000001 then return end
		if lo>hi+.000001 then return end
	end
	if lo<limit then return lo end
end

local function capsule(r,shard,c,b,d)
	local span=c.arm
	local length=dot(span,span)
	local radius=b.radius
	local limit=radius+margin
	local gap,n=-math.huge,nil
	local lo,hi=-1,1
	for i,axis in shard.axes do
		local h=dot(d,axis)-shard.body.planes[i].h
		local k=dot(axis,span)
		local sep=h-abs(k)
		if sep>limit then return end
		if sep>gap then gap,n=sep,axis end
		if k>1e-7 then hi=min(hi,-h/k)
		elseif k< -1e-7 then lo=max(lo,-h/k)
		elseif h>0 then lo,hi=1,-1 end
	end
	if not n then return end
	local through=lo<=hi
	local witness
	if through and length>1e-12 then
		for _,edge in shard.body.edges do
			local dir=shard.rotation:VectorToWorldSpace(edge.dir)
			local axis=cross(span,dir)
			if dot(axis,axis)<1e-12 then continue end
			axis=axis.Unit
			if dot(axis,d)<0 then axis=-axis end
			local sep=dot(axis,d)+support(shard,-axis)
			if sep>gap then gap,n=sep,axis end
		end
	elseif not through then
		local closest=d-span*math.sign(dot(span,n))
		local face=if gap>0 then toSurface(shard,closest,n,limit) else nil
		if not face or face>gap+.00001 then
			local best=limit*limit
			local e=shard.rotation
			for _,edge in shard.body.edges do
				local a=e:VectorToWorldSpace(edge.p)
				local q=e:VectorToWorldSpace(edge.q)
				local delta,point=distanceToEdge(d,span,length,a,q)
				local dist=dot(delta,delta)
				if dist<best then best,witness,n=dist,point,delta end
			end
			if not witness or best<1e-14 then return end
			gap=math.sqrt(best)
			n/=gap
		end
	end
	local count=0
	local function add(point,h)
		hit(r,c,shard,point-d,point,n,radius-h)
		count+=1
	end
	local function endpoint(origin)
		local h=toSurface(shard,origin,n,limit)
		if h then add(origin-n*h,h) end
	end
	endpoint(d+span)
	if length>1e-12 then endpoint(d-span) end
	if count<2 and length>1e-12 then
		local across=cross(n,span)
		local tangent=span-n*dot(span,n)
		local denom=dot(tangent,tangent)
		-- An actual box exposes all twelve edges, including the two
		-- edges meeting at a projected corner. A shard uses its incident face.
		local box=shard.owner and (shard.owner.bar or shard.owner.rigid) and shard.owner.def.box
		local face=if through or box then nil else incident(shard,-n)
		if denom>1e-12 then
			for _,edge in shard.body.edges do
				if face and edge.first~=face and edge.last~=face then continue end
				local u=shard.rotation:VectorToWorldSpace(edge.p)
				local v=shard.rotation:VectorToWorldSpace(edge.q)
				local a,z=dot(u-d,across),dot(v-d,across)
				if box then
					if abs(a)<1e-7 then a=0 end
					if abs(z)<1e-7 then z=0 end
				end
				if a*z>0 or abs(z-a)<1e-12 then continue end
				local point=u+(v-u)*(a/(a-z))
				local alpha=dot(point-d,tangent)/denom
				if abs(alpha)>1+.01/math.sqrt(length) then continue end
				local h=dot(d+span*alpha-point,n)
				if through and box then
					if h<=0 then add(point+2*n*h,h) end
				elseif h<limit and (through or h>=0) then add(point,h) end
			end
		end
	end
	if count==0 and witness then add(witness,gap) end
end

local function boxProxy(c,b,pos)
	-- The chest and pelvis have box colliders. Keep the original
	-- inertia, mass and velocity of the articulated body in the solve.
	if not b.contactHull then
		local points={}
		for x=-1,1,2 do for y=-1,1,2 do for z=-1,1,2 do
			points[#points+1]=V(x,y,z)*b.box
		end end end
		b.contactHull=Hull.cook({points=points,pivot=zero,size=b.box*2})
	end
	local proxy=c.contactShell
	if not proxy then
		proxy={owner=c,body=b.contactHull,axes={},vertices={}}
		c.contactShell=proxy
	end
	proxy.center=pos
	if proxy.pose~=c.rot then
		proxy.pose=c.rot
		proxy.rotation=c.rot*(b.boxRotation or b.principal)
		transform(proxy)
	end
	return proxy
end

local function bone(r,shard,c,b,pos)
	local d=pos-shard.center
	local reach=shard.body.reach+b.reach
	if dot(d,d)>reach*reach or d.X>shard.hi.X+b.reach or d.X<shard.lo.X-b.reach
		or d.Y>shard.hi.Y+b.reach or d.Y<shard.lo.Y-b.reach
		or d.Z>shard.hi.Z+b.reach or d.Z<shard.lo.Z-b.reach then return end
	if b.box then pair(r,shard,boxProxy(c,b,pos))
	else capsule(r,shard,c,b,d) end
end

-- Share a single Coulomb bound across a face, at the two furthest
-- anchors. The unbroken controller has a frictionless material.
local function friction(r,patch)
	local a,b,n=patch.a,patch.b,patch.n
	if a==r.original or b==r.original then return end
	local x=a.v-b.v
	x-=n*dot(x,n)
	if dot(x,x)<.1 then
		x=if abs(n.X)<.707 then V(0,-n.Z,n.Y) else V(-n.Y,n.X,0)
	end
	x=x.Unit
	local y=cross(n,x)
	local first,last=Contact.anchors(patch.rows,"arm")
	local f={row(a,b,first.arm,first.other,x),row(a,b,first.arm,first.other,y)}
	if last then
		f[3]=row(a,b,last.arm,last.other,x)
		f[4]=row(a,b,last.arm,last.other,y)
	end
	for _,axis in f do axis.eff*=.8 end
	patch.friction=f
	patch.coefficient=a.friction or b.friction or .6
end

-- The room and the ride share one contact solver. These operations
-- append to the current island without running a second integration.
Breakup.transform=transform
Breakup.pair=pair
Breakup.segment=distanceToEdge
Breakup.bodyContact=bone
Breakup.boxProxy=boxProxy
Breakup.add=hit
Breakup.wall=wall
Breakup.friction=friction

function Breakup.prepare(r,road,dt,p,bones)
	r.age+=dt
	r.rate=1/dt
	table.clear(r.hits)
	if r.original then
		local original=r.original
		original.center+=(original.advance or original.v)*dt
		local w=original.turn or original.w
		if w.Magnitude>1e-6 then original.rotation=CF.fromAxisAngle(w.Unit,w.Magnitude*dt)*original.rotation end
		original.v+=gravity*dt
		transform(r.original)
	end
	for i,b in r.pieces do
		-- Velocity is initially zero even at high speed.
		b.v+=gravity*dt
		b.w=limited(b.w*(1-.05*dt))
		transform(b)
		if r.original then pair(r,r.original,b) else ground(r,road,b) end
		for j=1,i-1 do pair(r,r.pieces[j],b) end
		if not r.original and p and not p.sticky then
			for k,c in p.rig.bodies do bone(r,b,c,bones[k],p.pos+c.center) end
		end
	end
	-- Contact islands solve the dynamic pairs in body creation
	-- order before adding the constraints against static surfaces.
	if r.original then
		for _,b in r.pieces do ground(r,road,b) end
	end
	for _,patch in r.hits do friction(r,patch) end
end

function Breakup.pass(r,pass)
	for _,patch in r.hits do
		local a,b=patch.a,patch.b
		local load=0
		for _,q in patch.rows do
			impulse(a,b,q,if pass<7 then q.goal else min(q.goal,0))
			load+=q.acc
		end
		if pass>=4 and patch.friction then
			for _,q in patch.friction do impulse(a,b,q,0,load*patch.coefficient) end
		end
	end
	if pass==6 then
		for _,b in r.pieces do b.advance,b.turn=b.v,b.w end
		if r.original then
			r.original.advance,r.original.turn=r.original.v,r.original.w
		end
	end
end

function Breakup.finish(r,dt)
	if r.original then Sweep.apply(r,dt) end
	r.original=nil
	for _,b in r.pieces do
		b.center+=b.advance*dt
		local w=b.turn
		local spin=w.Magnitude
		if spin>1e-6 then b.rotation=(CF.fromAxisAngle(w/spin,spin*dt)*b.rotation):Orthonormalize() end
		b.pos=b.center-b.rotation:VectorToWorldSpace(b.body.com)
		b.vel,b.spin=b.v,b.w
	end
	table.clear(r.hits)
end
function Breakup.step(road,r,dt)
	Breakup.prepare(r,road,dt)
	for k=1,7 do Breakup.pass(r,k) end
	Breakup.finish(r,dt)
end
return Breakup
