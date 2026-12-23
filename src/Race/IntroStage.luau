-- The logo sits on a real floor. A ViewportFrame has no point lights or
-- shadow map, so bake the fixed light into the type and project its faces
-- along mainData's directional light. Positions are in reflected metres.
local Assets=game:GetService("AssetService")
local Media=require(script.Parent.Media)
local Stage={}
local V,C,rgb=Vector3.new,CFrame.new,Color3.fromRGB
local sun=V(-.358,-.697,-.621).Unit
local lamp=V(.8574,5.2747,3.4638)
local depth=sun/-sun.Y
-- AxKLogo/axklogo/pyramid, before the export recentered each mesh.
local pivot=V(1.82723677,.698237,.40180048)

function Stage.ink(p,n)
	local light=lamp-p
	local fill=math.max(0,n:Dot(light.Unit))*.61*math.max(0,1-light.Magnitude/14.7142)
	local direct=math.max(0,-sun:Dot(n))
	-- The warm ramp on the front is a function of position, not a single
	-- per-material orange. The side walls keep their own geometric normals.
	local t=math.clamp((p.X+5.5)/12,0,1)
	local front=math.max(0,n.Z)
	local key=math.clamp(direct*.98+fill+.38*front,0,1)
	local lit=rgb(255,212,129):Lerp(rgb(212,172,101),t*t*(3-2*t))
	return rgb(99,79,53):Lerp(lit,key)
end

function Stage.floor(bank)
	-- The packed zigzag still has both colours, but only one code point
	-- separates them. Restore the two greys before texture filtering.
	local info=bank.index.Stage
	local data=bank.media:buffer("Stage")
	local low,high=0xffdcd7db,0xffebe5e9
	for i=0,buffer.len(data)-4,4 do
		buffer.writeu32(data,i,if buffer.readu8(data,i)<237 then low else high)
	end
	bank.media.images.Stage=Media.image(info.w,info.h,data)
end

local function flat(p)
	return p+depth*p.Y
end
local function cast(bank,model,source,desc,spin)
	local mesh=assert(Assets:CreateEditableMesh(),"No memory for logo shadow")
	table.insert(bank.sources,mesh)
	local verts,points={},{}
	local s=desc.step
	local center=V(unpack(desc.center))
	local offset=desc.at
	local normal=mesh:AddNormal(Vector3.yAxis)
	local faceNormals={normal,normal,normal}
	for i=1,desc.nv do
		local p=V(buffer.readi16(source,offset)*s[1],buffer.readi16(source,offset+2)*s[2],buffer.readi16(source,offset+4)*s[3])
		offset+=6
		points[i]=p
		verts[i]=mesh:AddVertex(flat(p+center))
	end
	offset+=desc.nv*(if desc.tint then 2 else 5)
	for _=1,desc.nf do
		local a,b,c=buffer.readu16(source,offset)+1,buffer.readu16(source,offset+2)+1,buffer.readu16(source,offset+4)+1
		offset+=6
		local f=mesh:AddTriangle(verts[a],verts[b],verts[c])
		mesh:SetFaceNormals(f,faceNormals)
	end
	local origin=mesh:GetCenter()
	local part=Assets:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	part.Name=desc.tag.."Shadow"
	part.CFrame=C(origin+V(0,if spin then .009 else .005,0))
	part.Anchored,part.CanCollide,part.CanTouch,part.CanQuery=true,false,false,false
	part.Material=Enum.Material.SmoothPlastic
	part.Color=rgb(118,110,120)
	part.DoubleSided=true
	part.Parent=model
	if spin then
		return function(transform)
			for i,p in points do mesh:SetPosition(verts[i],flat(transform*p)) end
		end
	end
end
local function sky(viewport,ui)
	-- The original shafts are additive volumes behind the lettering. Only
	-- their upper sections and the haze on the horizon enter the fixed lens.
	local function haze(x,w,h,angle,top,bottom)
		local layer=ui("Frame",viewport,{BackgroundColor3=rgb(254,246,255),BorderSizePixel=0,
			Size=UDim2.fromScale(w,h),Position=UDim2.fromScale(x,0),Rotation=angle,ZIndex=2})
		ui("UIGradient",layer,{Transparency=NumberSequence.new(top,bottom),Rotation=90})
	end
	haze(0,1,.21,0,.84,1)
	haze(-.05,.28,.4,10,.87,1)
	haze(.72,.12,.34,10,.94,1)
	haze(.897,.17,.43,10,.9,1)
end
function Stage.mount(bank,viewport,model,ui)
	-- Account for the horizontal delay in the analogue output and leave
	-- overscan at the far edge. This changes neither the lens nor the rig.
	viewport.Size=UDim2.fromScale(1.018,1.018)
	viewport.Position=UDim2.fromScale(-.007,-.007)
	viewport.BackgroundColor3=rgb(220,216,221)
	viewport.Ambient=rgb(255,255,255)
	viewport.LightColor=rgb(0,0,0)
	viewport.LightDirection=sun
	sky(viewport,ui)
	model["Tokyo Branch"].Transparency=.54
	local camera=viewport.CurrentCamera
	local original=camera.CFrame
	-- ShakyCam uses dist=.08, speed=.35, intensity=2 on this camera.
	-- The stored CFrame is the camera 90 ticks into the third card, with
	-- both sine offsets already applied. Recover those phases once.
	local x0,y0=original.X+19.8125553,original.Y-(3.95469046-.51100731)
	local px=math.pi-math.asin(math.clamp(x0/.16,-1,1))
	local py=math.pi-math.asin(math.clamp(y0/.08,-1,1))
	local bytes=bank.media:buffer("Arcane")
	local spinner
	for _,d in bank.index.Arcane.surfaces do
		if d.tag=="axk_text" or d.tag=="pyramid" then
			local ok,value=pcall(cast,bank,model,bytes,d,d.tag=="pyramid")
			if ok and value then spinner=value end
		end
	end
	local faces={}
	local mesh=bank.pyramidMesh
	if mesh then
		for _,face in mesh:GetFaces() do
			table.insert(faces,{mesh:GetNormal(mesh:GetFaceNormals(face)[1]),mesh:GetFaceColors(face)})
		end
		model.pyramid.Color=rgb(255,255,255)
	end
	local arm=C(model.pyramid.Position-pivot)
	return function(t)
		camera.CFrame=original+V(.16*math.sin(px+.7*(t-1.5))-x0,.08*math.sin(py+1.4*(t-1.5))-y0,0)
		local rotation=CFrame.Angles(0,-math.rad(12)*t,0)
		local transform=C(pivot)*rotation*arm
		model.pyramid.CFrame=transform
		if spinner then spinner(transform) end
		for _,face in faces do
			local lit=math.clamp(-rotation:VectorToWorldSpace(face[1]):Dot(sun),0,1)
			local color=rgb(149,122,48):Lerp(rgb(255,207,94),math.sqrt(lit))
			for _,id in face[2] do mesh:SetColor(id,color) end
		end
	end
end
return Stage
