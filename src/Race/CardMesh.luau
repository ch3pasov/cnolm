-- The builder has a very large fixed reservation even for one triangle.
-- Keep only a fixed-size mesh alive per particle system. Positions change
-- each frame. Frames for animated sheets own four UV ids per quad.
local service=game:GetService("AssetService")
local V,U=Vector3.new,Vector2.new
local function freeze(mesh,count,normal,split)
	local function strip(top,bottom)
		return mesh:AddUV(U(0,bottom)),mesh:AddUV(U(1,bottom)),mesh:AddUV(U(1,top)),mesh:AddUV(U(0,top))
	end
	local animated=split=="frames"
	local bl,br,tr,tl=strip(0,if split then .5 else 1)
	local n=mesh:AddNormal(normal)
	local function face(a,b,c,uv,color)
		local id=mesh:AddTriangle(a,b,c)
		mesh:SetFaceUVs(id,uv)
		mesh:SetFaceNormals(id,{n,n,n})
		mesh:SetFaceColors(id,{color,color,color})
	end
	for i=1,count do
		if animated then
			-- Unique initial corners survive the fixed-topology conversion.
			bl,br,tr,tl=strip((i-.99)/count,(i-.01)/count)
		elseif split and i==split+1 then
			bl,br,tr,tl=strip(.5,1)
		end
		local z=64*(i-1)/(count-1)-32
		local a=mesh:AddVertex(V(-32,-32,z))
		local b=mesh:AddVertex(V(32,-32,z))
		local c=mesh:AddVertex(V(32,32,z))
		local d=mesh:AddVertex(V(-32,32,z))
		local color=mesh:AddColor(Color3.fromRGB(i%256,math.floor(i/256),1),1)
		face(a,b,c,{bl,br,tr},color)
		face(c,d,a,{tr,tl,bl},color)
	end
	mesh:RemoveUnused()
	return assert(service:CreateEditableMeshAsync(Content.fromObject(mesh),{FixedSize=true}),"Fixed particle budget")
end

local function resolve(mesh,count,frames)
	-- Reindex from topology. Stable IDs of the builder need not survive
	-- conversion and the mesh service may reorder individual triangles.
	local ids,colors,found={},{},{}
	local sheet=if frames then {} else nil
	for _,face in mesh:GetFaces() do
		local color=mesh:GetFaceColors(face)[1]
		local vs=mesh:GetFaceVertices(face)
		local us=if frames then mesh:GetFaceUVs(face) else nil
		-- The centre seam of the two-region mist atlas has V=.5 on
		-- both sides. Identify corners from the unposed grid instead.
		for j,id in vs do
			local p=mesh:GetPosition(id)
			local i=1+math.round((p.Z+32)*(count-1)/64)
			local corner=if p.Y<0 then (if p.X>0 then 2 else 1) else (if p.X>0 then 3 else 4)
			ids[4*(i-1)+corner]=vs[j]
			if sheet then sheet[4*(i-1)+corner]=us[j] end
			assert(not found[color] or found[color]==i,"Particle colour merged")
			found[color],colors[i]=i,color
		end
	end
	assert(#ids==4*count and #colors==count,"Incomplete particle mesh")
	if sheet then assert(#sheet==4*count and #mesh:GetUVs()==#sheet,"Particle UV merge") end
	return ids,colors,sheet
end
local function build(count,normal,split)
	local builder=assert(service:CreateEditableMesh(),"Particle mesh budget")
	local ok,mesh=pcall(freeze,builder,count,normal,split)
	builder:Destroy()
	if not ok then error(mesh) end
	return mesh
end

-- Vapour is used on every track. Reserve its unmodified topology before
-- any racing scenery is loaded. Avoid a variable builder per split view.
local seeds={}
return function(count,normal,prime,split)
	local frames=split=="frames"
	local key=if frames then -count else count
	local seed=(not split or frames) and seeds[key]
	if prime then
		if not seed then seeds[key]={count=count,normal=normal,mesh=build(count,normal,split)} end
		return
	end
	local mesh
	if seed and count==seed.count and normal==seed.normal then
		mesh=assert(service:CreateEditableMeshAsync(Content.fromObject(seed.mesh),{FixedSize=true}),"Particle copy budget")
	else mesh=build(count,normal,split) end
	local bound,ids,colors,sheet=pcall(resolve,mesh,count,frames)
	if not bound then mesh:Destroy() error(ids) end
	return mesh,ids,colors,sheet
end
