-- Standard/Cool, resources:21 and :26. The two materials sample the same
-- stepped ramp at the Disney diffuse response divided by .6. Light replaces the screen-space gradient with
-- textured diffuse. Every socket has its own orientation relative to the sun.
local Cool=require(script.Parent.StandardCool)
local Pad={}
local V,U,rgb=Vector3.new,Vector2.new,Color3.new
local max,clamp,cos,sin=math.max,math.clamp,math.cos,math.sin
local white=rgb(1,1,1)
local flat=.6499646902084351/1.1461130380630493

-- Depth in a light-space square spanning 3.2 local units.
function Pad.depth(record,stream,offset)
	local bytes=buffer.create(4096)
	buffer.copy(bytes,0,stream,offset+record[2],4096)
	return {z=bytes,x=V(record[3],record[4],record[5]),y=V(record[6],record[7],record[8]),
		sun=V(record[9],record[10],record[11])}
end
function Pad.blocked(d,q)
	if not d then return false end
	local u,v=math.floor(q:Dot(d.x)*20+32),math.floor(q:Dot(d.y)*20+32)
	if u<0 or u>63 or v<0 or v>63 then return false end
	-- Bias only receiver depth, just enough to reject its own contact.
	return buffer.readu8(d.z,u+64*v)>132+q:Dot(d.sun)*64
end

-- Colour attributes identify indivisible texture patches. Never move just
-- one corner of a hand to a different half of its atlas.
function Pad.bind(pad,part,mesh,hands)
	local batches,ordered={},{}
	for _,face in mesh:GetFaces() do
		local color=mesh:GetFaceColors(face)[1]
		local b=batches[color]
		if not b then
			b={n=Vector3.zero,p=Vector3.zero,vertices={},count=0,tex={},dark={},base={}}
			batches[color]=b
			table.insert(ordered,b)
			b.color=color
		end
		local vs,ns=mesh:GetFaceVertices(face),mesh:GetFaceNormals(face)
		for j,id in mesh:GetFaceUVs(face) do
			local v=vs[j]
			if b.vertices[v] then continue end
			local pos=mesh:GetPosition(v)
			local n=mesh:GetNormal(ns[j])
			local uv=mesh:GetUV(id)
			b.vertices[v]={p=pos,n=n,id=ns[j]}
			b.n+=n
			b.p+=pos
			b.count+=1
			table.insert(b.tex,id)
			table.insert(b.base,uv)
			table.insert(b.dark,if hands then uv+U(.5,0) else U(.5,.96875))
		end
	end
	local channel={mesh=mesh,parts=ordered,ids={},values={},center=part.Position,uvIds={},uvs={}}
	for i,b in ordered do
		b.p/=b.count
		b.n=if b.n.Magnitude>.0001 then b.n.Unit else Vector3.yAxis
		channel.ids[i]=b.color
		if not hands then b.vertices=nil end
	end
	if hands then
		assert(#ordered==14,"hand topology")
		-- Mesh IDs may be reordered or shared by the fixed-size copy.
		-- Build one stream per attribute, once, across all seven cards.
		local vertices,normals={},{}
		local vi,ni,points,dirs={},{},{},{}
		for _,b in ordered do
			for id,v in b.vertices do
				if not vertices[id] then
					vi[#vi+1],points[#points+1],vertices[id]=id,v.p,true
				end
				if not normals[v.id] then
					ni[#ni+1],dirs[#dirs+1],normals[v.id]=v.id,v.n,true
				end
			end
			b.vertices=nil
		end
		channel.vi,channel.ni,channel.points,channel.dirs=vi,ni,points,dirs
		channel.positions,channel.normals=table.create(#vi),table.create(#ni)
		pad.hands=channel
	else
		assert(#ordered==492,"pad topology")
		pad.body=channel
	end
end

local function flip(ch,b,dark)
	if b.shadow==dark then return end
	local first=b.shadow==nil
	b.shadow=dark
	if first and not dark then return end
	local at=#ch.uvIds+1
	table.move(b.tex,1,#b.tex,at,ch.uvIds)
	table.move(if dark then b.dark else b.base,1,#b.tex,at,ch.uvs)
end
local function commit(ch)
	if #ch.uvIds==0 then return end
	ch.mesh:BatchSetValues(ch.uvIds,ch.uvs)
	table.clear(ch.uvIds)
	table.clear(ch.uvs)
end

-- A scaled Transform rotates positions by S R S^-1 and normals by the
-- inverse transpose. The seven two-sided cards retain their bent fingertips.
local function spin(p,c,s)
	return V(p.X,p.Y*c+p.Z*(s/flat),p.Z*c-p.Y*(s*flat))
end
local function normal(n,c,s)
	return V(n.X,n.Y*c+n.Z*(s*flat),n.Z*c-n.Y*(s/flat)).Unit
end
-- Both materials have _Glossiness = 0. The point-sampled map in
-- sharedassets1:17 is white through texel 20. At grazing angles the
-- light and eye can put the same face on opposite sides of that edge.
local function shaded(nl,nv,lv)
	return Cool.stepped(Cool.diffuse(nl,nv,lv,1))>0
end
local function tint(y,rim,arm)
	if arm then
		return rgb(math.min(1,.1173+.22785*y+rim),math.min(1,.03352+.18837*y+rim),math.min(1,.14706+.69118*y+rim))
	end
	return rgb(math.min(1,.125+.83889*y+rim),.34559*y+rim,math.min(1,y+rim))
end
local function yOf(q,cam,factor)
	return clamp(.5+q:Dot(cam.UpVector)*factor/max(.08,q:Dot(cam.LookVector)),0,1)
end
local function hands(ch,time,cam,sun,factor,scale,field)
	local a=math.rad(230)*time
	local c,s=cos(a),sin(a)
	local mesh=ch.mesh
	for i,p in ch.points do ch.positions[i]=spin(p,c,s) end
	for i,n in ch.dirs do ch.normals[i]=normal(n,c,s) end
	mesh:BatchSetValues(ch.vi,ch.positions)
	mesh:BatchSetValues(ch.ni,ch.normals)
	for i,b in ch.parts do
		local n=normal(b.n,c,s)
		local p=ch.center+spin(b.p,c,s)
		local q=p*scale-cam.Position
		local toward=-q.Unit
		local nd,nv=n:Dot(sun),n:Dot(toward)
		local dark=shaded(nd,nv,toward:Dot(sun)) or Pad.blocked(field,p)
		local rim=Cool.rim(nv)
		flip(ch,b,dark)
		if dark then
			ch.values[i]=tint(yOf(q,cam,factor),rim,true)
		else
			local l=math.min(1,.64+.36*nd+rim)
			ch.values[i]=rgb(l,l,l)
		end
	end
	commit(ch)
	mesh:BatchSetValues(ch.ids,ch.values)
end
local function base(ch,cam,sun,factor,scale,field)
	-- Fixed faces outside the possible diffuse interval need no
	-- per-camera light test. A change of socket or sun invalidates those
	-- bounds. Screen height and rim still follow each view independently.
	local change=ch.sun~=sun or ch.field~=field or ch.scale~=scale
	if change then
		ch.sun,ch.field,ch.scale=sun,field,scale
		local dynamic={}
		for i,b in ch.parts do
			local p=ch.center+b.p
			local nl=b.n:Dot(sun)
			b.nl=nl
			b.always=nl<=0 or Pad.blocked(field,p) or shaded(nl,0,1)
			if not b.always and not shaded(nl,0,-1) then
				flip(ch,b,false)
				ch.values[i]=white
			else
				b.socket=p*scale
				dynamic[#dynamic+1]=i
			end
		end
		ch.dynamic=dynamic
	end
	local eye,up,axis=cam.Position,cam.UpVector,cam.LookVector
	for _,i in ch.dynamic do
		local b=ch.parts[i]
		local q=b.socket-eye
		local dir=-q.Unit
		local nv=b.n:Dot(dir)
		local dark=b.always or shaded(b.nl,nv,dir:Dot(sun))
		flip(ch,b,dark)
		if dark then
			local y=clamp(.5+q:Dot(up)*factor/max(.08,q:Dot(axis)),0,1)
			ch.values[i]=tint(y,.07*Cool.rim(nv),false)
		else
			ch.values[i]=white
		end
	end
	commit(ch)
	if change or #ch.dynamic>0 then ch.mesh:BatchSetValues(ch.ids,ch.values) end
end
function Pad.draw(pad,item,time,cam,sun,factor)
	local distance=(cam.Position-item.cf.Position).Magnitude
	-- Under memory pressure two cameras may share their colour handles.
	-- In that fallback only, prefer whichever is closer to this socket.
	if pad.time==time and distance>=pad.distance then return end
	local view=item.cf:ToObjectSpace(cam)
	local light=item.cf:VectorToObjectSpace(sun)
	local was=pad.distance
	pad.distance,pad.time=distance,time
	if distance>58 and pad.next and time>=pad.next-.15 and time<pad.next then return end
	pad.next=time+.05
	hands(pad.hands,time,view,light,factor,item.size,pad.field)
	if not pad.last or time<pad.last or time-pad.last>=(if distance<24 then 1/45 else .15)
		or (was and distance<was-1) or (pad.eye-view.Position).Magnitude>1.5 then
		base(pad.body,view,light,factor,item.size,pad.field)
		pad.last,pad.eye=time,view.Position
	end
end
return Pad
