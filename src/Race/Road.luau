-- All metric quantities are in Unity units. Reflect Z once at the data boundary.
local V = if game then Vector3 else require("@lune/roblox").Vector3
local CF = if game then CFrame else require("@lune/roblox").CFrame
local Obstacles=if game then require(script.Parent.Obstacles) else require("./Obstacles")
local Road = {}
Road.__index = Road
-- Lune 0.10.5 lookAt differs from Studio for tilted orientations.
-- Use the same right/up/back columns for the preview, the gate sweep and the goal.
function Road.lookAt(eye,target,up)
	local forward=(target-eye).Unit
	local right=forward:Cross(up or V.new(0,1,0))
	if right.Magnitude<1e-6 then
		right=forward:Cross(if math.abs(forward.X)<.9 then V.new(1,0,0) else V.new(0,0,1))
	end
	right=right.Unit
	return CF.fromMatrix(eye,right,right:Cross(forward),-forward)
end
local function pose(a,i)
	return CF.new(a[i],a[i+1],-a[i+2],-a[i+3],-a[i+4],a[i+5],a[i+6]),
		V.new(a[i+7],a[i+8],a[i+9])
end
local function sample(chunk,t)
	local cp=chunk.cp
	local k=math.min(#cp-1, math.floor(t*(#cp-1))+1)
	local f=t*(#cp-1)-k+1
	local a,b,c,d=cp[math.max(1,k-1)],cp[k],cp[k+1],cp[math.min(#cp,k+2)]
	-- Uniform open Catmull-Rom, with repeated endpoints (Curvy.AutoEndTangents).
	local r=c.p-a.p
	local v=a.p*2-b.p*5+c.p*4-d.p
	local w=(b.p-c.p)*3+d.p-a.p
	local p=b.p+(r+(v+w*f)*f)*(f*.5)
	local dir=(r+v*(2*f)+w*(3*f*f)).Unit
	local right=dir:Cross(b.up:Lerp(c.up,f)).Unit
	local up=right:Cross(dir)
	local scale=b.scale+(c.scale-b.scale)*f
	local vertical=b.vertical+(c.vertical-b.vertical)*f
	return {p=p,f=dir,r=right,u=up,scale=scale,vertical=vertical,width=scale*chunk.radius,chunk=chunk,tf=t,
		solid=chunk.solid and t>=chunk.lo-1e-6 and t<=chunk.hi+1e-6}
end
-- Curvy uses single precision for segment selection and evaluates the
-- cubic in double precision. Expanding the polynomial with Vector3
-- rounds each term early. Differencing two such samples amplifies the
-- error at a distance, especially when the car is almost stationary.
local rawFloat=buffer.create(4)
local function single(x)
	buffer.writef32(rawFloat,0,x)
	return buffer.readf32(rawFloat,0)
end
local function scalar(a,b)
	-- The dot product has a single cast on method return.
	return single(a.X*b.X+a.Y*b.Y+a.Z*b.Z)
end
local function component(a,b,c,d,t)
	local cubic=-.5*a+1.5*b-1.5*c+.5*d
	local quadratic=a-2.5*b+2*c-.5*d
	local linear=(c-a)*.5
	return ((cubic*t+quadratic)*t+linear)*t+b
end
local function segment(cp,tf)
	local q=single(math.clamp(tf,0,1)*(#cp-1))
	local k=math.min(#cp-1,math.floor(q)+1)
	return k,q-(k-1)
end
local function evaluate(cp,k,t)
	local a=cp[math.max(1,k-1)].p
	local b,c,d=cp[k].p,cp[k+1].p,cp[math.min(#cp,k+2)].p
	return V.new(component(a.X,b.X,c.X,d.X,t),component(a.Y,b.Y,c.Y,d.Y,t),component(a.Z,b.Z,c.Z,d.Z,t))
end
-- The .01 offset is in local segment units, including at a junction.
local increment=single(.01)
function Road.tangent(frame)
	local cp=frame.chunk.cp
	local k,t=segment(cp,frame.tf)
	local here=frame.segmentPoint or evaluate(cp,k,t)
	local ahead=single(t+increment)
	local delta
	if ahead<=1 then delta=evaluate(cp,k,ahead)-here
	elseif k+1<#cp then delta=evaluate(cp,k+1,ahead-1)-here
	else delta=here-evaluate(cp,k,single(t-increment)) end
	return if delta.Magnitude>1e-6 then delta.Unit else frame.f
end

-- Search the two edges incident to the nearest cached point. A tie
-- chooses the forward one. Convert local progress to TF and back in
-- the same order as Curvy before looking up the up-vector or tangent.
local function project(ch,pos,frame)
	local path=ch.axes
	if not path then return sample(ch,frame.tf),frame.u end
	local best,index=math.huge,1
	for j,entry in path do
		local d=pos-entry.p
		local q=d:Dot(d)
		if q<best then best,index=q,j end
	end
	local err,edge,frac=math.huge,0,0
	for j=math.max(index-1,1),math.min(index,#path-1) do
		local a,b=path[j].p,path[j+1].p
		local d=b-a
		local w=pos-a
		local numerator=scalar(w,d)
		local denominator=scalar(d,d)
		local alpha=if numerator<=0 then 0 elseif numerator>=denominator then 1 else single(numerator/denominator)
		local r=if alpha==1 then pos-b else pos-(a+d*alpha)
		local q=r:Dot(r)
		if q<=err then err,edge,frac=q,j-1,alpha end
	end
	local n=#ch.cp-1
	local granularity=(#path-1)/n
	local step=single(1/granularity)
	local i=math.floor(edge/granularity)
	-- The cached end of a segment and the start of the next coincide.
	-- Nearest search keeps the first copy. If its outgoing edge wins,
	-- the local parameter is a little over 1 *on the previous segment*.
	if i>0 and edge==index-1 and edge==i*granularity then i-=1 end
	local f=single(single((edge-i*granularity)*step)+frac*step)
	local tf=single((i+f)/n)
	local k,t=segment(ch.cp,tf)
	local h=single(t/step)
	local j=math.min(math.floor(h),granularity-1)
	local start=(k-1)*granularity+j+1
	local bank=path[start].up:Lerp(path[start+1].up,math.clamp(h-j,0,1)).Unit
	local guide=sample(ch,tf)
	guide.p=evaluate(ch.cp,k,t)
	guide.segmentPoint=guide.p
	return guide,bank
end

Road.project=project

-- The source first selects chunks by the world bounds of the rendered
-- mesh, padded by 1 unit on X/Z and 11 on Y. In a gap it can still select
-- the previous chunk even though a different centreline is already closer.
local function controls(frame,pos)
	local pieces=frame.chunk.course
	if not pieces then return project(frame.chunk,pos,frame) end
	local best,guide,up=math.huge,nil,nil
	local function visit(ch)
		local g,n=project(ch,pos,frame)
		local d=g.p-pos
		local q=d:Dot(d)
		if q<best then best,guide,up=q,g,n end
	end
	for _,ch in pieces do
		local delta=pos-ch.middle
		local b=ch.half
		if math.abs(delta.X)<=b.X and math.abs(delta.Y)<=b.Y and math.abs(delta.Z)<=b.Z then visit(ch) end
	end
	if not guide then
		for _,ch in pieces do visit(ch) end
	end
	return guide,up
end

function Road.steer(frame,pos)
	local guide,bank=controls(frame,pos)
	local forward=Road.tangent(guide)
	local right=forward:Cross(bank)
	if right.Magnitude>.01 then
		frame.f,frame.r=forward,right.Unit
		frame.u=frame.r:Cross(forward)
		frame.bank,frame.steering=bank,right
	end
	frame.controlTF=guide.tf
	frame.controlChunk=guide.chunk
	frame.controlPoint=guide.p
	return frame
end

-- The fitted ring transform is useful for the old half-profile query,
-- but refitting it changes some low bits. At a fold this can select a
-- completely different separating axis. Decode the authored positions
-- exactly once when constructing a course, with Z reflected as usual.
local function shell(level,section)
	local key="L"..level.."_"..(section-(section-1)%3)
	local page=if game then require(script.Parent.ContactData[key]) else require("./ContactData/"..key)
	return page[section]
end
local function buildStrips(chunk,rows,mesh)
	local tmp=buffer.create(4)
	local raw=mesh and mesh.xyz
	local at=1
	local function nextFloat()
		local a,b,c,d,e=string.byte(raw,at,at+4)
		at+=5
		buffer.writeu32(tmp,0,((((a-35)*85+b-35)*85+c-35)*85+d-35)*85+e-35)
		return buffer.readf32(tmp,0)
	end
	local strips={}
	local radius=#chunk.profile-1
	for i,row in rows do
		local o=V.new(row[2],row[3],-row[4])
		local r=V.new(row[5],row[6],-row[7])
		local u=V.new(row[8],row[9],-row[10])
		local edge={tf=row[1]}
		for j=-radius,radius do
			local v=chunk.profile[1+math.abs(j)]
			edge[j]=o+r*(v[1]*math.sign(j))+u*v[2]
		end
		if mesh then
			local vertices=table.create(#chunk.shell)
			for j=1,#chunk.shell do vertices[j]=V.new(nextFloat(),nextFloat(),-nextFloat()) end
			edge.vertices=vertices
		end
		strips[i]=edge
	end
	if mesh then
		assert(at==#raw+1,"Course mesh ring count")
		chunk.sequence=mesh.order
		chunk.active=mesh.active
	end
	return strips
end
function Road.new(data)
	local self=setmetatable({chunks={},nodes={},items={},boxes={},gates={},length=0,authored=data.surface~=nil,
		level=data.level,light=data.light,colliders={},environment={},rigid=data.surface~=nil},Road)
	for i,a in ipairs(data.chunks) do
		local chunk={id=i,cp={},profile=a.profile,radius=a.profile[#a.profile][1],lo=a.cut[1],hi=a.cut[2],
			shell=a.shell,edges=a.edges,caps=a.caps,material=a.mat,visible=a.visible~=false,solid=a.solid~=false}
		if a.shell then
			chunk.floors={}
			chunk.walls={}
			-- Keep the full perimeter loops. Pairs running left-to-right
			-- face up, the others are sides, ceilings and undersides.
			for _,pair in a.edges do
				local l,r=a.shell[pair[1]],a.shell[pair[2]]
				if r[1]-l[1]>.0001 then
					table.insert(chunk.floors,{pair[1],pair[2],l[1],r[1]})
					chunk.radius=math.max(chunk.radius,math.abs(l[1]),math.abs(r[1]))
				else
					table.insert(chunk.walls,pair)
				end
			end
		end
		if data.surface then chunk.strips=buildStrips(chunk,data.surface[i],a.shell and shell(data.level,i)) end
		local o=V.new(a.origin[1],a.origin[2],-a.origin[3])
		for j,x in ipairs(a.cp) do
			local cf,scale=pose(x,1)
			-- Each knot also occurs in the world-space approximation.
			-- Prefer that sample to a second parent rotation in Luau.
			local axis=a.axes and a.axes[1+(j-1)*((#a.axes-1)/(#a.cp-1))]
			local point=if axis then V.new(axis[1],axis[2],-axis[3]) else cf.Position+o
			table.insert(chunk.cp,{p=point,up=cf.UpVector,scale=scale.X,vertical=scale.Y})
		end
		self.chunks[i]=chunk
		local n=(#a.cp-1)*32
		chunk.start=#self.nodes+1
		chunk.n=n
		for j=0,n do
			local b=sample(chunk,j/n)
			local prev=self.nodes[#self.nodes]
			if prev then self.length+=(prev.p-b.p).Magnitude end
			b.s=self.length
			table.insert(self.nodes,b)
		end
		chunk.spawn=self:atTF(i,a.cut[3])
		if a.axes then
			chunk.axes={}
			for j,v in a.axes do
				chunk.axes[j]={p=V.new(v[1],v[2],-v[3]),up=V.new(v[4],v[5],-v[6])}
			end
			local v=a.launch
			chunk.spawn.p=V.new(v[1],v[2],-v[3])
			chunk.launch=V.new(v[4],v[5],-v[6]).Unit
			local bottom,top=chunk.spawn.p,chunk.spawn.p
			if chunk.strips and chunk.strips[1].vertices then
				bottom=chunk.strips[1].vertices[1]
				top=bottom
				for _,band in chunk.strips do
					for _,vertex in band.vertices do
						bottom=bottom:Min(vertex)
						top=top:Max(vertex)
					end
				end
			end
			chunk.course=self.chunks
			chunk.middle=(top+bottom)*.5
			chunk.half=(top-bottom)*.5+V.new(1,11,1)
		end
		chunk.entry=self:atTF(i,chunk.lo)
		chunk.exit=self:atTF(i,chunk.hi)
	end
	local finish=self.nodes[#self.nodes]
	local dir=V.new(finish.f.X,0,finish.f.Z).Unit
	self.goal=Road.lookAt(finish.p,finish.p+dir)
	if data.goal then
		self.device=pose(data.goal,1)
		-- The device faces the approaching coffin. Keep +s in the
		-- LookVector of the trigger frame, as used by Sim and the camera.
		self.goal=self.device*CF.Angles(0,math.pi,0)
	end
	if data.mill then
		local cf,size=pose(data.mill,1)
		self.mill={cf=cf,size=size,omega=math.rad(data.mill[11])}
	end
	if data.finishBox then
		local cf,size=pose(data.finishBox,1)
		self.trigger={cf=cf,size=size}
	end
	if data.breaker then
		local cf,size=pose(data.breaker,1)
		self.breaker={cf=cf,size=size}
	end
	if data.heart then
		local h=data.heart
		self.heart={pos=V.new(h[1],h[2],-h[3]),radius=h[4]}
	end
	for i,a in ipairs(data.props) do
		local cf,sz=pose(a,4)
		local frame=self:nearest(cf.Position)
		local angle=(i*111.246)%180
		local radius=.8*math.max(sz.X,sz.Z)
		local half=math.max(0,1.75*sz.Y-radius)
		local bob=if a[14] then V.new(a[14],a[15],-a[16]) else V.new(0,1,0)
		self.items[i]={kind=a[1],chunk=a[2],cf=cf,size=sz,s=frame.s,angle=angle,bob=bob,
			radius=radius,half=cf.UpVector*half,bound=math.max(radius+half,sz.Magnitude*.5)+1.18}
	end
	for _,key in ipairs({"boxes","gates"}) do
		for i,a in ipairs(data[key]) do
			local cf,size=pose(a,1)
			local name=if key=="boxes" and data.boxNames then data.boxNames[i] else nil
			table.insert(self[key],{cf=cf,size=size,name=name,radius=size.Magnitude*.5+2,ground=a[11]==10,
				ramp=a[11]==0 and size.Y<1 and size.X>1 and size.Z>1})
		end
	end
	Obstacles.setup(self,data)
	return self
end
function Road:atTF(id,t)
	local chunk=self.chunks[id]
	local f=math.clamp(t,0,1)*chunk.n
	local j=math.min(chunk.n-1,math.floor(f))
	local a,b=self.nodes[chunk.start+j],self.nodes[chunk.start+j+1]
	local poseAt=sample(chunk,t)
	poseAt.s=a.s+(b.s-a.s)*(f-j)
	poseAt.index=chunk.start+j
	return poseAt
end
function Road:at(s)
	local l,r=1,#self.nodes
	while l+1<r do
		local i=math.floor((l+r)/2)
		if self.nodes[i].s<=s then l=i else r=i end
	end
	local p,q=self.nodes[l],self.nodes[r]
	local t=math.clamp((s-p.s)/math.max(q.s-p.s,.0001),0,1)
	return self:atTF(p.chunk.id,p.tf+(q.tf-p.tf)*t)
end
function Road:nearest(pos,guess)
	local best,ix=math.huge,1
	local nodes=self.nodes
	local lo=if guess then math.max(guess-10,1) else 1
	local hi=if guess then math.min(guess+10,#nodes) else #nodes
	for j=lo,hi do
		local d=nodes[j].p-pos
		local d2=d:Dot(d)
		if d2<best then ix=j best=d2 end
	end
	if guess and ((ix==lo and lo>1) or (ix==hi and hi<#nodes)) then return self:nearest(pos) end
	local i=ix
	if (pos-nodes[i].p):Dot(nodes[i].f)<0 then
		if i>1 and nodes[i-1].chunk~=nodes[i].chunk then i-=1 end
		i=math.max(1,i-1)
	elseif i<#nodes and nodes[i+1].chunk~=nodes[i].chunk then i+=1 end
	i=math.min(i,#nodes-1)
	local a,b=nodes[i],nodes[i+1]
	local seg=b.p-a.p
	local alpha=math.clamp((pos-a.p):Dot(seg)/math.max(.000001,seg:Dot(seg)),0,1)
	return self:atTF(a.chunk.id,a.tf+(b.tf-a.tf)*alpha)
end
-- Intersect the local up ray with the actual triangles, including twist and taper.
local function contact(a,b,c,at,up)
	local e1,e2=b-a,c-a
	local n=e1:Cross(e2)
	local d=n:Dot(up)
	if math.abs(d)<1e-8 then return end
	local delta=at-a
	local v=delta:Cross(e2):Dot(up)/d
	if v<-.00001 or v>1.00001 then return end
	local w=e1:Cross(delta):Dot(up)/d
	if w<-.00001 or v+w>1.00001 then return end
	return at-up*(delta:Dot(n)/d),n.Unit*math.sign(d)
end
local function meshSurface(frame,x,idx)
	local strips=frame.chunk.strips
	local l,r=1,#strips
	while l+1<r do
		local mid=math.floor((l+r)*.5)
		if strips[mid].tf<=frame.tf then l=mid else r=mid end
	end
	local at=frame.p+frame.r*x
	local j=if x<0 then 1-idx else idx-2
	local radius=#frame.chunk.profile-1
	for k=0,4 do
		local row=l+(if k%2==0 then k/2 else -(k+1)/2)
		local a,b=strips[row],strips[row+1]
		if not a or not b then continue end
		for h=math.max(-radius,j-1),math.min(radius-1,j+1) do
			local p,n=contact(a[h],b[h],a[h+1],at,frame.u)
			if p then return p,n end
			p,n=contact(b[h],b[h+1],a[h+1],at,frame.u)
			if p then return p,n end
		end
	end
end
local function localBand(strips,t)
	local l,r=1,#strips
	while l+1<r do
		local mid=math.floor((l+r)*.5)
		if strips[mid].tf<=t then l=mid else r=mid end
	end
	return l
end
Road.band=localBand
local function exactSurface(frame,x,height)
	local chunk=frame.chunk
	local strips=chunk.strips
	local band=localBand(strips,frame.tf)
	local at=frame.p+frame.r*x
	local profileX=x/frame.scale
	local best,hit,normal=math.huge,nil,nil
	local y=height or 0
	-- Search the current pair of real rings, then adjacent rings if
	-- banking moves the foot of the ray across a ring boundary.
	for k=0,6 do
		local row=band+(if k%2==0 then k/2 else -(k+1)/2)
		local a,b=strips[row],strips[row+1]
		if not a or not b then continue end
		local prev,nextRow=a.vertices,b.vertices
		for _,edge in chunk.floors do
			if k<5 and (profileX<edge[3]-1.35 or profileX>edge[4]+1.35) then continue end
			local l,r=edge[1],edge[2]
			local p,n=contact(prev[l],nextRow[l],prev[r],at,frame.u)
			if not p then p,n=contact(nextRow[l],nextRow[r],prev[r],at,frame.u) end
			if p then
				local dist=math.abs((p-at):Dot(frame.u)-y)
				if dist<best then hit,normal,best=p,n,dist end
			end
		end
		if hit then return hit,normal,true end
	end
	-- This ray misses the actual road, such as between the two split
	-- tracks. No generated floor should intervene in the subsequent fall.
	return at-frame.u*100,frame.u,false
end
function Road.surface(frame,x,height)
	if frame.chunk.solid==false then return frame.p+frame.r*x-frame.u*100,frame.u,false end
	if frame.chunk.shell and frame.solid then return exactSurface(frame,x,height) end
	local profile=frame.chunk.profile
	local d=math.abs(x)/frame.scale
	for j=2,#profile do
		local b=profile[j]
		if d<=b[1] or j==#profile then
			if frame.chunk.strips and frame.solid and d<=frame.chunk.radius then
				local pos,n=meshSurface(frame,x,j)
				if pos then return pos,n,true end
			end
			local a=profile[j-1]
			local slope=(b[2]-a[2])/(b[1]-a[1])
			local level=(a[2]+(d-a[1])*slope)*(frame.vertical or frame.scale)
			return frame.p+frame.r*x+frame.u*level,(frame.u-frame.r*(math.sign(x)*slope)).Unit
		end
	end
end
return Road
