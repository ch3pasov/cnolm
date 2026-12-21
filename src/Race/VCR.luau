-- Layout a line from the original monospaced typeface, scaled as a unit.
-- The EditableImage atlas is shared by all labels in the current view.
local VCR={}
local V,S=Vector2.new,UDim2.fromScale
local white=Color3.new(1,1,1)

function VCR.line(parent,caption,ink)
	local text=Instance.new("TextLabel")
	text.Name="Caption"
	text.Size=S(1,1)
	text.BackgroundTransparency=1
	text.Font=Enum.Font.RobotoMono
	text.TextScaled=true
	text.TextColor3=ink or white
	text.TextStrokeTransparency=.8
	text.Text=""
	text.Parent=parent
	local line=Instance.new("Frame")
	line.Name="Glyphs"
	line.AnchorPoint=V(.5,.5)
	line.Position=S(.5,.5)
	line.Size=S(1,1)
	line.BackgroundTransparency=1
	line.Parent=text
	local fit=Instance.new("UIAspectRatioConstraint")
	fit.AspectType=Enum.AspectType.FitWithinMaxSize
	fit.Parent=line
	local tiles={}
	local value
	local font
	local function set(label,atlas)
		if label==value and atlas==font then return end
		value,font=label,atlas
		local n=if atlas then #label else 0
		text.Text=if atlas then "" else label
		text.Name=if label=="" then "Caption" else label
		fit.AspectRatio=math.max(1,(n*24+8)/48)
		local stride=1/math.max(n+1/3,2)
		for i=1,n do
			local index=math.clamp(string.byte(label,i)-32,0,95)
			local tile=tiles[i]
			if not tile then
				tile=Instance.new("ImageLabel")
				tile.Name="VCR"
				tile.BackgroundTransparency=1
				tile.ImageRectSize=V(32,48)
				tile.ImageColor3=ink or white
				tile.Parent=line
				tiles[i]=tile
			end
			tile.Position=S(.5+stride*(i-.5-n/2-2/3),0)
			tile.Size=S(stride*4/3,1)
			tile.ImageRectOffset=V((index%16)*32,math.floor(index/16)*48)
			tile.ImageContent=Content.fromObject(atlas)
			tile.Visible=index~=0
		end
		for i=n+1,#tiles do tiles[i].Visible=false tiles[i].ImageContent=Content.none end
	end
	set(caption,nil)
	return set,text
end
return VCR
