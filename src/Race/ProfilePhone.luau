-- One 3D pass for the whole bar, including the arm, glass and live
-- selection. A uniform scale around the eye changes depth but leaves
-- perspective intact. The display sits between the portrait and palm.
local Motion=require(script.Parent.HandsetMotion)
local Panel=require(script.Parent.ProfilePanel)
local Art=require(script.Parent.TapeArt)
local Phone={}
Phone.__index=Phone
local white=Color3.new(1,1,1)
local rgb=Color3.fromRGB
local bright=rgb(219,248,255)
local dark=rgb(103,95,91)
local shadow=rgb(193,199,255)
local foreground,portrait,behind=.094,.36,.65
local scale=Motion.scale
function Phone.new(parent,scene)
	local bank=scene.bank
	if bank.basic then return require(script.Parent.BasicPhone).new(parent,scene) end
	local self=setmetatable({scene=scene,info=bank.index.Hand,profile=bank.index.PhoneWorld,
		ambient=scene.window.Ambient},Phone)
	local props=Instance.new("Model")
	props.Name="Props"
	props.Parent=scene.window
	self.props=props
	self.panel=Panel.new(bank,props)
	self.echo=Art.phone(parent,bank)
	local hand=bank:rig("Hand",props)
	self.hand=hand
	for _,piece in hand.segments do
		local k=if piece.part.Name=="Palm" then behind else foreground
		piece.scale=k
		piece.part.Size*=k
		piece.previous={}
	end
	self.mask=require(script.Parent.GripWindow).bind(bank,props,foreground,hand)
	self.device,self.thumb=hand.model.device,hand.model.Thumb
	self.yes,self.no=hand.model.Love,hand.model.No
	self.yesAt,self.noAt=self.yes.CFrame,self.no.CFrame
	self.no.Size*=foreground
	self.yes.Size*=foreground
	self.stencil=require(script.Parent.SwipeMask).bind(bank,self.no,foreground)
	-- Keep only the opaque foreground in the line repeat. Repeating the
	-- wallpaper without the people would paint over their faces. The case
	-- and stencil share a pass. The hand is sliced in the primary mesh.
	if self.mask then
		local layers={self.device,self.no,self.yes}
		if self.stencil and self.stencil.slot then layers[#layers+1]=self.stencil.slot.part end
		self.foreground=layers
	end
	props.Parent=nil
	return self
end
-- The Standard material on the curved sign does not test the room
-- stencil. Its shape crosses the top of the display during Raise.
-- Compress it uniformly around the eye, in the gap between the screen
-- and bezel. Reset the very same instance before normal play resumes.
function Phone:sign(eye,center)
	for _,item in self.scene.groups.Neon or {} do
		local k=1
		if center and center.Z<-.1 then
			local at=eye:ToObjectSpace(item.at)
			local half=item.size*.5
			local radius=math.abs(at.RightVector.Z)*half.X+math.abs(at.UpVector.Z)*half.Y+math.abs(at.LookVector.Z)*half.Z
			k=math.min(1,(-center.Z*.451)/math.max(.001,radius-at.Z))
		end
		if k<1 or self.compressed then
			item.part.Size=item.size*k
			item.part.CFrame=if k<1 then item.at.Rotation+eye.Position+(item.at.Position-eye.Position)*k else item.at
		end
		self.compressed=k<1
	end
end
-- PhoneStencilMask excludes the backdrop. The people in the bar are
-- ordinary 3D subjects, including bystanders crossing the glass during
-- the camera move. Never swap a portrait when the selection index changes.
function Phone:portraits(eye)
	for _,rig in self.scene.rigs do
		if eye and rig.at and rig.model.Parent then
			-- The case is 0.25 units from the eye and the display is
			-- 1.24 away. Leave headroom for the rear of a distant rig
			-- during Raise and for the front of the hair on a close pass.
			local depth=-eye:PointToObjectSpace(rig.at.Position).Z
			local k=Motion.portrait(depth,portrait)
			rig:portrait(if rig.avatar then eye else eye.Position,k,k>portrait)
		else
			rig:restore()
		end
	end
end
function Phone:destroy()
	self.props:Destroy()
	for _,f in self.echo or {} do f:Destroy() end
end
function Phone:render(p,snap,clock,t,field,deferred)
	local view=self.scene.window
	if p.mode~="pick" and p.mode~="select" then
		if self.props.Parent then
			self:portraits(nil)
			self:sign()
			self.props.Parent=nil
			Art.follow(self.echo,nil,view)
			view.Ambient=self.ambient
		end
		return
	end
	if not self.props.Parent then self.props.Parent=view end
	local anim,sec,no,yes,swipe=Motion.pose(self.profile,p,clock,t)
	local poses=self.hand.bank:clip(anim):sample(sec,false,self.hand.poses)
	local eye=self.scene.eye
	local lens=self.scene.camera.CFrame
	Motion.attach(self.hand,poses[self.info.phone],poses,lens)
	local center=poses[self.info.glass]
	self.panel:draw(center,eye,t,self.scene.sun,lens)
	Art.follow(self.echo,center,view,self.scene.camera,math.max(no,yes),snap.id~=1)
	self:sign(eye,center)
	local mark=if swipe then Motion.marker(self.hand.bank:clip("Swipe"),swipe,self.info,center) else poses[self.info.No]
	self.no.CFrame=lens*scale(mark*self.noAt,foreground)
	self.yes.CFrame=lens*scale(poses[self.info.Love]*self.yesAt,foreground)
	if self.stencil then self.stencil:draw(center,mark,lens,no)
	else self.no.Transparency=1-no end
	self.yes.Transparency=1-yes
	if self.scene.paint then
		self.scene.paint:wrist(poses,eye,deferred)
		if self.mask then self.mask:draw(center,lens,field,view) end
	else
		local light=eye:VectorToObjectSpace(self.scene.sun)
		local shine=math.clamp(.245-2.26*light.Z,0,1)
		local glow=math.clamp(math.max(0,(light.Z-.48)*4.5,(-light.Y-.71)*7.5),0,1)
		local fill=math.clamp(.49-.24*shine+.88*math.max(0,light.Z-.5),0,1)
		view.Ambient=self.ambient:Lerp(white,fill)
		self.device.Color=dark:Lerp(bright,shine)
		self.thumb.Color=shadow:Lerp(white,glow)
	end
	self:portraits(eye)
	if self.scene.handset then self.scene:presentRoom(self.props) end
end
return Phone
