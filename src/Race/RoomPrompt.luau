-- The keyboard and gamepad prompts use original 3D letter outlines,
-- baked once into a 256 square atlas. Keep the binding printed on the
-- key separate, including punctuation, unassigned pads and remaps.
local Display=require(script.Parent.Display)
local Input=require(script.Parent.InputModel)
local Layout=require(script.Parent.TouchLayout)
local Lens=require(script.Parent.StoryCamera)
local ui,rect,label=Display.ui,Display.rect,Display.label
local S,O,V=UDim2.fromScale,UDim2.fromOffset,Vector2.new
local rgb=Color3.fromRGB
local hot,ink=rgb(255,86,45),rgb(17,17,36)
local dark=rgb(5,3,10)
local Prompt={}
Prompt.__index=Prompt

local function plate(parent,name,click)
	local b=rect(parent,0,0,1,1,dark,1)
	b.Name=name
	local btn=ui("TextButton",b,{Name=name,Text="",Size=S(1,1),Selectable=false,BackgroundTransparency=1,AutoButtonColor=false})
	btn.Activated:Connect(click)
	return b
end
local function printWord(face,font)
	if font then
		local f=ui("ImageLabel",face,{Name="Legend",ImageContent=font.art,BackgroundTransparency=1,ImageColor3=hot,
			ImageRectSize=V(256,32),Position=S(.04,.067),Size=S(.92,.866)})
		return function(word)
			f.Name=word
			f.ImageRectOffset=V(0,font.map[word]*32)
		end
	end
	local text=label(face,"",.05,.03,.9,.94,hot,Enum.Font.Gotham)
	text.TextStrokeTransparency=1
	return function(word) text.Text=word end
end
local function keyboard(parent)
	local plate=rect(parent,0,0,1,1,rgb(184,200,240))
	ui("UICorner",plate,{CornerRadius=UDim.new(.119,0)})
	ui("UIStroke",plate,{Color=rgb(49,46,86),Thickness=1.5})
	ui("UIGradient",plate,{Color=ColorSequence.new({
		ColorSequenceKeypoint.new(0,rgb(140,153,191)),ColorSequenceKeypoint.new(.26,rgb(235,237,255)),
		ColorSequenceKeypoint.new(.68,rgb(179,176,223)),ColorSequenceKeypoint.new(1,rgb(75,88,128))}),Rotation=113})
	local text=label(plate,"",.038,.039,.92,.88,ink,Enum.Font.RobotoMono)
	text.TextStrokeTransparency=1
	return plate,text
end
local function padKey(parent)
	local b=rect(parent,0,0,1,1,dark)
	b.AnchorPoint=V(.5,.5)
	ui("UICorner",b,{CornerRadius=UDim.new(1,0)})
	ui("UIStroke",b,{Color=rgb(57,61,85),Thickness=1.4})
	local text=label(b,"A",.086,.053,.828,.872,rgb(95,239,45),Enum.Font.GothamBold)
	text.TextStrokeTransparency=1
	return b,text
end
local function keyText(f,value)
	f.Text=value
	f.Font=if value=="." or value=="," then Enum.Font.GothamBlack else Enum.Font.RobotoMono
end
local function fit(box,x,y,w,h)
	box.Position=S(x,y)
	box.Size=S(w,h)
end

function Prompt.new(parent,art,click,second)
	local self=setmetatable({},Prompt)
	self.root=plate(parent,if second then "JoinP2" else "Use",click)
	self.root.AnchorPoint=V(if second then 1 else 0,1)
	self.root.Visible=false
	self.motion=ui("UIScale",self.root,{Scale=1})
	self.upper=rect(self.root,0,0,1,1,dark,.035)
	self.lower=rect(self.root,0,0,1,1,dark,.035)
	self.top=printWord(self.upper,art)
	self.main=printWord(self.lower,art)
	self.cap,self.letter=keyboard(self.root)
	self.pad,self.icon=padKey(self.root)
	if not second then
		self.left,self.a=keyboard(self.root)
		self.right,self.d=keyboard(self.root)
	end
	return self
end

function Prompt:layout(verb,pad,key,keys,w,h,other,raised)
	local pick=verb=="SELECT"
	local join=verb=="TO JOIN"
	local both=join and not pad
	local device=if pad then "pad" elseif both then "both" else "keyboard"
	local x,y=keys[1],keys[2]
	if self.verb==verb and self.device==device and self.key==key and self.x==x and self.y==y
		and self.w==w and self.h==h and self.raised==raised then return end
	self.raised=raised
	self.w,self.h,self.key,self.x,self.y,self.device,self.verb=w,h,key,x,y,device,verb
	local width=math.max(89,math.min(w*(if w<h*1.16 then .443 else .249),h*.448))
	local scale=if join then .54 elseif pick then .374 else .32
	local height=math.max(36,width*scale)
	if not pick and not join then width*=.79 end
	if raised then
		local cx,cy=Layout.prompt(w,h,join)
		self.root.AnchorPoint=V(.5,if join then .5 else 1)
		self.root.Position=O(cx,cy)
	else
		self.root.AnchorPoint=V(if other then 1 else 0,1)
		self.root.Position=S(if other then .982 else .018,.977)
	end
	self.root.Size=O(width,height)
	if self.left then
		self.left.Visible,self.right.Visible=pick,pick
	end
	self.icon.Text=if not pad then "A" else key
	self.icon.TextColor3=if key=="X" and pad then rgb(80,174,255) else rgb(95,239,45)
	self.cap.Visible=not pad
	self.pad.Visible=pad or both
	self.upper.Visible=pick or join
	self.lower.Visible=true
	keyText(self.letter,key)
	self.main(verb)
	if join and raised then
		self.upper.Visible=false
		self.root.Size=O(width*.75,math.max(44,height*.57))
		self.main("PRESS")
		fit(self.lower,0,.1,.67,.8)
		self.pad.Size=O(height*.44,height*.44)
		self.pad.Position=S(.84,.5)
	elseif join then
		self.top("PRESS")
		fit(self.upper,0,0,if pad then .66 else .499,.408)
		fit(self.lower,0,.499,1,.501)
		fit(self.cap,.543,0,.232,.406)
		self.pad.Size=O(height*.382,height*.382)
		self.pad.Position=S(if pad then .833 else .9,.206)
	elseif pick then
		self.top("CYCLE")
		fit(self.upper,.438,0,.562,.449)
		fit(self.left,0,0,.189,.449)
		fit(self.right,.212,0,.189,.449)
		keyText(self.a,if pad then "<" else Input.display(x))
		keyText(self.d,if pad then ">" else Input.display(y))
		fit(self.lower,0,.546,.778,.454)
		fit(self.cap,.804,.546,.196,.454)
		self.pad.Size=O(height*.44,height*.44)
		self.pad.Position=S(.9,.773)
	else
		fit(self.lower,0,.278,.707,.722)
		fit(self.cap,.741,.278,.259,.722)
		local length=height*.653
		self.pad.Size=O(length,length)
		self.pad.Position=S(.873,.64)
	end
end

function Prompt:show(verb,pad,key,keys,dim,other,raised,age,dismiss)
	local visible=verb~="" and age>0
	if self.root.Visible~=visible then self.root.Visible=visible end
	if not visible then return end
	self:layout(verb,pad,key,keys,dim.X,dim.Y,other,raised)
	local scale=if dismiss then (1-math.min(1,age/.3))^2 else Lens.back(age/.5)
	self.motion.Scale=math.max(.012,scale)
end
return Prompt
