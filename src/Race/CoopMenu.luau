-- The lobby reuses the title's VCR atlas. Drop the atlas before starting
-- a level. The small in-game label and pause controls have no asset loads.
local ui=require(script.Parent.Widget)
local VCR=require(script.Parent.VCR)
local GuiService=game:GetService("GuiService")
local S,O,V,rgb=UDim2.fromScale,UDim2.fromOffset,Vector2.new,Color3.fromRGB
local ink,plum,cream=rgb(24,10,28),rgb(65,26,58),rgb(255,247,232)
local pink,lime,blue=rgb(244,0,145),rgb(163,254,87),rgb(123,243,255)
local Menu={}
Menu.__index=Menu

local function frame(parent,name,x,y,w,h,color)
	local f=ui("Frame",parent,{Name=name,Position=O(x,y),Size=O(w,h),BorderSizePixel=0,
		BackgroundColor3=color or ink,BackgroundTransparency=if color then 0 else 1})
	return f
end
local function text(parent,name,x,y,w,h,color)
	return ui("TextLabel",parent,{Name=name,Position=O(x,y),Size=O(w,h),BackgroundTransparency=1,
		Font=Enum.Font.RobotoMono,TextScaled=true,Text="",TextColor3=color,BorderSizePixel=0})
end
function Menu:layout()
	local dim=self.root.AbsoluteSize
	local top=math.max(8,GuiService.TopbarInset.Max.Y+4)
	local height=self.card.Size.Y.Offset
	local scale=math.clamp(math.min((dim.X-24)/440,(dim.Y-top-10)/height),.4,1.28)
	self.scale.Scale=scale
	self.card.Position=UDim2.new(.5,0,.5,math.max(0,top+(height*scale-dim.Y)/2))
	-- Keep the slot legend out of Roblox's menu on narrow portrait screens.
	self.badge.Position=UDim2.new(.5,0,0,if dim.X<550 then top else 6)
	self.invitation.Position=UDim2.new(1,-60,0,if dim.X<550 then top else 6)
end
function Menu.new(gui,callback)
	local self=setmetatable({root=gui,callback=callback,buttons={}},Menu)
	local badge=ui("Frame",gui,{Name="OnlineSeat",AnchorPoint=V(.5,0),Size=O(184,24),Visible=false,
		BackgroundColor3=ink,BackgroundTransparency=.18,BorderSizePixel=0,ZIndex=7})
	ui("UICorner",badge,{CornerRadius=UDim.new(0,4)})
	self.badge=badge
	self.left=text(badge,"P1",4,4,81,16,lime)
	self.right=text(badge,"P2",99,4,81,16,blue)
	self.divider=frame(badge,"Split",91,5,2,14,cream)
	self.divider.BackgroundTransparency=.45
	self.waiting=text(badge,"Waiting",6,4,172,16,cream)
	self.waiting.Visible=false
	local invite=ui("TextButton",gui,{Name="FriendInvite",AnchorPoint=V(1,0),Size=O(162,40),
		Text="JOIN FRIEND",Font=Enum.Font.RobotoMono,TextSize=17,TextColor3=ink,
		BackgroundColor3=lime,BorderSizePixel=0,Visible=false,Selectable=false,ZIndex=7})
	ui("UICorner",invite,{CornerRadius=UDim.new(0,5)})
	invite.Activated:Connect(function() callback("invitation") end)
	self.invitation=invite
	local shade=ui("Frame",gui,{Name="Online",Active=true,Visible=false,Size=S(1,1),
		BackgroundColor3=ink,BackgroundTransparency=.31,BorderSizePixel=0,ZIndex=10})
	self.shade=shade
	local card=frame(shade,"Lobby",0,0,440,286,ink)
	self.card=card
	card.AnchorPoint=V(.5,.5)
	self.scale=ui("UIScale",card,{Scale=1})
	ui("UICorner",card,{CornerRadius=UDim.new(0,7)})
	ui("UIStroke",card,{Color=plum,Thickness=2})
	frame(card,"Lane1",14,11,204,3,lime)
	frame(card,"Lane2",222,11,204,3,blue)
	self.heading=VCR.line(frame(card,"Heading",16,20,408,41),"",cream)
	self.note=text(card,"Note",14,63,412,24,cream)
	ui("UITextSizeConstraint",self.note,{MaxTextSize=17})
	for i=1,4 do
		local button=ui("TextButton",card,{Name="Choice"..i,Text="",Selectable=false,BackgroundColor3=plum,
			Size=O(390,48),Position=O(25,97+(i-1)*60),AutoButtonColor=false,BorderSizePixel=0})
		ui("UICorner",button,{CornerRadius=UDim.new(0,4)})
		local stroke=ui("UIStroke",button,{Color=cream,ApplyStrokeMode=Enum.ApplyStrokeMode.Border,
			Thickness=2,Enabled=false})
		local set=VCR.line(frame(button,"Label",8,7,374,34),"",cream)
		local row={face=button,set=set,stroke=stroke}
		self.buttons[i]=row
		button.MouseEnter:Connect(function() if button.Visible then self:focus(i) end end)
		-- An offer can refresh the rows between finger down and up.
		button.InputBegan:Connect(function(input)
			local kind=input.UserInputType
			if kind==Enum.UserInputType.Touch or kind==Enum.UserInputType.MouseButton1 then
				row.pressed=row.action
			end
		end)
		button.Activated:Connect(function()
			local action=row.pressed
			row.pressed=nil
			if not action or action==row.action then self:pick(i) end
		end)
	end
	self.pips={}
	for i=1,12 do
		self.pips[i]=frame(card,"Pulse",95+(i-1)*21,149,17,13,if i<=6 then lime else blue)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() self:layout() end)
	self:layout()
	return self
end
function Menu:slot(seat)
	self.badge.Visible=seat~=nil
	if not seat then return end
	self:winner(nil)
	self.left.Text=if seat==1 then "P1 YOU" else "P1"
	self.right.Text=if seat==2 then "P2 YOU" else "P2"
end
function Menu:winner(guest)
	if self.guest==guest then return end
	self.guest=guest
	self.left.Visible=not guest
	self.right.Visible=not guest
	self.divider.Visible=not guest
	self.waiting.Visible=guest~=nil
	if guest then self.waiting.Text="WAITING FOR P"..guest end
end
function Menu:focus(index)
	if not self.buttons[index].action then return end
	self.selected=index
	for i,row in self.buttons do
		row.stroke.Enabled=i==index
		row.face.BackgroundColor3=if i==index then pink else plum
	end
end
function Menu:show(heading,note,choices,font,progress,refresh)
	local keep=refresh and self.selected and self.buttons[self.selected].action
	self.card.Size=O(440,if choices[4] then 346 else 286)
	self.shade.Visible=true
	self.heading(heading,font)
	self.note.Text=note
	self.busy=progress
	self.elapsed=0
	self.selected=nil
	for i,row in self.buttons do
		local choice=choices[i]
		row.action=choice and choice[1]
		row.face.Visible=choice~=nil
		row.face.Name=if choice then choice[1] else "Choice"..i
		row.set(if choice then choice[2] else "",font)
		if row.action and (if keep then row.action==keep else not self.selected) then self.selected=i end
	end
	if keep and not self.selected then self.selected=#choices end
	for _,v in self.pips do v.Visible=progress==true end
	if self.selected then self:focus(self.selected) end
	self:layout()
end
function Menu:hide()
	self.shade.Visible=false
	self.heading("",nil)
	self.selected=nil
	for _,row in self.buttons do row.action=nil row.set("",nil) end
end
function Menu:step(dt)
	if not self.shade.Visible or not self.busy then return end
	self.elapsed+=dt
	local head=math.floor(self.elapsed*11)%15
	for i,v in self.pips do
		v.BackgroundTransparency=math.min(.83,math.abs(i-head)*.26)
	end
end
function Menu:pick(i)
	local row=i and self.buttons[i]
	if self.shade.Visible and row and row.action then self.callback(row.action) end
end
function Menu:key(key)
	local reverse=key=="Up" or key=="DPadUp"
	if self.selected and (reverse or key=="Down" or key=="DPadDown" or key=="Tab") then
		for j=1,#self.buttons do
			local i=1+(self.selected-1+(if reverse then -j else j))%#self.buttons
			if self.buttons[i].action then self:focus(i) break end
		end
	elseif key=="ButtonA" or key=="ButtonStart" or key=="Return" or key=="Space" or key=="C" then
		self:pick(self.selected)
	elseif key=="ButtonB" or key=="M" then self.callback("back") end
end
return Menu
