-- A fixed pool of small quads carries the held scanlines of the road and supports.
-- Sharing the main viewport keeps the lane, pointer and rider on the
-- same presentation tick. The ordinary mesh owns all collision data.
local assets=game:GetService("AssetService")
local V,U=Vector3.new,Vector2.new
local Lines={}
Lines.__index=Lines
local capacity=192
local seeds={}
local function freeze(b,capacity)
	local function edge(i,x)
		local n=2*i+(if x>0 then 1 else 0)
		local normal=b:AddNormal(V(n%24-12,math.floor(n/24)-8,16).Unit)
		local color=b:AddColor(Color3.fromRGB(n%256,math.floor(n/256),1),1)
		local function v(y)
			local pos=b:AddVertex(V(x,y,i*64/(capacity-1)-32))
			local uv=b:AddUV(U(if x>0 then 1 else 0,(i+(if y>0 then .25 else .75))/capacity))
			return {pos,normal,color,uv}
		end
		return v(-32),v(32)
	end
	local function tri(x,y,z)
		local f=b:AddTriangle(x[1],y[1],z[1])
		b:SetFaceNormals(f,{x[2],y[2],z[2]})
		b:SetFaceColors(f,{x[3],y[3],z[3]})
		b:SetFaceUVs(f,{x[4],y[4],z[4]})
	end
	for i=0,capacity-1 do
		local a,d=edge(i,-32)
		local b,c=edge(i,32)
		tri(a,b,c)
		tri(c,d,a)
	end
	b:RemoveUnused()
	return assert(assets:CreateEditableMeshAsync(Content.fromObject(b),{FixedSize=true}),"line template budget")
end
function Lines.prime(limit)
	limit=limit or capacity
	if seeds[limit] then return seeds[limit] end
	local b=assert(assets:CreateEditableMesh(),"line builder budget")
	local ok,fixed=pcall(freeze,b,limit)
	b:Destroy()
	if not ok then error(fixed) end
	seeds[limit]=fixed
	return fixed
end
local function allocate(self)
	local capacity=self.limit
	local seed=Lines.prime(capacity)
	local mesh=assert(assets:CreateEditableMeshAsync(Content.fromObject(seed),{FixedSize=true}),"line copy budget")
	self.mesh=mesh
	local vi,ni,ci,ui={},{},{},{}
	for _,f in mesh:GetFaces() do
		local normal,color,uv=mesh:GetFaceNormals(f),mesh:GetFaceColors(f),mesh:GetFaceUVs(f)
		for j,id in mesh:GetFaceVertices(f) do
			local p=mesh:GetPosition(id)
			local i=math.round((p.Z+32)*(capacity-1)/64)
			local right=if p.X>0 then 2 else 1
			local k=i*4+(if p.Y>0 then 5-right else right)
			vi[k],ui[k]=id,uv[j]
			ni[i*2+right],ci[i*2+right]=normal[j],color[j]
		end
	end
	assert(#vi==capacity*4 and #ui==#vi and #ci==capacity*2 and #ni==#ci,"line mesh lost a corner")
	assert(#mesh:GetNormals()==#ni and #mesh:GetColors()==#ci and #mesh:GetUVs()==#ui,"line attribute merged")
	self.vi,self.ui,self.ni,self.ci=vi,ui,ni,ci
	self.pts=table.create(#vi,Vector3.zero)
	self.uv=table.create(#ui,Vector2.zero)
	self.normals=table.create(#ni,Vector3.zAxis)
	self.colors=table.create(#ci,Color3.new(1,1,1))
	self.ids,self.values={},{}
	self.prev=capacity
	local part=assets:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	self.part=part
	part.Name=if self.solid then "TapeSupports" else "TapeSurface"
	part.Color=Color3.new(1,1,1)
	part.Anchored=true
	part.CanCollide,part.CanTouch,part.CanQuery,part.CastShadow=false,false,false,false
	part.Material=Enum.Material.SmoothPlastic
	part.CFrame=CFrame.identity
end
function Lines.new(tiles,supports,level)
	if not tiles or #tiles==0 then return end
	local self=setmetatable({tiles=tiles,n=0,limit=capacity,prev=0,rows={},view={},materials={}},Lines)
	local ok,err=pcall(allocate,self)
	if not ok then
		self:destroy()
		warn("CNOLM | Lane hold",err)
		return
	end
	-- Failure to allocate an optional solid pass must not take down
	-- the existing textured pass on devices with a tight mesh budget.
	if supports and #supports>0 then
		-- The bridge in Match & Distance has a second bank of uprights
		-- visible through the gate. The other stages reuse the road template.
		local limit=if level==5 then 320 else capacity
		local solid=setmetatable({solid=true,tiles=supports,n=0,limit=limit,prev=0,materials={}},Lines)
		local made,message=pcall(allocate,solid)
		if made then
			solid.coverage=require(script.Parent.RoadSlice).coverage()
			self.supports=solid
		else
			solid:destroy()
			warn("CNOLM | Support pool",message)
		end
	end
	return self
end

local function color(v) return Color3.new(v.X,v.Y,v.Z) end
function Lines:quad(row,l,r,z,w,u,v,du,dv,nl,nr,cl,cr)
	if self.n>=self.limit then return end
	local i,j=self.n*4,self.n*2
	local pts,uv=self.pts,self.uv
	pts[i+1],pts[i+2]=V(l*z,row.bottom*z,-z),V(r*w,row.bottom*w,-w)
	pts[i+3],pts[i+4]=V(r*w,row.top*w,-w),V(l*z,row.top*z,-z)
	if not self.solid then uv[i+1],uv[i+2],uv[i+3],uv[i+4]=u+du,v+dv,v-dv,u-du end
	self.normals[j+1],self.normals[j+2]=nl,nr
	self.colors[j+1],self.colors[j+2]=color(cl),color(cr)
	self.n+=1
end
function Lines:hide()
	if self.part and self.part.Parent then self.part.Parent=nil end
	if self.supports then self.supports:hide() end
end

local function attach(self,part,key)
	if self.key==key then return end
	if self.map then self.map.Parent=nil end
	local m=self.materials[key]
	if not m then
		local mat=part:FindFirstChildOfClass("SurfaceAppearance")
		if mat then
			m=mat:Clone()
			self.materials[key]=m
		end
	end
	self.map=m
	if m then m.Parent=self.part end
	self.part.Color=part.Color
	self.part.TextureContent=part.TextureContent
	self.key=key
end

local function upload(self,ids,values,n)
	if n==#ids then
		self.mesh:BatchSetValues(ids,values)
		return
	end
	local keys,stream=self.ids,self.values
	table.clear(keys)
	table.clear(stream)
	table.move(ids,1,n,1,keys)
	table.move(values,1,n,1,stream)
	self.mesh:BatchSetValues(keys,stream)
end

local function flush(self,camera,src)
	if self.n==0 then self.part.Parent=nil return end
	-- Collapse the entire template once. Subsequent frames only need
	-- the live strips and positions left behind by a receding edge.
	local count=self.n
	local positions=math.max(count,self.prev)
	for i=4*self.n+1,4*self.prev do self.pts[i]=Vector3.zero end
	self.prev=self.n
	upload(self,self.vi,self.pts,4*positions)
	upload(self,self.ni,self.normals,2*count)
	if not self.solid then upload(self,self.ui,self.uv,4*count) end
	upload(self,self.ci,self.colors,2*count)
	self.part.CFrame=camera.CFrame
	if not self.part.Parent then self.part.Parent=src end
end

-- The source part is also the key used by Composite for its submitted
-- copy. Read that copy after culling and after both camera transforms,
-- including the separate sky projection used on the sixth course.
local function supports(self,composite,camera,view,rows)
	if self.course~=composite.course then
		self.course=composite.course
		self.bound={}
		for part in composite.boxes do
			local tile=self.tiles[part:GetAttribute("SignalSupport")]
			if tile then table.insert(self.bound,{part=part,tile=tile}) end
		end
	end
	self.n=0
	local coverage=self.coverage
	coverage:begin(rows)
	for _,pair in self.bound do
		local key=composite.objects[pair.part]
		if not key or key.seen~=composite.pass then continue end
		local part=key.copy
		if not part.Parent or part.Transparency>=.999 then continue end
		local tile=pair.tile
		local scale=part.Size.Magnitude/tile.size
		tile:draw(camera.CFrame:ToObjectSpace(part.CFrame),scale,view,rows,coverage)
		if self.part.Material~=part.Material then self.part.Material=part.Material end
	end
	coverage:resolve(self)
	flush(self,camera,composite.view)
end

function Lines:draw(composite,field,visible)
	local src=composite.view
	if not visible or not composite.course or field.held==0 or not src.Visible then self:hide() return end
	local camera=src.CurrentCamera
	local size=src.AbsoluteSize
	if size.Y<2 or size.X<2 then self:hide() return end
	local top=math.round(src.AbsolutePosition.Y)
	local bottom=top+size.Y
	local center=top+.5*size.Y
	local view=self.view
	local pitch=2*math.tan(math.rad(.5*camera.FieldOfView))/size.Y
	view.slope,view.edge,view.clip=pitch,(.5*size.X+1)*pitch,-camera.NearPlaneZ/.80
	view.columns=math.round(size.X)
	local rows=self.rows
	local n=0
	for i=1,field.held do
		local h=field.holds[i]
		local a,b=math.max(top,h.first),math.min(bottom,h.stop)
		if b-a<2 or h.source<top or h.source>=bottom then continue end
		n+=1
		local row=rows[n] or {}
		rows[n]=row
		row.sample=(center-h.source)*pitch
		row.top=(center-a)*pitch
		row.bottom=(center-b)*pitch
	end
	for k=n+1,#rows do rows[k]=nil end
	if n==0 then self:hide() return end
	if self.supports then supports(self.supports,composite,camera,view,rows) end
	self.n=0
	-- Prioritise the chunk under this player. A neighbouring strip may
	-- use the same material. Never put its UVs on an unrelated map.
	local parts=composite.course:GetChildren()
	local active
	for pass=1,2 do
		for _,part in parts do
			local index=part:GetAttribute("SignalTile")
			local tile=index and self.tiles[index]
			if not tile or (tile.chunk==self.chunk)~=(pass==1) or part.Transparency>=.999 then continue end
			local key=tile.key
			if active and key~=active then continue end
			tile:draw(camera.CFrame:ToObjectSpace(part.CFrame),composite.scale,view,rows,self)
			if self.n>0 and not active then
				attach(self,part,key)
				active=key
			end
			if self.n>=capacity then break end
		end
		if self.n>=capacity then break end
	end
	flush(self,camera,src)
end
function Lines:destroy()
	if self.supports then self.supports:destroy() self.supports=nil end
	for _,m in self.materials do m:Destroy() end
	if self.part then self.part:Destroy() self.part=nil end
	if self.mesh then self.mesh:Destroy() self.mesh=nil end
end
return Lines
