-- The logo sits on a real floor. A ViewportFrame has no point lights or
-- shadow map, so bake the fixed light into the type and project its faces
-- along mainData's directional light. Positions are in reflected metres.
local Assets=game:GetService("AssetService")
local Media=require(script.Parent.Media)
local Stage={}
local V,C,rgb=Vector3.new,CFrame.new,Color3.fromRGB
local sun=V(-.358,-.697,-.621).Unit
local lamp=V(.8574,5.2747,3.4638)
local range=14.7142
local depth=sun/-sun.Y
-- AxKLogo/axklogo/pyramid, before the export recentered each mesh.
local pivot=V(1.82723677,.698237,.40180048)

function Stage.ink(p,n)
	local light=lamp-p
	local fill=math.max(0,n:Dot(light.Unit))*.61*math.max(0,1-light.Magnitude/range)
	local direct=math.max(0,-sun:Dot(n))
	-- The warm ramp on the front is a function of position, not a single
	-- per-material orange. The side walls keep their own geometric normals.
	local t=math.clamp((p.X+5.5)/12,0,1)
	local front=math.max(0,n.Z)
	local key=math.clamp(direct*.98+fill+.38*front,0,1)
	local lit=rgb(255,211,125):Lerp(rgb(211,171,99),t*t*(3-2*t))
	return rgb(70,58,72):Lerp(rgb(129,102,56),math.clamp((p.Z-.436)/.266,0,1)):Lerp(lit,key)
end

function Stage.floor(bank)
	-- The packed zigzag still has both colours, but only one code point
	-- separates them. Restore the two greys before texture filtering.
	local info=bank.index.Stage
	local data=bank.media:buffer("Stage")
	local low,high=0xfff5f3f5,0xffffffff
	for i=0,buffer.len(data)-4,4 do
		buffer.writeu32(data,i,if buffer.readu8(data,i)<237 then low else high)
	end
	bank.media.images.Stage=Media.image(info.w,info.h,data)
end

-- The six faces at the centre of Ground are over 80 m wide. Split
-- only these, preserving their boundary, winding and texture coordinates.
-- All lighting is static. No extra image, mesh instance or work per frame.
function Stage.lightFloor(mesh)
	local up=mesh:AddNormal(Vector3.yAxis)
	local normals={up,up,up}
	local nearTint,farTint=rgb(229,226,230),rgb(225,223,227)
	local far=mesh:AddColor(farTint,1)
	local function sample(p,uv)
		local r=lamp-p
		local falloff=math.max(0,(range^2-r:Dot(r))/(range^2-lamp.Y^2))
		local light=math.min(1,falloff*(lamp.Y/r.Magnitude)^2*1.13)
		local fade=math.clamp((p.Magnitude-22)/60,0,1)
		local base=nearTint:Lerp(farTint,fade)
		local tint=base:Lerp(rgb(255,255,255),light)
		return {mesh:AddVertex(p),mesh:AddUV(uv),mesh:AddColor(tint,1)}
	end
	local function tri(a,b,c)
		local id=mesh:AddTriangle(a[1],b[1],c[1])
		mesh:SetFaceUVs(id,{a[2],b[2],c[2]})
		mesh:SetFaceNormals(id,normals)
		mesh:SetFaceColors(id,{a[3],b[3],c[3]})
	end
	for _,face in mesh:GetFaces() do
		local ids=mesh:GetFaceVertices(face)
		local uv=mesh:GetFaceUVs(face)
		local mid
		for j,id in ids do
			if mesh:GetPosition(id).Magnitude<.01 then mid=j end
		end
		if not mid then
			mesh:SetFaceColors(face,{far,far,far})
			continue
		end
		local a,b=mid%3+1,(mid+1)%3+1
		local p,x,y=mesh:GetPosition(ids[mid]),mesh:GetPosition(ids[a]),mesh:GetPosition(ids[b])
		local o,u,v=mesh:GetUV(uv[mid]),mesh:GetUV(uv[a]),mesh:GetUV(uv[b])
		local tip=sample(p,o)
		local prev
		for _,t in {.014,.029,.047,.069,.098,.14,.2,.42} do
			local row={}
			for k=0,4 do
				row[k]=sample(p:Lerp(x:Lerp(y,k/4),t),o:Lerp(u:Lerp(v,k/4),t))
				if k>0 then
					tri(if prev then prev[k-1] else tip,row[k-1],row[k])
					if prev then tri(prev[k-1],row[k],prev[k]) end
				end
			end
			prev=row
		end
		-- Keep the entire outer edge intact where it meets the original grid.
		local start,finish={ids[a],uv[a],far},{ids[b],uv[b],far}
		for k=1,4 do tri(prev[k-1],if k<=2 then start else finish,prev[k]) end
		tri(prev[2],start,finish)
		mesh:RemoveFace(face)
	end
end

local function flat(p)
	return p+depth*p.Y
end
-- On the front/air boundary the lagging chroma extends rightward
-- beyond the front of the type. Interpolate the 22-tap step response
-- across those side-wall edges. The camera translates without rotating.
local function edgeStrip(mesh,camera,spin)
	local signal=require(script.Parent.VideoSignal)
	local lumaDelay=signal.delay(1)
	local normal=mesh:AddNormal(-camera.LookVector)
	local normals={normal,normal,normal}
	-- Place the tail behind the opaque front so the next letter
	-- occludes it. The source gate has a 1.62 aspect ratio.
	local axis=camera.RightVector/1.62+camera.LookVector
	local unit=2*math.tan(math.rad(8))/signal.lines
	local cuts={0,3,8,16}
	local inks={}
	for i,delay in cuts do
		local _,c=signal.step(lumaDelay+delay,1)
		inks[i]=mesh:AddColor(rgb(255,225,151),math.max(0,1-c))
	end
	local function tri(a,b,c,i,j,k)
		local id=mesh:AddTriangle(a,b,c)
		mesh:SetFaceNormals(id,normals)
		mesh:SetFaceColors(id,{inks[i],inks[j],inks[k]})
	end
	local left,right
	if spin then left,right={},{} end
	return function(a,b)
		if math.abs(a.Y-b.Y)<.002 then return end
		local pixel=axis*(unit*camera.LookVector:Dot((a+b)*.5-camera.Position))
		if left and left[1] then
			for i,offset in cuts do
				mesh:SetPosition(left[i],a+pixel*offset)
				mesh:SetPosition(right[i],b+pixel*offset)
			end
			return
		end
		local lastA,lastB
		for i,offset in cuts do
			local u=mesh:AddVertex(a+pixel*offset)
			local v=mesh:AddVertex(b+pixel*offset)
			if left then left[i],right[i]=u,v end
			if lastA then
				tri(lastA,lastB,v,i-1,i-1,i)
				tri(lastA,v,u,i-1,i,i)
			end
			lastA,lastB=u,v
		end
	end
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
	local shade=mesh:AddColor(rgb(127,122,141),1)
	local tone={shade,shade,shade}
	local camera=C(unpack(bank.index.Arcane.camera))
	local fringe=edgeStrip(mesh,camera,spin)
	if spin then fringe(pivot+Vector3.yAxis,pivot) end
	for i=1,desc.nv do
		local p=V(buffer.readi16(source,offset)*s[1],buffer.readi16(source,offset+2)*s[2],buffer.readi16(source,offset+4)*s[3])
		offset+=6
		points[i]=p
		verts[i]=mesh:AddVertex(flat(p+center))
	end
	local normalsAt=offset
	offset+=desc.nv*(if desc.tint then 2 else 5)
	for _=1,desc.nf do
		local a,b,c=buffer.readu16(source,offset)+1,buffer.readu16(source,offset+2)+1,buffer.readu16(source,offset+4)+1
		offset+=6
		local f=mesh:AddTriangle(verts[a],verts[b],verts[c])
		mesh:SetFaceNormals(f,faceNormals)
		mesh:SetFaceColors(f,tone)
		-- An extruded side has one triangle with two vertices on
		-- the front plane. Only a right-facing wall trails the signal.
		if not spin and buffer.readi8(source,normalsAt+2*(a-1))>0 then
			local p,q,r=points[a],points[b],points[c]
			if p.Z<0 then p,q,r=q,r,p elseif q.Z<0 then p,q,r=r,p,q end
			if p.Z>0 and q.Z>0 and r.Z<0 then fringe(p+center,q+center) end
		end
	end
	-- Each vertex was written in world space. MeshPart uses the mesh origin.
	local part=Assets:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	part.Name=desc.tag.."Shadow"
	part.CFrame=C(0,if spin then .009 else .005,0)
	-- A nonzero transparency enables vertex alpha in a ViewportFrame.
	part.Transparency=.01
	part.Anchored,part.CanCollide,part.CanTouch,part.CanQuery=true,false,false,false
	part.Material=Enum.Material.SmoothPlastic
	part.Color=rgb(255,255,255)
	part.DoubleSided=true
	part.Parent=model
	if spin then
		return function(transform,lens)
			local peak,corner
			local maxX=-math.huge
			for i,p in points do
				local v=transform*p
				mesh:SetPosition(verts[i],flat(v))
				if p.Y>0 then peak=v else
					local localPoint=lens:PointToObjectSpace(v)
					local x=-localPoint.X/localPoint.Z
					if x>maxX then maxX,corner=x,v end
				end
			end
			fringe(peak,corner)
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
	-- EditableImage does not provide the source mip chain. At a grazing
	-- angle a chevron repeats inside a single pixel. Blend that band
	-- toward the stage's average, above the top of the lettering.
	local mist=ui("Frame",viewport,{Name="Horizon",BackgroundColor3=rgb(220,216,221),BorderSizePixel=0,ZIndex=2})
	local key=NumberSequenceKeypoint.new
	ui("UIGradient",mist,{Rotation=90,Transparency=NumberSequence.new({
		key(0,1),key(.26,.10),key(.49,.27),key(.8,.66),key(1,1)
	})})
	return mist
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
	local mist=sky(viewport,ui)
	local lastFov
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
			local mark=#bank.sources
			local ok,value=pcall(cast,bank,model,bytes,d,d.tag=="pyramid")
			if not ok then
				-- Keep the logo usable on a device that cannot fit a shadow.
				while #bank.sources>mark do table.remove(bank.sources):Destroy() end
			elseif value then spinner=value end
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
		local fov=camera.FieldOfView
		if fov~=lastFov then
			lastFov=fov
			local scale=.5/math.tan(math.rad(fov/2))
			mist.Position=UDim2.fromScale(0,.5-.082*scale)
			mist.Size=UDim2.fromScale(1,.027*scale)
		end
		camera.CFrame=original+V(.16*math.sin(px+.7*(t-1.5))-x0,.08*math.sin(py+1.4*(t-1.5))-y0,0)
		local rotation=CFrame.Angles(0,-math.rad(12)*t,0)
		local transform=C(pivot)*rotation*arm
		model.pyramid.CFrame=transform
		if spinner then spinner(transform,camera.CFrame) end
		-- Soften the highlight at grazing angles as the next face turns in.
		local toLens=(camera.CFrame.Position-pivot).Unit
		for _,face in faces do
			local n=rotation:VectorToWorldSpace(face[1])
			local facing=math.max(0,n:Dot(toLens))
			local lit=math.clamp(math.sqrt(math.max(0,-n:Dot(sun)))*(.13+1.25*facing),0,1)
			local color=rgb(134,110,37):Lerp(rgb(255,206,90),lit)
			for _,id in face[2] do mesh:SetColor(id,color) end
		end
	end
end
return Stage
