-- PhoneStencilMask in VapeScene. Both albedo levels of the zigzag
-- are lit independently. The upper mesh carries the DXT edge coverage.
local Assets=game:GetService("AssetService")
local Motion=require(script.Parent.HandsetMotion)
local Sky=require(script.Parent.PhoneSky)
local Panel={}
Panel.__index=Panel
local V,Q,C=Vector3.new,Vector2.new,CFrame.new
local nx,ny=10,16
local count=(nx+1)*(ny+1)
local width,height=.46122*1.023,.807121*1.017
local function point(i,j)
	return V(width*(2*i/nx-1),height*(1-2*j/ny),0)
end
local points=table.create(count)
for j=0,ny do
	for i=0,nx do points[i+j*(nx+1)+1]=point(i,j) end
end
local function paint(mesh,depth)
	local ids,uv={},{}
	local normal=mesh:AddNormal(V(0,0,-1))
	local colors={}
	for j=0,ny do
		for i=0,nx do
			local k=i+j*(nx+1)+1
			ids[k]=mesh:AddVertex((points[k]+V(0,0,if i==0 or i==nx then .0021 else 0))*depth)
			uv[k]=mesh:AddUV(Q(i/nx,j/ny))
			colors[k]=mesh:AddColor(Color3.fromRGB(k%256,math.floor(k/256),0),1)
		end
	end
	local function patch(i,j,k)
		local id=mesh:AddTriangle(ids[i],ids[j],ids[k])
		mesh:SetFaceNormals(id,{normal,normal,normal})
		mesh:SetFaceUVs(id,{uv[i],uv[j],uv[k]})
		mesh:SetFaceColors(id,{colors[i],colors[j],colors[k]})
	end
	for j=0,ny-1 do
		for i=0,nx-1 do
			local k=i+j*(nx+1)+1
			patch(k,k+1,k+nx+1)
			patch(k+nx+1,k+1,k+nx+2)
		end
	end
	mesh:RemoveUnused()
	return assert(Assets:CreateEditableMeshAsync(Content.fromObject(mesh),{FixedSize=true}),"glass mesh limit")
end
local function surface(bank,view,depth,ink)
	local builder=assert(Assets:CreateEditableMesh(),"glass builder limit")
	local ok,mesh=pcall(paint,builder,depth)
	builder:Destroy()
	if not ok then error(mesh) end
	table.insert(bank.sources,mesh)
	local p=Assets:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	p.Name=if ink then "Pattern" else "Glass"
	p.Anchored=true
	p.CanCollide,p.CanTouch,p.CanQuery,p.CastShadow=false,false,false,false
	p.Material=Enum.Material.SmoothPlastic
	p.Color=Color3.new(1,1,1)
	if ink then
		p.TextureContent=Content.fromObject(bank:image("Wallpaper"))
		p.Transparency=.001 -- sample the texture alpha in the viewport
	end
	p.Parent=view
	local ids,colors=table.create(count),table.create(count)
	for _,id in mesh:GetUVs() do
		local t=mesh:GetUV(id)
		ids[math.round(t.X*nx)+math.round(t.Y*ny)*(nx+1)+1]=id
	end
	for _,id in mesh:GetColors() do
		local c=mesh:GetColor(id)
		local i=math.round(c.R*255)+math.round(c.G*255)*256
		if i>0 then colors[i]=id end
	end
	for i=1,count do assert(ids[i] and colors[i],"phone stencil grid") end
	return {part=p,depth=depth,mesh=mesh,normal=mesh:GetNormals()[1],ids=ids,colors=colors,lit=table.create(count)}
end

function Panel.new(bank,view)
	local info=bank.index.PhoneWorld
	local pass=bank.paint or require(script.Parent.BarLight).new(bank,1)
	return setmetatable({base=surface(bank,view,.474,false),ink=surface(bank,view,.472,true),
		out=table.create(count),info=info,sky=Sky.new(info,pass)},Panel)
end
local clamp=math.clamp
local function color(c)
	return Color3.new(clamp(c.X,0,1),clamp(c.Y,0,1),clamp(c.Z,0,1))
end
local function place(layer,center,eye,sun)
	local frame=eye*(center.Rotation+center.Position*layer.depth)
	layer.part.CFrame=frame
	layer.mesh:SetNormal(layer.normal,-frame:VectorToObjectSpace(sun))
end
function Panel:draw(center,eye,t,sun,lens)
	local base,ink,sky=self.base,self.ink,self.sky
	local light=lens:VectorToWorldSpace(eye:VectorToObjectSpace(sun))
	place(base,center,lens,light)
	place(ink,center,lens,light)
	if center.Z>0 or math.abs(center.Y)>.94-.53*center.Z then return end
	local du,dv=Motion.offset(self.info,t)
	sky:eye(eye.Position)
	local out=self.out
	local anchor
	for i,p in points do
		local localRay=center*p
		local world=eye:VectorToWorldSpace(localRay)
		local u,v,n=sky:trace(world)
		-- Keep the fractional seam at the original azimuth. Never
		-- interpolate 19 tiles through one cell at a wrap.
		anchor=anchor or u
		local span=self.info.tiles[1]
		if math.abs(u-anchor)>span*.5 then u+=math.ceil(span)*math.sign(anchor-u) end
		out[i]=Q(u+du,v+dv)
		local a,b=sky:shade(localRay,world,n)
		base.lit[i],ink.lit[i]=color(a),color(b)
	end
	ink.mesh:BatchSetValues(ink.ids,out)
	ink.mesh:BatchSetValues(ink.colors,ink.lit)
	base.mesh:BatchSetValues(base.colors,base.lit)
end
return Panel
