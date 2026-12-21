-- The letters and buttons are level geometry. Only the bound key name
-- (a Unity TextMesh) is projected separately onto the keycap.
local SceneTime=require(script.Parent.SceneTime)
local Finish=require(script.Parent.Finish)
local Local=require(script.Parent.LocalMeshes)
local View={}
View.__index=View
local C,V=CFrame.new,Vector3.new

-- A text-only phone still needs a distinct keycap. In a single line
-- "PRESS ." looks like punctuation, especially on a short display.
local function basicScreen(parent,glyph)
	local panel=Instance.new("Frame")
	panel.Name="ResultScreen"
	panel.AnchorPoint=Vector2.new(.5,.5)
	panel.Visible=false
	panel.BackgroundTransparency=.05
	panel.BackgroundColor3=Color3.new(1,1,1)
	panel.BorderSizePixel=0
	panel.ZIndex=3
	local gradient=Instance.new("UIGradient")
	gradient.Rotation=65
	gradient.Color=ColorSequence.new(Color3.fromRGB(158,247,252),Color3.fromRGB(254,213,247))
	gradient.Parent=panel
	local function line(name,text,y,w,h)
		local item=glyph:Clone()
		item.Name=name
		item.Font=Enum.Font.Gotham
		item.Text=text
		item.Position=UDim2.fromScale(.5,y)
		item.Size=UDim2.fromScale(w,h)
		item.Visible=true
		item.ZIndex=4
		item.Parent=panel
		return item
	end
	line("Result","SEQUENCE\nCOMPLETE",.214,.94,.264)
	local press=line("Prompt","PRESS",.444,.54,.102)
	line("Next","NEXT LEVEL",.792,.963,.117)
	local cap=Instance.new("Frame")
	cap.Name="Keycap"
	cap.AnchorPoint=Vector2.new(.5,.5)
	cap.BorderSizePixel=0
	cap.BackgroundColor3=Color3.fromRGB(255,252,247)
	cap.ZIndex=4
	local corner=Instance.new("UICorner")
	corner.CornerRadius=UDim.new(.15,0)
	corner.Parent=cap
	cap.Parent=panel
	glyph.ZIndex=5
	glyph.Parent=cap
	panel.Parent=parent
	return panel,press,cap
end

function View.new(d,road)
	local self=setmetatable({d=d,device=road.device},View)
	if not self.device or not road.trigger then return self end
	self.simple=not road.native
	for _,key in {"WinText","WinKey","WinPad"} do
		if not Local.available(key) then self.simple=true end
	end
	self.enabled=true
	local glyph=Instance.new("TextLabel")
	glyph.Name="KeyLetter"
	glyph.AnchorPoint=Vector2.new(.5,.5)
	glyph.BackgroundTransparency=1
	glyph.TextColor3=Color3.fromRGB(26,18,49)
	glyph.Font=Enum.Font.SourceSansLight
	glyph.TextScaled=true
	glyph.Visible=false
	glyph.ZIndex=3
	if self.simple then
		self.panel,self.press,self.cap=basicScreen(d.scene,glyph)
	else
		glyph.Parent=d.scene
	end
	self.glyph=glyph
	return self
end
local function partGroup(name)
	local model=Instance.new("Model")
	model.Name=name
	Local.place(model,name,C())
	local poses,key={}
	for _,part in model:GetChildren() do
		poses[part]=part.CFrame
		if name=="WinText" then part.Color=Color3.fromRGB(6,7,25) end
		if name=="WinKey" then
			key={part=part,key=name}
			Local.finishTexture(key,2)
		end
	end
	return {model=model,poses=poses,key=key}
end
local function show(group,view,frame)
	if group.model.Parent~=view then group.model.Parent=view end
	if view and group.frame~=frame then
		for part,offset in group.poses do part.CFrame=frame*offset end
		group.frame=frame
	end
end
function View:clear()
	if self.groups then
		for _,group in self.groups do
			if group.key then Local.finishTexture(group.key,0) end
			group.model:Destroy()
		end
	end
	if self.glyph then self.glyph.Visible=false end
	if self.panel then self.panel.Visible=false end
	if self.sceneAmbient then
		self.d.view.Ambient=self.sceneAmbient
		self.d.view.LightColor=self.sceneLight
		self.sceneAmbient,self.sceneLight=nil,nil
	end
	if self.grid then Local.waves(nil) end
	self.groups,self.grid,self.owner,self.flyFrom=nil,nil,nil,nil
end
function View:camera(sim,dt)
	local d=self.d
	local camera=d.camera
	if sim.phase=="advance" then
		self.flyFrom=self.flyFrom or camera.CFrame
		return Finish.fly(self.flyFrom,self.device,sim.departure)
	end
	local t=SceneTime.level(sim)
	return Finish.camera(camera.CFrame,self.device,t,dt)
end
function View:draw(sim,key,pad,mobile)
	local winner=sim.players[sim.winner]
	local d=self.d
	if self.owner~=sim then
		self:clear()
		self.owner=sim
		-- Keep the phone luminous even at night. Restore track light on retry.
		if d.view.Ambient.G<.9 then
			self.sceneAmbient,self.sceneLight=d.view.Ambient,d.view.LightColor
			d.view.Ambient=Color3.fromRGB(236,234,247)
			d.view.LightColor=Color3.fromRGB(24,23,10)
		end
		if not self.simple then self.groups={partGroup("WinText"),partGroup("WinKey"),partGroup("WinPad")} end
		if not self.simple and (not d.road.options or d.road.options.full) then
			self.point=Finish.impact(self.device,winner.pos,winner.smooth or winner.vel)
			self.grid=Finish.grid(true)
		end
	end
	local leaving=if sim.phase=="advance" then sim.departure else nil
	local letter,button=Finish.prompts(sim.finished,leaving)
	local btn=self.device*C(0,0,button)
	if self.simple then
		-- Keep a readable prompt and the same exit flight even on a
		-- client where texture and mesh creation both failed.
		local glyph,panel=self.glyph,self.panel
		local eye=d.camera.CFrame
		local point=eye:PointToObjectSpace(self.device*V(0,0,-.21))
		panel.Visible=not leaving and sim.finished>.89 and point.Z<-.1
		glyph.Visible=panel.Visible
		if panel.Visible then
			local size=d.scene.AbsoluteSize
			local scale=size.Y/(-2*point.Z*math.tan(math.rad(d.camera.FieldOfView*.5)))
			panel.Size=UDim2.fromOffset(4.63*scale,8.39*scale)
			panel.Position=UDim2.new(.5,point.X*scale,.5,-point.Y*scale)
			local right=eye:VectorToObjectSpace(-self.device.RightVector)
			panel.Rotation=math.deg(math.atan2(-right.Y,right.X))
			local label=if mobile then "TAP" elseif pad then "A" else key or "C"
			if glyph.Text~=label then
				local tiny=label=="." or label==","
				self.press.Visible=not mobile
				self.cap.Position=UDim2.fromScale(.5,if mobile then .535 else .602)
				self.cap.Size=UDim2.fromScale(if #label>1 then .66 else .31,.157)
				glyph.Font=if tiny then Enum.Font.GothamBlack else Enum.Font.GothamBold
				glyph.Position=UDim2.fromScale(.5,if tiny then .21 else .5)
				glyph.Size=UDim2.fromScale(.91,if tiny then 1.38 else .87)
				glyph.Text=label
			end
		end
		return
	end
	local a,b,c=unpack(self.groups)
	show(a,d.view,self.device*C(0,0,letter))
	show(b,if pad then nil else d.view,btn)
	show(c,if pad then d.view else nil,btn)
	local glyph=self.glyph
	glyph.Visible=false
	if not pad and not leaving and sim.finished>.87 then
		local size=d.scene.AbsoluteSize
		local at=d.camera.CFrame:PointToObjectSpace(btn*V(.02,-.135,-.499))
		if at.Z<-.1 then
			local scale=size.Y/(-2*at.Z*math.tan(math.rad(d.camera.FieldOfView*.5)))
			local label=if mobile then "TAP" else key or "C"
			-- Player two uses Period by default. At phone size a light
			-- full stop occupies about one pixel and resembles a blank cap.
			local tiny=label=="." or label==","
			glyph.Font=if tiny then Enum.Font.GothamBlack else Enum.Font.SourceSans
			glyph.Size=UDim2.fromOffset(scale*.98,scale*(if tiny then 1.26 else .74))
			glyph.Position=UDim2.new(.5,at.X*scale,.5,(-at.Y-(if tiny then .31 else 0))*scale)
			glyph.Text=label
			glyph.Visible=true
		end
	end
	local field=self.grid
	if not field then return end
	local target=math.min(Finish.lastWave,math.round(sim.finished*60)+1)
	if field.frames<target then
		while field.frames<target do Finish.wave(field,self.point) end
		Local.waves(field.last,field.frames)
	end
end

return View
