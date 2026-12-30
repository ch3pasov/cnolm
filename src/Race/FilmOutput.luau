-- ScreenLord composites both lenses before postVHSPro. A world-space
-- SurfaceGui gives that combined picture a real fixed-size render target.
-- Keep the normal ScreenGui for input, the menu and the VHS-off route.
local Run=game:GetService("RunService")
local Lighting=game:GetService("Lighting")
local VR=game:GetService("VRService")
local Signal=require(script.Parent.VideoSignal)
local Field=require(script.Parent.SignalField)
local Hold=require(script.Parent.SignalHold)
local Tape=require(script.Parent.Tape)
local SceneTime=require(script.Parent.SceneTime)
local Film={}
Film.__index=Film
local slot="CNOLM_Film"
-- Keep both image axes near zero. Placing the lens thousands of studs
-- above the origin rounds away part of a single scanline on tall screens.
local pose=CFrame.new(0,0,-4000)
local focus=pose*CFrame.new(0,0,-2)
local mount=pose*CFrame.new(0,0,-2.01)*CFrame.Angles(0,math.pi,0)

local function fit(self)
	local cam=workspace.CurrentCamera
	if not cam then return end
	if cam~=self.camera then
		self.camera=cam
		self.size=nil
		self.before={cam.CFrame,cam.Focus}
	end
	if cam.CameraType~=Enum.CameraType.Scriptable then cam.CameraType=Enum.CameraType.Scriptable end
	local current=self.eye or pose
	if cam.CFrame~=current then cam.CFrame=current end
	if cam.Focus~=focus then cam.Focus=focus end
	-- Camera.ViewportSize excludes the notch on phones. The lens
	-- covers the physical render area. Leave all controls in the safe area.
	local size=self.extent.AbsoluteSize
	if size.Y<2 or size.X<2 then size=cam.ViewportSize end
	local fov=cam.FieldOfView
	if size.Y<2 or size.X<2 or (size==self.size and fov==self.fov) then return end
	self.size,self.fov=size,fov
	local ratio=size.X/size.Y
	local height=4*math.tan(math.rad(.5*fov))
	self.unit=height/size.Y
	self.phases,self.offset,self.step=Signal.grid(size.Y)
	-- One pixel of horizontal overscan keeps the edge covered during jitter.
	self.panel.Size=Vector3.new(height*ratio+self.unit,height,.02)
	self.surface.CanvasSize=Vector2.new(math.max(1,math.round(Signal.lines*ratio)),Signal.lines)
end

local function mountFilm(self)
	local extent=Instance.new("ScreenGui")
	self.extent=extent
	extent.Name="CNOLMFrameSize"
	extent.ResetOnSpawn=false
	extent.ScreenInsets=Enum.ScreenInsets.None
	extent.ClipToDeviceSafeArea=false
	extent.Parent=self.gui.Parent
	local screen=Instance.new("SurfaceGui")
	self.surface=screen
	screen.Name="CNOLMFilm"
	screen.Active=false
	screen.AlwaysOnTop=false
	screen.LightInfluence=0
	screen.Brightness=1
	screen.ResetOnSpawn=false
	screen.SizingMode=Enum.SurfaceGuiSizingMode.FixedSize
	screen.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
	local panel=Instance.new("Part")
	self.panel=panel
	panel.Name="CNOLMFilmPlane"
	panel.CastShadow=false
	panel.CanCollide=false
	panel.CanTouch=false
	panel.CanQuery=false
	panel.Anchored=true
	panel.Transparency=1
	panel.CFrame=mount
	-- A local part survives CurrentCamera replacement and never enters
	-- any of the gameplay worlds or the physics solver.
	panel.Parent=workspace
	screen.Adornee=panel
	screen.Parent=self.gui.Parent
	-- Exclude the film itself from the world's fog and tone mapping.
	-- The lights and fog inside the ViewportFrames are already baked in.
	self.fog=Lighting.FogStart
	Lighting.FogStart=math.max(4,self.fog)
	local grade=Instance.new("ColorGradingEffect")
	self.grade=grade
	grade.Name="CNOLMFilmResponse"
	grade.TonemapperPreset=Enum.TonemapperPreset.Retro
	grade.Parent=Lighting
	local blur=Instance.new("BlurEffect")
	self.blur=blur
	blur.Name="CNOLMFilmBleed"
	blur.Enabled=false
	blur.Size=0
	blur.Parent=Lighting
	self.field=Field.new(screen)
	fit(self)
	Run:BindToRenderStep(slot,Enum.RenderPriority.Last.Value+1,function() fit(self) end)
	self.bound=true
	self.bg.BackgroundColor3=Color3.new()
	self.bg.Parent=screen
end

local function releaseHolds(self)
	for i,lines in self.lines do
		lines:hide()
		self.lines[i]=nil
	end
	for i,lane in self.holds do
		lane:destroy()
		self.holds[i]=nil
	end
end
function Film:release(destroying)
	if self.bound then Run:UnbindFromRenderStep(slot) self.bound=nil end
	releaseHolds(self)
	if not destroying and self.surface and self.bg.Parent==self.surface and self.gui.Parent then
		self.bg.Parent=self.gui
		self.bg.BackgroundColor3=self.ink
	end
	if self.extent then self.extent:Destroy() self.extent=nil end
	if self.surface then self.surface:Destroy() self.surface=nil end
	if self.panel then self.panel:Destroy() self.panel=nil end
	if self.grade then self.grade:Destroy() self.grade=nil end
	if self.blur then self.blur:Destroy() self.blur=nil end
	self.field,self.unit,self.eye,self.gain=nil,nil,nil,nil
	if self.fog then Lighting.FogStart=self.fog self.fog=nil end
	if self.camera and self.camera==workspace.CurrentCamera then
		self.camera.CFrame,self.camera.Focus=unpack(self.before)
	end
	self.camera,self.before,self.size=nil,nil,nil
end
function Film:set(enabled)
	if not enabled or VR.VREnabled then
		if self.surface then self:release() end
	elseif not self.surface and not self.failed then
		local ok,err=pcall(mountFilm,self)
		if not ok then
			self.failed=true
			self:release()
			warn("CNOLM | Using direct display",err)
		end
	end
end
-- Run after the scene submits its final eye and pose. Both halves of
-- the bar and the course see the same lines on the same tape clock.
local function present(self,screens,lounge)
	for i=1,2 do
		local d=screens and screens[i]
		local unit=lounge and lounge[i]
		local phone=unit and unit.scene and unit.scene.handset and unit.phone
		local src=phone and phone.foreground and unit.scene.window
		local mesh=d and d.lines
		if self.lines[i] and mesh~=self.lines[i] then self.lines[i]:hide() end
		self.lines[i]=mesh
		local lane=self.holds[i]
		if lane and lane.source~=src then
			lane:destroy()
			self.holds[i],lane=nil,nil
		end
		if mesh then
			-- Redrawing a single hold invalidates the entire 3D viewport.
			-- Keep it paired with the exact road pass it sampled. The
			-- screen-wide noise and jitter keep their own full-rate clock.
			if mesh.lastPass~=d.composite.pass or mesh.wasVisible~=d.root.Visible then
				mesh:draw(d.composite,self.field,d.root.Visible)
				mesh.lastPass,mesh.wasVisible=d.composite.pass,d.root.Visible
			end
			continue
		end
		if not src then continue end
		if not lane then
			lane=Hold.new(src)
			self.holds[i]=lane
		end
		-- Keep the live cast in one view, including on low-memory
		-- clients and during the walk from the bar to the street.
		lane:draw(self.field,unit.width~=0 and unit.pane.Visible,phone.foreground,phone.mask and phone.mask.rows)
	end
end
function Film:draw(sim,time,screens,lounge)
	if not self.surface or not self.unit then return end
	local clock=time or SceneTime.level(sim)+(sim.renderRemainder or 0)
	local bleed,_,threshold,gamma=Tape.sample(if sim then Tape.age(sim) else 1)
	-- Source has a half-pixel sine displacement on alternate lines.
	-- Use its mean on the whole picture, keeping individual phases on
	-- the noise bands. The gameplay camera and input never see this.
	local shift=.25*math.sin(clock*13000)
	local roll=Signal.roll(clock,self.phases,self.offset,self.step)
	self.eye=pose+Vector3.new(shift*self.unit,roll*self.unit,0)
	-- A render callback may run after the bound camera update. Apply
	-- the signal on this same frame, including during a phone swipe.
	if self.camera==workspace.CurrentCamera then self.camera.CFrame=self.eye end
	if self.field then
		self.field:draw(clock,self.size.Y,threshold)
		if not self.holdFailed then
			local ok,err=pcall(present,self,screens,lounge)
			if not ok then
				self.holdFailed=true
				releaseHolds(self)
				warn("CNOLM | Line hold unavailable",err)
			end
		end
	end
	-- Unlit surface brightness is approximately linear in light, so
	-- combine a small gain with the active picture's shadow lift. Never
	-- brighten the black bars. The brief blur covers the central lobe.
	local lift=math.max(0,1-gamma)
	if self.gain~=lift then
		self.gain=lift
		self.surface.Brightness=1+lift*.35
	end
	local blur=self.blur
	if blur.Enabled~=(bleed>1.5) then blur.Enabled=bleed>1.5 end
	if blur.Enabled then blur.Size=math.clamp(bleed*.48,0,4) end
end
function Film:barField(clock)
	if not self.field or not self.size then return end
	local _,_,threshold=Tape.sample(1)
	self.field:draw(clock,self.size.Y,threshold)
	return self.field
end
function Film:newLounge(view)
	if not self.surface or not view.tube then return end
	view.tape=self
	view.set.Parent=self.bg
	view.root.BackgroundTransparency=1
end
function Film.new(gui,bg)
	local self=setmetatable({gui=gui,bg=bg,ink=bg.BackgroundColor3,holds={},lines={}},Film)
	gui.Destroying:Connect(function() self:release(true) end)
	return self
end
return Film
