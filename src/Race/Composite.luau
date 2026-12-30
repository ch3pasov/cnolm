-- ViewportFrames are refreshed on a shared schedule. A moving rider and a
-- moving sight in separate frames can display two different solver ticks.
-- Give each lane one render target. The logical cameras retain their own
-- projections for shading, HUD animation and the reference measurements.
local Frustum=require(script.Parent.Frustum)
local Composite={}
Composite.__index=Composite
local C,V,S=CFrame.new,Vector3.new,UDim2.fromScale
local tan,rad=math.tan,math.rad
local white=Color3.new(1,1,1)
local function pane(parent)
	local frame=Instance.new("Frame")
	frame.Name="Sources"
	frame.Visible=false
	frame.Size=S(1,1)
	frame.BackgroundTransparency=1
	frame.Parent=parent
	return frame
end

function Composite.new(d)
	-- A distant black swatch gets lighter even with FogColor=black and
	-- FogStart=999999. Work in the same units as the exported skyline.
	-- This also puts the distant props back at their true depth.
	local full=d.road.native and (not d.road.options or d.road.options.full)
	local scale=if full then .16 elseif d.road.native then .54 else 1
	local self=setmetatable({d=d,pass=0,objects={},scale=scale,baseScale=scale,full=full},Composite)
	-- With Part scenery there is no secondary sky view. Keep the large
	-- pool of nearby road panels in place and add just the sight to it.
	if not d.road.native then
		self.view,self.camera=d.view,d.camera
	else
		local v=Instance.new("ViewportFrame")
		v.Name="Ride"
		v.Size=S(1,1)
		v.BackgroundTransparency=1
		local c=Instance.new("Camera")
		c.CameraType=Enum.CameraType.Scriptable
		c.CFrame=CFrame.identity
		c.Parent=v
		v.CurrentCamera=c
		v.Parent=d.scene
		self.view,self.camera=v,c
	end
	return self
end
-- Only static track panels and scenery instances use these bounds.
-- Skinned actors, pickup poses, clouds and the phone use separate
-- transforms or live vertex positions and always take the normal path.
local scenery={
	Scene_slime=true,Scene_powerLine1=true,Scene_bgMountain1=true,
	Scene_nightBuilding=true,Scene_nightBuildingAlt=true,
	Scene_skyShape=true,Scene_holeWall=true,Scene_bossSilhouette=true,
}
local function catalogue(self)
	local boxes={}
	for _,tile in self.d.tiles do
		for _,p in tile.m:GetChildren() do
			if p:IsA("MeshPart") and (p.Name:sub(1,8)=="TrackMat" or tile.m.Name=="Architecture") then
				boxes[p]=Frustum.bounds(p.CFrame,p.Size)
			end
		end
	end
	local back=self.d.back
	if back and self.d.road.level~=8 then
		for _,p in back.Parent:GetDescendants() do
			if p:IsA("MeshPart") and scenery[p.Name] then
				boxes[p]=Frustum.bounds(p.CFrame,p.Size)
			end
		end
	end
	if self.d.vortex then
		-- The disk and its translucent child have different extents. If
		-- only the disk is shrunk to the part limit, it ends up between
		-- the camera and the clouds. Use one scale about the same eye.
		local limit=math.huge
		for _,layer in self.d.vortex do
			local size=layer.part.Size
			limit=math.min(limit,2047/math.max(size.X,size.Y,size.Z))
		end
		self.vortexLimit=limit
	end
	self.boxes,self.frustum=boxes,Frustum.new()
	local group=Instance.new("Model")
	group.Name="Course"
	group.WorldPivot=CFrame.identity
	group.Parent=self.view
	self.course=group
end
function Composite:attach()
	local d=self.d
	self.source=pane(d.scene)
	local fx=d.fx
	fx.sight.Parent=self.source
	fx.signal.ghost.Parent=self.source
	-- OverlayUI renders on top of the finished letterbox. The world
	-- cannot cover it, even if the impact plane comes inside the near clip.
	d.scene.ClipsDescendants=true
	if self.view~=d.view then
		catalogue(self)
		d.view.Parent=self.source
		if d.back then d.back.Parent.Parent=self.source end
		if d.weather then d.weather.Parent.Parent=self.source end
	end
end
local function scaled(cf,k)
	return cf.Rotation+cf.Position*k
end

-- A held camera keeps its old projection while the body deforms in
-- both views. Move just the aperture and its rim in that camera's space.
function Composite:followChest(chest)
	local d=self.d
	local eye=d.camera.CFrame
	for _,ring in d.dancer.rings do
		local key=self.objects[ring.part]
		if key and key.live then
			local cf=scaled(eye:ToObjectSpace(chest*ring.rest),self.scale)
			if cf~=key.last then key.copy.CFrame=cf key.last=cf end
		end
	end
end

local function replica(p,k,emissive)
	local obj=p:Clone()
	if emissive then obj.Material=Enum.Material.Neon end
	local key={copy=obj,mesh=p:IsA("MeshPart")}
	local root=p:FindFirstChild("Origin")
	if root then
		local bind=obj.Origin
		local bones={}
		bind.CFrame=scaled(root.CFrame,k)
		for _,bone in root:GetChildren() do
			if not bone:IsA("Bone") then continue end
			local match=bind:FindFirstChild(bone.Name)
			if match then
				match.CFrame=scaled(bone.CFrame,k)
				bones[#bones+1]={bone,match}
			end
		end
		key.bones=bones
	end
	return key
end

-- Copy the instance transform only. A clone shares the expensive
-- EditableMesh and EditableImage content, including the per-vertex light.
local function submit(self,p,cf,k,alpha,tint,emissive,extent,key)
	if alpha>=.9999 then return end
	key=key or self.objects[p]
	if not key then
		key=replica(p,k,emissive)
		self.objects[p]=key
	end
	local obj=key.copy
	key.seen=self.pass
	if key.last~=cf then obj.CFrame=cf key.last=cf end
	local size=extent or p.Size*k
	if key.size~=size then obj.Size=size key.size=size end
	local color=tint or p.Color
	if key.color~=color then obj.Color=color key.color=color end
	if key.alpha~=alpha then obj.Transparency=alpha key.alpha=alpha end
	if key.mesh then
		local map=key.gradient or p.TextureContent
		if key.map~=map then obj.TextureContent=map key.map=map end
	end
	if key.bones then
		if key.rigScale~=k then
			obj.Origin.CFrame=scaled(p.Origin.CFrame,k)
			for _,pair in key.bones do pair[2].CFrame=scaled(pair[1].CFrame,k) end
			key.rigScale=k
		end
		for _,pair in key.bones do pair[2].Transform=scaled(pair[1].Transform,k) end
	end
	if not key.live then
		-- Flattening a skinned MeshPart directly into a ViewportFrame
		-- drops skinning even though Bone.Transform still updates. Keep
		-- the body and eyes together in a world owned by this camera.
		if key.bones and not self.rigWorld then
			local world=Instance.new("WorldModel")
			world.Name="Actors"
			world.Parent=self.view
			self.rigWorld=world
		end
		obj.Parent=if key.bones then self.rigWorld else self.view
		key.live=true
	end
end
-- The course and fixed architecture use one change of basis. A world
-- pivot moves them all without resubmitting material handles, colours,
-- sizes and per-part transforms from Luau at each render. Dynamic
-- geometry and the finishing phone keep independent transforms.
local function fixed(self,p,box,key,transform)
	if not key then
		key={copy=p:Clone()}
		self.objects[p]=key
	end
	if key.units~=self.scale then
		key.units=self.scale
		key.copy.Size=box.size*self.scale
		key.rest=scaled(box.cf,self.scale)
		key.live=false
	end
	key.seen=self.pass
	if key.live then return end
	local copy=key.copy
	copy.CFrame=transform*key.rest
	copy.Parent=self.course
	key.live=true
end

-- Before the approach the screen has neither a texture nor displacement.
-- Use a single flat surface in place of all 3,960 wave triangles. Leave
-- the real grid and both cameras' independent texture references intact.
local function blankScreen(self,p,k,eye)
	local panel=self.panel
	if not panel then
		panel=Instance.new("Part")
		panel.Anchored=true
		panel.CanCollide=false
		panel.CanTouch=false
		panel.CanQuery=false
		panel.Name="DistantScreen"
		panel.Material=p.Material
		panel.Size=p.Size*k
		self.panel=panel
	end
	panel.CFrame=scaled(eye:ToObjectSpace(p.CFrame),k)
	panel.Color=p.Color
	panel.Transparency=p.Transparency
	if not panel.Parent then panel.Parent=self.view end
end

local function world(self)
	local d=self.d
	local v=self.view
	local src=d.view
	local k=self.scale
	local c=self.camera
	local eye=d.camera.CFrame
	-- Keep the live lens fixed. On a split view the engine can
	-- latch a camera update separately from its mesh transforms.
	-- Animating in eye space keeps the HUD and both rings aligned.
	local slope=tan(rad(d.camera.FieldOfView*.5))
	c.FieldOfView=d.camera.FieldOfView
	v.BackgroundColor3=src.BackgroundColor3
	v.BackgroundTransparency=src.BackgroundTransparency
	v.Ambient=src.Ambient
	v.LightColor=src.LightColor
	v.LightDirection=eye:VectorToObjectSpace(src.LightDirection)
	local size=d.scene.AbsoluteSize
	local frustum,boxes=self.frustum,self.boxes
	frustum:fit(eye,slope,size.X,size.Y,1)
	local position=eye.Position
	local pivot=scaled(eye:Inverse(),k)
	if pivot~=self.pivot then
		self.course:PivotTo(pivot)
		self.pivot=pivot
	end
	local poses=d.props.poses
	local screen=d.props.distant and d.props.screen
	local flat=false
	for _,p in src:GetDescendants() do
		local key=self.objects[p]
		if not key and not p:IsA("BasePart") then continue end
		local box=boxes[p]
		if box then
			if frustum:sees(box.pos-position,box.radius) then fixed(self,p,box,key,pivot) end
			continue
		end
		local alpha=p.Transparency
		if alpha<1 then
			if p==screen then
				blankScreen(self,p,k,eye)
				flat=true
				continue
			end
			local source=poses[p] or p
			submit(self,p,scaled(eye:ToObjectSpace(source.CFrame),k),k,alpha,source.Color,nil,nil,key)
		end
	end
	if not flat and self.panel and self.panel.Parent then self.panel.Parent=nil end
end

-- The station is a local assembly on the course. Both lenses submit
-- it into the same depth buffer as the ride, including skinned avatars
-- and moving objects. No opaque pane or separately lit sky in front.
local function station(self,stage)
	local k=self.scale
	local transform=if self.view==self.d.view then stage.origin
		else self.d.camera.CFrame:ToObjectSpace(stage.origin)
	-- Keep the avatar model together. Flattening it to individual MeshParts
	-- discards Humanoid appearance data, classic shirts and layered clothing.
	local avatar=stage.avatar
	if avatar then self.guest=avatar:station(self.view,self.guest,transform,k) end
	for _,p in stage.window:GetDescendants() do
		if p:IsA("BasePart") and p.Transparency<1 then
			if avatar and p:IsDescendantOf(avatar.body.world) then continue end
			local gradient=if p==stage.letters then stage.signs[self.d.id]
				elseif p==stage.panel then stage.boards[self.d.id] else nil
			submit(self,p,scaled(transform*p.CFrame,k),k,p.Transparency,if gradient then white else nil)
			local key=self.objects[p]
			if key then
				key.station=true
				if gradient then
					local lens=self.d.camera
					gradient:draw(stage.origin:ToObjectSpace(lens.CFrame),lens.FieldOfView)
					if not key.gradient then
						key.gradient=gradient.texture
						key.map=key.gradient
						key.copy.TextureContent=key.gradient
					end
				end
			end
		end
	end
end
function Composite:unloadStation()
	if self.guest then self.guest.world:Destroy() self.guest=nil end
	for p,key in self.objects do
		if key.station then
			key.copy:Destroy()
			self.objects[p]=nil
		end
	end
end

local function sky(self,camera,factor)
	if not camera then return end
	local src=camera.Parent
	if not src.Visible then return end
	local eye=camera.CFrame
	for _,p in src:GetDescendants() do
		if not p:IsA("BasePart") or p.Transparency>=1 then continue end
		local box=self.boxes[p]
		if box then
			-- The illuminated columns in the city share a movable pool.
			if p.CFrame~=box.cf or p.Size~=box.size then Frustum.bounds(p.CFrame,p.Size,box) end
			if not self.frustum:sees(box.pos-eye.Position,box.radius) then continue end
		end
		local k=factor
		if self.vortexLimit and (p.Name=="Scene_blackHole1" or p.Name=="Scene_blackHoleClouds") then
			k=math.min(k,self.vortexLimit)
		end
		local extent
		if self.d.road.level==8 then
			-- This backdrop is a vertical gradient sampled at a single
			-- U coordinate. Fit its width to the lens, or the oversized
			-- source bounds pull it through the looping road.
			if self.full then
				-- The horizon is also drawn from the exact same two colours
				-- in UI space. It needs neither depth nor a third light.
				if p.Name=="Scene_FinalSky" then continue end
			elseif p.Name=="Scene_FinalSky" then
				local h=p.Size.Y
				local screen=self.d.scene.AbsoluteSize
				local width=h*math.max(1,screen.X/math.max(1,screen.Y))+.1
				k=math.min(32,2047/width)
				extent=V(width,h,p.Size.Z)*k
			elseif p.Name=="CloudEdge" then k=31.9
			else k=92 end
		end
		-- Scale the sky uniformly about the camera. Long meshes may
		-- hit the part size limit. Keep the same projection on all axes.
		local size=p.Size
		if not extent then k=math.min(k,2047/math.max(size.X,size.Y,size.Z)) end
		local cf=scaled(eye:ToObjectSpace(p.CFrame),k)
		local color=p.Color
		if self.d.road.level==5 and p.Name=="Scene_bossSilhouette" then color=Color3.new() end
		-- The sixth course parents the pylons under its sky camera.
		-- Keep their Standard/Cool response identical to the ones in
		-- Architecture. Neon saturates their vertex colours a second time.
		local emissive=not (self.full and (p.Name=="Scene_powerLine1" or
			(self.d.road.level==5 and p.Name=="CloudEdge")))
		submit(self,p,cf,k,p.Transparency,color,emissive,extent)
	end
end
local function overlay(self,frame,scale,alpha)
	if not frame.Visible or alpha>.9999 then return end
	local eye=self.camera.CFrame
	local source=frame.CurrentCamera.CFrame
	local k=scale
	for _,p in frame:GetDescendants() do
		if not p:IsA("BasePart") or p.Transparency>=1 then continue end
		local cf=eye*scaled(source:ToObjectSpace(p.CFrame),k)
		submit(self,p,cf,k,1-(1-p.Transparency)*(1-alpha),nil,frame==self.d.fx.sight)
	end
end
-- A missing sight mesh is replaced with two rigid rings of 36 Parts.
-- Bake the camera-space scale once to avoid sizing and placing all 72
-- arcs individually each frame. Scaling about the eye preserves projection.
local function partSight(self,fx)
	local scale=.05
	if not self.arcs then
		local folder=Instance.new("Folder")
		folder.Name="Aim"
		self.arcs=folder
		self.rings={}
		for i,ring in fx.target.rings do
			local m=ring.model:Clone()
			local pivot=ring.model:GetPivot()
			for _,p in m:GetChildren() do
				p.CFrame=scaled(pivot:ToObjectSpace(p.CFrame),scale)
				p.Size*=scale
				p.Material=Enum.Material.Neon
			end
			m.WorldPivot=CFrame.identity
			m.Parent=folder
			self.rings[i]=m
		end
	end
	local eye,source=self.camera.CFrame,fx.sight.CurrentCamera.CFrame
	for i,ring in fx.target.rings do
		local cf=source:ToObjectSpace(ring.model:GetPivot())
		self.rings[i]:PivotTo(eye*scaled(cf,scale))
	end
	if not self.arcs.Parent then self.arcs.Parent=self.view end
end
function Composite:draw(sim)
	local d=self.d
	local fx=d.fx
	if not self.source then self:attach() end
	self.pass+=1
	if self.view~=d.view then
		-- Camera.nearClipPlane is 0.2 m in all nine entry scenes.
		-- NearPlaneZ is in studs, read-only and varies with the device.
		-- Scale the whole room, rider, road and sky about one eye. Their
		-- relative depths and projections are unaffected by this change.
		if self.full and d.station then
			-- A new ViewportFrame camera reports the default near value
			-- before its first render. The main camera is already live.
			local camera=(self.pass==1 and workspace.CurrentCamera) or self.camera
			self.scale=math.max(self.baseScale,-camera.NearPlaneZ/d.station.near)
		else
			self.scale=self.baseScale
		end
		world(self)
		if not sim.players[d.id].inside then
			if d.road.level==8 and not self.full then self.view.BackgroundTransparency=0 self.view.BackgroundColor3=Color3.new() end
			local ratio=if self.full then self.scale/d.backScale elseif d.road.level==5 then 2.2 else 5.5
			sky(self,d.back,ratio)
			-- The weather cube contains an earlier capture of this same
			-- cloud edge. Keep it as the fallback if allocation failed.
			if not d.edge then sky(self,d.weather,if self.full or d.road.level==5 then 28 else 84) end
		end
	end
	if d.station then station(self,d.station) end
	local signal=fx.signal
	if signal.ghost.Visible then overlay(self,signal.ghost,self.scale*.86,signal.ghost.ImageTransparency) end
	if fx.sight.Visible and not fx.target.mesh then
		partSight(self,fx)
	elseif fx.sight.Visible then
		local ring=fx.target.rings[1].model:GetPivot().Position
		local depth=-d.camera.CFrame:PointToObjectSpace(ring).Z
		overlay(self,fx.sight,.36/math.max(depth,1),0)
	elseif self.arcs and self.arcs.Parent then
		self.arcs.Parent=nil
	end
	for p,key in self.objects do
		if key.seen==self.pass then continue end
		if key.live then key.copy.Parent=nil key.live=false end
		if self.pass-key.seen>90 then
			self.objects[p]=nil
			key.copy:Destroy()
		end
	end
end
function Composite:destroy()
	if self.guest then self.guest.world:Destroy() self.guest=nil end
	if self.arcs then self.arcs:Destroy() end
	if self.panel then self.panel:Destroy() end
	for _,key in self.objects do key.copy:Destroy() end
	if self.course then self.course:Destroy() self.course=nil end
	if self.rigWorld then self.rigWorld:Destroy() self.rigWorld=nil end
	table.clear(self.objects)
end
return Composite
