-- Deform the imported skeleton on the same eleven rigid transforms that
-- drive collisions. Different views share the pose, never the colour buffer.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local Impact=if game then require(script.Parent.Impact) else require("./Impact")
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local Sun=if game then require(script.Parent.Sun) else require("./Sun")
local Skin={}

local color=(Color3 or lib.Color3).new
local clamp,max=math.clamp,math.max
local white=color(1,1,1)
local function vectors(row)
	if not row then return end
	local out=table.create(#row/3)
	for i=1,#row,3 do out[#out+1]=V(row[i],row[i+1],row[i+2]) end
	return out
end
-- ViewportFrame interpolates vertex colour after shading. An extra
-- sample halfway along each edge makes the sharp ramp follow the actual
-- interpolated normal. Keep hard edges split and UV islands intact.
function Skin.refine(desc,data,mesh,vertices,normals,colors,flat,image)
	local uv,extra,edges,grain={},{},{},{}
	local size=image.Size
	local bytes=image:ReadPixelsBuffer(Vector2.zero,size)
	local function sample(p)
		local x=math.floor((p.X%1)*size.X)
		local y=math.floor((p.Y%1)*size.Y)
		return buffer.readu8(bytes,(y*size.X+x)*4)/255
	end
	for i=1,desc.nv do
		local at=desc.offset+(i-1)*20
		uv[i]=Vector2.new(buffer.readf32(data,at+12),buffer.readf32(data,at+16))
		grain[i]=sample(uv[i])
	end
	if desc.originalFaces then
		desc.grain,desc.midpoints=grain,nil
		return
	end
	local function mid(a,b)
		local key=math.min(a,b)*65536+max(a,b)
		if edges[key] then return edges[key] end
		local i=#vertices+1
		local p=mesh:GetPosition(vertices[a]):Lerp(mesh:GetPosition(vertices[b]),.5)
		vertices[i]=mesh:AddVertex(p)
		normals[i]=normals[a]
		colors[i]=mesh:AddColor(color((i%256)/255,math.floor(i/256)/255,0),1)
		local q=uv[a]:Lerp(uv[b],.5)
		grain[i]=sample(q)
		edges[key]=i
		extra[#extra+1]={a,b}
		return i
	end
	local function tri(a,b,c)
		local f=mesh:AddTriangle(vertices[a],vertices[b],vertices[c])
		mesh:SetFaceNormals(f,{normals[a],normals[b],normals[c]})
		mesh:SetFaceColors(f,{colors[a],colors[b],colors[c]})
		mesh:SetFaceUVs(f,{flat,flat,flat})
	end
	local index=buffer.readu16
	for i=0,desc.nf-1 do
		local at=desc.offset+20*desc.nv+6*i
		local a,b,c=index(data,at)+1,index(data,at+2)+1,index(data,at+4)+1
		local ab,bc,ca=mid(a,b),mid(b,c),mid(c,a)
		tri(a,ab,ca)
		tri(b,bc,ab)
		tri(c,ca,bc)
		tri(ab,bc,ca)
	end
	desc.midpoints,desc.grain=extra,grain
end

function Skin.bind(mesh,desc,data,weights,normals,bind)
	local center=V(unpack(desc.center))
	assert(#weights==desc.nv,"Invalid skin count")
	local ids,tints,points={},{},{}
	local size=desc.nv+(desc.midpoints and #desc.midpoints or 0)
	for _,id in mesh:GetVertices() do
		-- Temporary colour encodes the source index. Coincident vertices
		-- may have different normals and UVs on opposite sides of a seam.
		local tint=mesh:GetVertexColors(id)[1]
		local key=mesh:GetColor(tint)
		local index=math.round(key.R*255)+256*math.round(key.G*255)
		assert(index>=1 and index<=size and not ids[index],"Skin attributes "..desc.name)
		ids[index],tints[index]=id,tint
		mesh:SetColor(tint,white)
		if index>desc.nv then continue end
		local at=desc.offset+(index-1)*20
		local pos=V(buffer.readf32(data,at),buffer.readf32(data,at+4),buffer.readf32(data,at+8))
		assert((mesh:GetPosition(id)-pos).Magnitude<1e-5,"Unknown vertex in "..desc.name)
		points[index]={point=pos+center,weights=weights[index],bind=bind and vectors(bind[index]),
			normal=normals and V(unpack(normals[index])).Unit}
	end
	assert(#points==desc.nv and #ids==size,"Changed topology in "..desc.name)
	return {mesh=mesh,center=center,points=points,ids=ids,tints=tints,name=desc.name,
		midpoints=desc.midpoints,grain=desc.grain,directions=table.create(desc.nv),
		positions=table.create(size),values=table.create(size)}
end

-- Restore the undeformed template before cloning it for a second player.
-- Fixed mesh copies can renumber vertices, even when the shape is identical.
function Skin.rest(source)
	local points=source.positions
	local tags=source.values
	for i,p in source.points do points[i]=p.point-source.center end
	for j,edge in source.midpoints or {} do
		points[#source.points+j]=points[edge[1]]:Lerp(points[edge[2]],.5)
	end
	for i=1,#source.ids do tags[i]=color((i%256)/255,math.floor(i/256)/255,0) end
	source.mesh:BatchSetValues(source.ids,points)
	source.mesh:BatchSetValues(source.tints,tags)
	source.current=nil
end
function Skin.copy(source,mesh)
	local ids,tints={},{}
	local size=#source.ids
	for _,id in mesh:GetVertices() do
		local tint=mesh:GetVertexColors(id)[1]
		local tag=mesh:GetColor(tint)
		local index=math.round(tag.R*255)+256*math.round(tag.G*255)
		assert(index>=1 and index<=size and not ids[index],"Shared skin IDs")
		ids[index],tints[index]=id,tint
	end
	assert(#ids==size,"Incomplete skin")
	return {mesh=mesh,center=source.center,points=source.points,ids=ids,tints=tints,name=source.name,
		midpoints=source.midpoints,grain=source.grain,directions=table.create(#source.points),
		positions=table.create(size),values=table.create(size)}
end

-- Each inverse bind matrix is applied to its own point and direction
-- before blending. The export groups contributions per rigid body. Only
-- translation needs an extra weight because the two vectors already have it.
function Skin.vertex(frames,p)
	local x,n=V(),V()
	local weights,mix=p.weights,p.bind
	if mix then
		for i=1,#weights,2 do
			local cf=frames[weights[i]]
			x+=cf:VectorToWorldSpace(mix[i])+cf.Position*weights[i+1]
			n+=cf:VectorToWorldSpace(mix[i+1])
		end
	else
		x=Impact.skin(frames,p.point,weights)
		for i=1,#weights,2 do
			n+=frames[weights[i]]:VectorToWorldSpace(p.normal)*weights[i+1]
		end
	end
	return x,if n.Magnitude>.00001 then n.Unit else V(0,1,0)
end

local function simple(n,dir,sun,y)
	local value=max(0,n:Dot(sun))
	local w=Light.stepped(value)
	local rim=Light.rim(n:Dot(dir))
	local gray=(.55+value*.2)*(1-w)+rim
	return color(math.min(1,gray+w),math.min(1,gray),math.min(1,gray+w*y*.93))
end

local function channel(c)
	return math.sqrt(clamp(c,0,1)/3.6)
end

function Skin.pose(skin,rig,sun,camera,position,view,road,env)
	if skin.current==rig and skin.age==rig.age and skin.camera==camera and skin.origin==position then return end
	local transforms=rig.skin or rig.frames
	local eye=camera and camera.Position-position
	local mat=env and env.materials[skin.name]
	local light=mat and road and env.lights[road.level]
	local pass=1
	if light and camera then
		pass=Sun.visible(road.sun,position)
		Light.warm(light,mat.layer)
	end
	local axis=camera and camera.LookVector
	local angle=if view and view.CurrentCamera then view.CurrentCamera.FieldOfView else 50
	local up=camera and camera.UpVector*(.5/math.tan(math.rad(angle)*.5))
	local positions,values,directions=skin.positions,skin.values,skin.directions
	local count=#skin.points
	local distant=eye and eye.Magnitude>13
	for i=1,#skin.ids do
		local x,n
		if i<=count then
			x,n=Skin.vertex(transforms,skin.points[i])
			positions[i]=x-skin.center
			directions[i]=n
		else
			local edge=skin.midpoints[i-count]
			local a,b=edge[1],edge[2]
			positions[i]=positions[a]:Lerp(positions[b],.5)
			if not eye or not sun then continue end
			if distant then values[i]=values[a]:Lerp(values[b],.5) continue end
			local normal=directions[a]+directions[b]
			n=if normal.Magnitude>.0001 then normal.Unit else directions[a]
			x=positions[i]+skin.center
		end
		if not eye or not sun then continue end
		local ray=eye-x
		local dir=if ray.Magnitude>.001 then ray.Unit else -axis
		local y=clamp(.5-ray:Dot(up)/max(.001,-ray:Dot(axis)),0,1)
		if light then
			local rgb=Light.bone(light,mat,n,dir,sun,y,pass,if skin.grain then skin.grain[i] else .812)
			values[i]=color(channel(rgb.X),channel(rgb.Y),channel(rgb.Z))
		else
			values[i]=simple(n,dir,sun,y)
		end
	end
	if game then
		skin.mesh:BatchSetValues(skin.ids,positions)
		if eye and sun then skin.mesh:BatchSetValues(skin.tints,values) end
	else
		for i,id in skin.ids do
			skin.mesh:SetPosition(id,positions[i])
			if eye and sun then skin.mesh:SetColor(skin.tints[i],values[i]) end
		end
	end
	skin.current,skin.age,skin.camera,skin.origin=rig,rig.age,camera,position
end
return Skin
