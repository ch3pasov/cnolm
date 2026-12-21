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
	elseif kind=="Restart" then
		local function xy(k) return 16+7*math.cos(k),16+7*math.sin(k) end
		local x,y=xy(-.45)
		for i=1,14 do
			local a,c=xy(-.45+i*.38)
			line(face,x,y,a,c)
			x,y=a,c
		end
		line(face,x,y,x+2.5,y-4)
		line(face,x,y,x+4,y+2.5)
	else
		line(face,10,9,19,16)
		line(face,10,23,19,16)
		line(face,10,9,10,23)
		line(face,22,9,22,23)
	end
	return b
end
function Actions.new(parent,kind,menu)
	local f=Instance.new("Frame")
	f.Name="Shortcuts"
	f.Size=O(if menu then 90 else 44,44)
	f.AnchorPoint=V(1,0)
	f.Position=UDim2.new(1,-6,0,4)
	f.BackgroundTransparency=1
	f.ZIndex=4
	f.Visible=false
	f.Parent=parent
	local secondary=if menu then icon(f,"Menu",0) else nil
	return f,icon(f,kind,if menu then 46 else 0),secondary
end
return Actions
