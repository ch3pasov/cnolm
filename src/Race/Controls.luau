local UIS=game:GetService("UserInputService")
local GuiService=game:GetService("GuiService")
local RS=game:GetService("ReplicatedStorage")
local Model=require(script.Parent.InputModel)
local Layout=require(script.Parent.TouchLayout)
local ui=require(script.Parent.Widget)
local S,O=UDim2.fromScale,UDim2.fromOffset
local V=Vector2.new
local rgb=Color3.fromRGB
local K=Enum.KeyCode
local touchType=Enum.UserInputType.Touch
local Controls={}
Controls.__index=Controls
local function padId(kind,key)
	if kind.Name:sub(1,7)=="Gamepad" then return kind.Name end
	-- The Studio gamepad simulator may deliver the virtual pad's KeyCodes
	-- on a keyboard device. Physical controllers retain their own slot.
	if kind==Enum.UserInputType.Keyboard and key and
		(key:sub(1,6)=="Button" or key:sub(1,4)=="DPad") then return "Gamepad1" end
	return nil
end
local function devices()
	local result={}
	for _,id in UIS:GetConnectedGamepads() do table.insert(result,id.Name) end
	table.sort(result)
	return result
end
local function blocked()
	return UIS:GetFocusedTextBox()~=nil or GuiService.MenuIsOpen
end

local function circle(parent,name,text,size,color)
	local face=ui("Frame",parent,{Name=name,Size=S(size,size),AnchorPoint=V(.5,.5),Position=S(.5,.5),
		BackgroundColor3=rgb(20,8,30),BackgroundTransparency=.45,BorderSizePixel=0,Active=true})
	ui("UICorner",face,{CornerRadius=UDim.new(1,0)})
	ui("UIStroke",face,{Color=color,Transparency=.25,Thickness=2})
	if text then
		ui("TextLabel",face,{Position=S(.12,.35),Size=S(.76,.3),BackgroundTransparency=1,Text=text,
			TextColor3=color,TextScaled=true,Font=Enum.Font.RobotoMono,TextStrokeTransparency=.46})
	end
	return face
end

local function mobileSet(parent,index)
	local tag=if index==1 then "" else "P2"
	local left=ui("Frame",parent,{Name=tag.."Steer",AnchorPoint=V(0,1),BackgroundTransparency=1,Active=true})
	local right=ui("Frame",parent,{Name=tag.."Actions",AnchorPoint=V(1,1),BackgroundTransparency=1})
	local mint,pink=rgb(164,255,76),rgb(255,103,204)
	local tint=if index==1 then mint else rgb(123,243,255)
	local disk=circle(left,"Socket",nil,.88,tint)
	local knob=circle(disk,"Knob",nil,.39,tint)
	knob.BackgroundColor3=tint
	knob.BackgroundTransparency=.62
	local jump=circle(right,"Jump","A",.63,tint)
	local dive=circle(right,"Dive","X",.5,pink)
	return {left=left,right=right,disk=disk,knob=knob,jump=jump,dive=dive,
		id=if index==1 then "touch" else "touch2",bindings={{jump,5},{dive,6},{left,1}}}
end
-- The touchscreen acts as a pad. No context-specific remapping,
-- automatic dive, character cycling button or custom skip.
function Controls:room(state)
	for i,s in self.surfaces do
		local p=state and state.actors[self.model.onlineSeat or i]
		local mode=if p then p.mode else "race"
		if s.mode==mode and s.count==self.model.count then continue end
		s.mode,s.count=mode,self.model.count
		local visible=i<=s.count and mode~="gone"
		s.left.Visible=visible
		s.right.Visible=visible
		for binding,held in self.fingers do
			if held.owner==s and (not visible or not binding[1].Visible) then self:releaseTouch(held.input) end
		end
	end
end
function Controls:fit()
	local dim=self.touch.AbsoluteSize
	local count=self.model.count
	for i,s in self.surfaces do
		if i>count then continue end
		local x,r,y,size,jx,jy,dx,dy=Layout.controls(dim.X,dim.Y,count,i,self.model.onlineSeat)
		s.jump.Position=S(jx,jy)
		s.dive.Position=S(dx,dy)
		s.left.Size=O(size,size)
		s.right.Size=s.left.Size
		s.left.Position=O(x,y)
		s.right.Position=O(r,y)
	end
end
local function steer(self,s,input)
	local disk=s.disk
	local width=disk.AbsoluteSize.X
	if width==0 then return end
	local d=(V(input.Position.X,input.Position.Y)-disk.AbsolutePosition-disk.AbsoluteSize*.5)/(width*.40)
	if d.Magnitude>1 then d=d.Unit end
	s.knob.Position=S(.5+d.X*.33,.5+d.Y*.33)
	self.model.last[if s.id=="touch" then 1 else 2]="touch"
	local state=self.model[s.id]
	state.x,state.y=Model.stick(d.X,-d.Y)
end
function Controls:pressTouch(input)
	if not self.active or not self.acceptTouch or blocked() then return end
	self:showTouch(true)
	local p=input.Position
	local size=self.touch.AbsoluteSize
	local s=self.surfaces[1]
	if self.model.count==2 then
		local at=V(p.X,p.Y)-self.touch.AbsolutePosition
		local second=if size.X<size.Y then at.Y>=size.Y*.5 else at.X>=size.X*.5
		if second then s=self.surfaces[2] end
	end
	-- Choose the nearest hit in the narrow overlap of the two circles.
	if not s.left.Visible then return end
	local choice,best=nil,math.huge
	for _,pair in s.bindings do
		local guiPart,id=pair[1],pair[2]
		if not guiPart.Visible then continue end
		local d=V(p.X,p.Y)-guiPart.AbsolutePosition
		local extent=guiPart.AbsoluteSize
		local distance=(d-extent*.5).Magnitude/math.max(1,extent.X)
		local inside=if id==1 then d.X>=-14 and d.Y>=-14 and d.X<extent.X+14 and d.Y<extent.Y+14
			else distance<.61
		if inside and distance<best then choice=pair best=distance end
	end
	if not choice or self.fingers[choice] then return end
	self.fingers[choice]={owner=s,input=input}
	local id=choice[2]
	if id==1 then steer(self,s,input)
	else self.model:button(s.id,id,true) choice[1].BackgroundTransparency=.1 end
end
function Controls:moveTouch(input)
	for binding,held in self.fingers do
		if binding[2]==1 and input==held.input then steer(self,held.owner,input) return end
	end
end
function Controls:releaseTouch(input)
	for binding,held in self.fingers do
		if input~=held.input then continue end
		local s,id=held.owner,binding[2]
		self.fingers[binding]=nil
		if id==1 then
			s.knob.Position=S(.5,.5)
			local state=self.model[s.id]
			state.x,state.y=0,0
		else
			self.model:button(s.id,id,false)
			binding[1].BackgroundTransparency=.45
		end
		return
	end
end
function Controls:mobile(gui)
	self.touch=ui("Frame",gui,{Name="Mobile",ZIndex=3,Size=S(1,1),BackgroundTransparency=1,Visible=false})
	self.surfaces={mobileSet(self.touch,1),mobileSet(self.touch,2)}
	self.fingers={}
	self:room(nil)
	self.touch:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		-- A rotation changes the coordinate system of every held finger.
		self:releaseAllTouch()
		self:fit()
	end)
	self:fit()
	UIS.TouchStarted:Connect(function(input) self:pressTouch(input) end)
	UIS.TouchMoved:Connect(function(input) self:moveTouch(input) end)
	UIS.TouchEnded:Connect(function(input) self:releaseTouch(input) end)
end
function Controls:releaseAllTouch()
	for _,held in self.fingers do self:releaseTouch(held.input) end
end
function Controls:clear()
	self:releaseAllTouch()
	self.model:clear()
	self.navLock={}
end
function Controls:showTouch(visible,allow)
	if allow~=nil then self.acceptTouch=allow end
	if not self.acceptTouch and next(self.fingers) then self:releaseAllTouch() end
	self.touch.Visible=visible and self.active and self.acceptTouch
end
function Controls:rebind()
	for group,keys in self.model.keys do
		for i,key in keys do self.bindings[group][i].KeyCode=K[key] end
	end
end
function Controls:stop()
	self.active=false
	self.context.Enabled=false
	self:clear()
	self:showTouch(false,false)
end
function Controls:start(count,starter)
	self:stop()
	-- Both panes remain visible online. Only one physical pad, touch
	-- surface or keyboard row belongs to this device.
	self.model:start(if self.model.onlineSeat then 1 else count,devices(),starter)
	self:resume(nil)
end
function Controls:resume(state)
	-- Keep the assigned controllers and last-used prompts across the menu.
	self:clear()
	self.active=true
	self.context.Enabled=true
	self:fit()
	self:room(state)
	self:showTouch(UIS.PreferredInput==Enum.PreferredInput.Touch,true)
	for _,gamepad in UIS:GetConnectedGamepads() do
		for _,state in UIS:GetGamepadState(gamepad) do
			if state.KeyCode==K.Thumbstick1 then self.model:axis(gamepad.Name,state.Position.X,state.Position.Y) end
		end
	end
end
local padActions={ButtonA=5,ButtonX=6}
function Controls.new(gui,onKey)
	local model=Model.new()
	-- Keep phones single-player even when a paired pad becomes preferred.
	model.handheld=UIS.TouchEnabled and (UIS.AccelerometerEnabled or not UIS.KeyboardEnabled or not UIS.MouseEnabled)
	local self=setmetatable({model=model,bindings={{},{}},active=false,navLock={}},Controls)
	self:mobile(gui)
	local context=ui("InputContext",RS,{Name="RideControls",Priority=1000,Sink=true,Enabled=false})
	self.context=context
	for group,keys in model.keys do
		for j,key in keys do
			local a=ui("InputAction",context,{Name="P"..group.."_"..Model.actions[j],Type=Enum.InputActionType.Bool})
			self.bindings[group][j]=ui("InputBinding",a,{KeyCode=K[key]})
			a.Pressed:Connect(function()
				if self.active and not blocked() then model:button(group,j,true) end
			end)
			a.Released:Connect(function() model:button(group,j,false) end)
		end
	end
	-- A single IAS thumbstick action merges controllers. Read gamepad events
	-- with their actual slot to preserve local multiplayer and raw stick radius.
	UIS.InputBegan:Connect(function(input)
		if blocked() then return end
		local kind=input.UserInputType
		local pad=padId(kind,input.KeyCode.Name)
		if kind~=Enum.UserInputType.Keyboard and not pad then return end
		local key=input.KeyCode.Name
		if pad then
			self.usingPad=true
			if not model.slots[pad] then model:connect(pad) end
			if self.active and padActions[key] then model:button(pad,padActions[key],true) end
		else
			self.usingPad=false
		end
		onKey(key,pad)
	end)
	UIS.InputEnded:Connect(function(input)
		local pad=padId(input.UserInputType,input.KeyCode.Name)
		local action=padActions[input.KeyCode.Name]
		if pad and action then model:button(pad,action,false) end
	end)
	UIS.InputChanged:Connect(function(input)
		if input.KeyCode~=K.Thumbstick1 or blocked() then return end
		local id=padId(input.UserInputType)
		if not id then return end
		local x,y=input.Position.X,input.Position.Y
		model:axis(id,x,y)
		local strength=math.max(math.abs(x),math.abs(y))
		if strength<.35 then self.navLock[id]=nil end
		if not self.active and not self.navLock[id] and strength>.65 then
			self.navLock[id]=true
			onKey(if math.abs(x)>math.abs(y) then (if x>0 then "DPadRight" else "DPadLeft")
				else (if y>0 then "DPadUp" else "DPadDown"),id)
		end
	end)
	UIS.GamepadConnected:Connect(function(id)
		model:connect(id.Name,if model.count==2 and not next(model.slots) then 2 else nil)
	end)
	UIS.GamepadDisconnected:Connect(function(id)
		model:disconnect(id.Name)
		self.navLock[id.Name]=nil
		local connected=devices()
		self.usingPad=self.usingPad and #connected>0
		for _,other in connected do model:connect(other) end
	end)
	UIS.WindowFocusReleased:Connect(function() self:clear() end)
	UIS.TextBoxFocused:Connect(function() self:clear() end)
	GuiService.MenuOpened:Connect(function() self:clear() end)
	return self
end
return Controls
