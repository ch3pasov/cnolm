-- Shared by the local game and the early, verified cloud opening. Requires
-- no track, character, main menu or text atlas to render the first frame.
local ui=require(script.Parent.Widget)
local S,O,V=UDim2.fromScale,UDim2.fromOffset,Vector2.new
local white,rgb=Color3.new(1,1,1),Color3.fromRGB
local Cards={}
local function rect(parent,x,y,w,h,color,alpha)
	return ui("Frame",parent,{Size=S(w,h),Position=S(x,y),BackgroundColor3=color,
		BackgroundTransparency=alpha or 0,BorderSizePixel=0})
end
local function logo(self,key)
	local bank=self.bank
	if bank.basic then
		local Display=require(script.Parent.Display)
		local text=if key=="miragecat" then "mirage cat" else "SNAKEOIL"
		local face=Display.label(self.set,text,.5,.5,.35,.24,rgb(36,17,56))
		face.AnchorPoint=V(.5,.5)
		face.ZIndex,face.TextStrokeTransparency=2,1
		local caption=if key=="miragecat" then "P H Y S I C   S Y S T E M" else "E  N  G  I  N  E"
		local subtitle=Display.label(face,caption,0,.88,1,.21,face.TextColor3,Enum.Font.RobotoMono)
		subtitle.TextStrokeTransparency=1
		face:GetPropertyChangedSignal("TextTransparency"):Connect(function() subtitle.TextTransparency=face.TextTransparency end)
		if key=="snakeoil" then face.Rotation=-7 end
		return face
	end
	return ui("ImageLabel",self.set,{Name=key,ImageContent=Content.fromObject(bank:image(key)),
		BackgroundTransparency=1,AnchorPoint=V(.5,.5),Position=S(.502,.502),ZIndex=2,ScaleType=Enum.ScaleType.Fit})
end
function Cards.create(self)
	local bg=rect(self.set,0,0,1,1,white)
	ui("UIGradient",bg,{Rotation=90,Color=ColorSequence.new({
		ColorSequenceKeypoint.new(0,rgb(185,255,244)),
		ColorSequenceKeypoint.new(.5,rgb(223,255,253)),
		ColorSequenceKeypoint.new(1,rgb(255,254,255)),
	})})
	self.cat=logo(self,"miragecat")
	self.snake=logo(self,"snakeoil")
	self.opacity=if self.bank.basic then "TextTransparency" else "ImageTransparency"
	self.iris=rect(self.set,0,0,1,1,white,1)
	self.iris.ZIndex=3
	if self.bank.basic then
		local Display=require(script.Parent.Display)
		local face=rect(self.set,0,0,1,1,rgb(238,226,239))
		face.ZIndex=2
		Display.label(face,"ARCANE  KIDS",.105,.34,.79,.21,rgb(255,202,80)).Rotation=-3
		Display.label(face,"T O K Y O    B R A N C H",.43,.565,.45,.057,rgb(69,37,98),Enum.Font.RobotoMono).Rotation=-3
		self.logo=face
		return
	end
	local v=ui("ViewportFrame",self.set,{Name="Arcane",ZIndex=2,BorderSizePixel=0})
	local cam=ui("Camera",v,{Name="Lens",FieldOfView=16})
	v.CurrentCamera=cam
	local stage=require(script.Parent.IntroStage)
	stage.floor(self.bank)
	cam.CFrame=CFrame.new(unpack(self.bank.index.Arcane.camera))
	local model=self.bank:clone("Arcane",v)
	self.shade=stage.mount(self.bank,v,model,ui)
	self.logo=v
end
local function ease(t) return 1-(1-math.clamp(t,0,1))^3 end
local function elastic(t)
	if t<=0 or t>=1 then return math.clamp(t,0,1) end
	local u=t*2-1
	local v=math.sin((u-.1125)*(2*math.pi)/.45)
	if u<0 then return -.5*2^(10*u)*v end
	return 1+.5*2^(-10*u)*v
end
function Cards.draw(self,st,acc)
	local age=math.max(0,(st.frames-st.cardStart-1)/60+acc)
	local t=5*(st.card-1)+age
	local w,h=self.set.AbsoluteSize.X,self.set.AbsoluteSize.Y
	local base=math.min(w,h*1.62)
	self.cat.Visible=t<7 and not (st.card==2 and st.cleared)
	self.snake.Visible=t>=5 and t<11 and not (st.card==3 and st.cleared)
	self.logo.Visible=t>=11
	if t<=7 then
		self.cat.Size=O(base*.308,h*(if self.bank.basic then .095 else .22))
		self.cat[self.opacity]=math.clamp(1-ease(t*.25)+ease((t-5)*.5),0,1)
	end
	if self.snake.Visible then
		self.snake.Size=O(base*.47,h*(if self.bank.basic then .16 else .43))
		self.snake.Position=S(.501,1.312-.81*elastic(t-5))
		self.snake[self.opacity]=1-ease((t-5)*.5)
	end
	if self.logo.Visible and self.shade then
		self.logo.CurrentCamera.FieldOfView=math.clamp(math.deg(2*math.atan(math.tan(math.rad(8))*1.62/math.max(.5,w/math.max(h,1)))),12,56)
		self.shade(t-10)
	end
	self.iris.BackgroundTransparency=if t<11 then 1-ease(t-10) elseif t<12 then ease(t-11) else 1-ease(t-15)
end
return Cards
