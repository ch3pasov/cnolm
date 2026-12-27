-- The original has no permanent HUD for shortcuts. These targets are
-- mounted only for touch input. A switch back to a pad hides them.
local Actions={}
local O=UDim2.fromOffset
local V=Vector2.new
local tint=Color3.fromRGB(255,250,239)

local function line(parent,x,y,a,b)
	local v=V(a-x,b-y)
	local f=Instance.new("Frame")
	f.AnchorPoint=V(.5,.5)
	f.Position=O((a+x)*.5,(b+y)*.5)
	f.Rotation=math.deg(math.atan2(v.Y,v.X))
	f.Size=O(v.Magnitude+1,2)
	f.BorderSizePixel=0
	f.BackgroundColor3=tint
	f.BackgroundTransparency=.08
	f.Parent=parent
end
local function icon(parent,kind,at)
	local b=Instance.new("TextButton")
	b.Name=kind
	b.Size=O(44,44)
	b.Position=O(at,0)
	b.Text=""
	b.Selectable=false
	b.BackgroundTransparency=1
	b.Parent=parent
	local face=Instance.new("Frame")
	face.Size=O(32,32)
	face.Position=O(6,6)
	face.BorderSizePixel=0
	face.BackgroundColor3=Color3.fromRGB(12,6,26)
	face.BackgroundTransparency=.36
	face.Parent=b
	local corner=Instance.new("UICorner")
	corner.CornerRadius=UDim.new(1,0)
	corner.Parent=face
	if kind=="Menu" then
		for y=10,22,6 do line(face,9,y,23,y) end
	else
		line(face,10,9,19,16)
		line(face,10,23,19,16)
		line(face,10,9,10,23)
		line(face,22,9,22,23)
	end
	return b,face
end

-- Confirm the same action twice. Advancing from the film to the score
-- screen (or leaving and returning to the room) cancels the first tap.
function Actions.confirm(button,feedback,action)
	local pending
	local function cancel()
		if pending then
			pending=nil
			feedback(false)
		end
	end
	local function press()
		if pending and os.clock()<pending then
			cancel()
			action()
			return
		end
		local deadline=os.clock()+2.2
		pending=deadline
		feedback(true)
		task.delay(2.2,function()
			if pending==deadline and button.Parent then cancel() end
		end)
	end
	button.Activated:Connect(press)
	return cancel,press
end

function Actions.new(parent,kind,action)
	local f=Instance.new("Frame")
	f.Name="Shortcuts"
	f.Size=O(44,44)
	f.AnchorPoint=V(1,0)
	f.Position=UDim2.new(1,-6,0,4)
	f.BackgroundTransparency=1
	f.ZIndex=4
	f.Visible=false
	f.Parent=parent
	local button,face=icon(f,kind,0)
	local resting=face.BackgroundColor3
	local hint=Instance.new("TextLabel")
	hint.Name="Confirm"
	hint.AnchorPoint=V(1,0)
	hint.Position=UDim2.new(1,-5,1,1)
	hint.Size=O(180,32)
	hint.Font=Enum.Font.RobotoMono
	hint.TextSize=14
	hint.TextColor3=tint
	hint.BackgroundColor3=resting
	hint.BackgroundTransparency=.09
	hint.BorderSizePixel=0
	hint.Visible=false
	hint.Parent=f
	local corner=Instance.new("UICorner")
	corner.CornerRadius=UDim.new(0,6)
	corner.Parent=hint
	local cancel=Actions.confirm(button,function(armed)
		hint.Text=if kind=="Menu" or f:GetAttribute("End") then "TAP AGAIN FOR MENU" else "TAP AGAIN TO SKIP"
		hint.Visible=armed
		face.BackgroundColor3=if armed then Color3.fromRGB(215,0,124) else resting
		face.BackgroundTransparency=if armed then .05 else .36
	end,action)
	f:GetPropertyChangedSignal("Visible"):Connect(cancel)
	f:GetAttributeChangedSignal("End"):Connect(cancel)
	return f
end
return Actions
