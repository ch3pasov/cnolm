-- Lightweight menu when even an EditableImage allocation was refused.
-- The stage, button hit regions, focus, layout and input remain shared.
local Art=require(script.Parent.Art)
local Display=require(script.Parent.Display)
local rect,ui,label=Display.rect,Display.ui,Display.label
local O=UDim2.fromOffset
local C,V,rgb=CFrame.new,Vector3.new,Color3.fromRGB
local Basic={}
Basic.__index=Basic
local paper=rgb(255,247,232)
local pink=rgb(245,8,149)
local black=rgb(21,17,36)
local function word(frame,text,x,y,w,h,color,font)
	local l=label(frame,text,x,y,w,h,color,font or Enum.Font.GothamBold)
	l.TextStrokeTransparency=.84
	return l
end
local function button(owner,color,caption,ink)
	local card=rect(owner,0,0,1,1,color)
	ui("UICorner",card,{CornerRadius=UDim.new(.12,0)})
	word(card,caption,.04,.08,.92,.8,ink,Enum.Font.Code)
	return card
end
function Basic.new(title)
	local self=setmetatable({},Basic)
	local ground=rect(title.wings[1],0,0,2,1,paper)
	ground.Name="SpareLight"
	self.background=ground
	ui("UIGradient",ground,{Rotation=81,Color=ColorSequence.new({
		ColorSequenceKeypoint.new(0,rgb(11,25,17)),
		ColorSequenceKeypoint.new(.54,rgb(35,76,57)),
		ColorSequenceKeypoint.new(1,rgb(106,148,71))})})
	local orbit=ui("ViewportFrame",title.orbit,{Name="CoffinModel",BackgroundTransparency=1,
		Position=O(373,12),Size=O(278,245),Ambient=rgb(174,144,134),
		LightColor=rgb(249,218,181),LightDirection=V(.65,-1,-.56).Unit})
	self.view=orbit
	orbit.CurrentCamera=ui("Camera",orbit,{FieldOfView=36,CFrame=C(0,0,4.4)})
	local coffin=Art.coffin(0,false)
	coffin.Parent=orbit
	self.coffin=coffin
	-- Title paints the original Wingdings texture when images are available.
	-- Unsupported text substitutes render as boxes on some clients.
	self.play=button(title.playButton,pink,"PLAY",paper)
	self.play.Visible=not title.onResume
	self.options=button(title.optionsButton,rgb(128,118,133),"OPTIONS",black)
	self:step(0)
	return self
end
function Basic:step(frame)
	if frame==self.frame then return end
	self.frame=frame
	self.coffin:PivotTo(CFrame.Angles(.55,frame*math.pi/240,.25)*CFrame.Angles(0,0,.3))
end
function Basic:destroy()
	for _,item in {self.play,self.options,self.view,self.background} do item:Destroy() end
end
return Basic
