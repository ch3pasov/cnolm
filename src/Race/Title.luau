local UIS=game:GetService("UserInputService")
local Display=require(script.Parent.Display)
local Options=require(script.Parent.Options)
local Motion=require(script.Parent.TitleMotion)
local Media=require(script.Parent.Media)
local Layout=require(script.Parent.TouchLayout)
local Title={}
Title.__index=Title
local S,O=UDim2.fromScale,UDim2.fromOffset
local V,rgb=Vector2.new,Color3.fromRGB
local ui,rect,label=Display.ui,Display.rect,Display.label
local cream,pink,black=rgb(255,249,229),rgb(250,0,164),rgb(0,0,0)
local function art(parent,name,x,y,w,h)
	return ui("ImageLabel",parent,{Name=name,Position=O(x,y),Size=O(w,h),BackgroundTransparency=1})
end
local function tap(parent,name,x,y,w,h,callback)
	local b=ui("TextButton",parent,{Name=name,Position=O(x,y),Size=O(w,h),Text="",Selectable=false,
		AutoButtonColor=false,BackgroundTransparency=1,BorderSizePixel=0})
	b.Activated:Connect(callback)
	return b
end
local function focus(b)
	return ui("UIStroke",b,{ApplyStrokeMode=Enum.ApplyStrokeMode.Border,Color=cream,Transparency=.16,
		Thickness=2,Enabled=false})
end
local function bind(image,handle)
	image.ImageContent=if handle then Content.fromObject(handle) else Content.none
end
local function cut(image,handle,x,y,w,h)
	bind(image,handle)
	image.ImageRectOffset=V(x,y)
	image.ImageRectSize=V(w,h)
end
function Title:light()
	local step,a,b,t=Motion.light(self.clock,self.settings.vhs)
	if self.lastLight==step or not self.field then return end
	Motion.lightPixels(self.shadeBuffer,self.field,a,b,t)
	self.shadeImage:WritePixelsBuffer(Vector2.zero,V(40,24),self.shadeBuffer)
	self.lastLight=step
end

local function resize(self,dim)
	local w,h=dim.X,dim.Y
	local aspect=w/math.max(h,1)
	local scale=math.min(w/570,h/768)
	local touch=UIS.PreferredInput==Enum.PreferredInput.Touch
	self.touch=touch
	self.opts:layout(dim,touch)
	self.centerScale.Scale=math.max(.1,scale)
	self.orbitScale.Scale=self.centerScale.Scale
	local logoScale=math.min(h/768,w/810)
	self.brand.Size=O(246*logoScale,94*logoScale)
	self.brand.Position=O(9*logoScale,h-117*logoScale)
	if touch then
		local _,_,tall,zoom,hitW,hitH=Layout.menu(w,h)
		local centre=if tall then 580 else 562
		local playY=centre
		local optionsY=centre+.99*hitH
		local function place(frame,y,width,height)
			frame.Position=O(513-width*.5,y-height*.5)
			frame.Size=O(width,height)
		end
		place(self.playArt,playY,226*zoom,85*zoom)
		place(self.optionArt,optionsY,226*zoom,60*zoom)
		place(self.playButton,playY,hitW,hitH*.98)
		place(self.optionsButton,optionsY,hitW,hitH*.98)
	else
		self.playArt.Position,self.playArt.Size=O(399,519),O(226,85)
		self.optionArt.Position,self.optionArt.Size=O(399,604),O(226,54)
		self.playButton.Position,self.playButton.Size=O(429,529),O(168,66)
		self.optionsButton.Position,self.optionsButton.Size=O(429,603),O(168,40)
	end
	local tiled=if aspect<1.54 then {"classic",1024,768}
		elseif aspect<2.08 then {"back",1280,720} else {"wide",1360,560}
	local name,bw,bh=unpack(tiled)
	if self.media.index.compact then bw,bh=bw*.5,bh*.5 end
	-- The reference uses a different camera frame at 4:3, 16:9 and ultrawide.
	-- Crop horizontally in portrait instead of crushing the two thrones.
	local width=math.max(w,math.min(bw/bh,1.05)*h)
	local seam=math.floor(w/2)
	local spill=math.floor((width-w)/2)
	for i,image in self.wings do
		local sz=if i==1 then seam else w-seam
		image.Position=O(if i==1 then -spill else seam,0)
		image.Size=O(sz+spill,h)
		self.marks[i].Position=image.Position
		self.marks[i].Size=image.Size
	end
	self.shade.Position=O(-spill,0)
	self.shade.Size=O(w+2*spill,h)
	if self.wingKey~=name and self.art and self.visible then
		if self.wingKey then
			for i,v in self.wings do
				bind(v)
				bind(self.marks[i])
				self.media:release(self.wingKey..(i-1))
				self.media:release(self.wingKey.."marks"..(i-1))
			end
		end
		for i,v in self.wings do
			local pixels=self.media:load(name..(i-1),bw/2+1,bh)
			local marks=self.media:load(name.."marks"..(i-1),bw/2+1,bh)
			cut(v,pixels,if i==1 then 0 else 1,0,bw/2,bh)
			cut(self.marks[i],marks,if i==1 then 0 else 1,0,bw/2,bh)
		end
		self.field=self.media:buffer(name.."field")
		self.lastLight=nil
		self:light()
		self.wingKey=name
	end
end

function Title:highlight(button,pointer)
	self.selected=button
	self.outline[1].Enabled=button==1 and not pointer
	self.outline[2].Enabled=button==2 and not pointer
	self.hover=if pointer then button else nil
end

function Title:set(name,value)
	self.settings[name]=value
	self.onSetting(self.settings,name)
end
function Title:defaults()
	self.settings={tutorial=true,music=10,sfx=10,full=true,vhs=true,hints=true}
	self.onSetting(self.settings)
end
function Title:opacity(main,panel)
	self.mainAlpha,self.panelAlpha=main,panel
	self.front.Visible=main>0 or not self.open
	self.brand.Visible=main>0 or not self.open
	self.logo.ImageTransparency=1-main
	self.brand.ImageTransparency=1-main
	self.playArt.ImageTransparency=1-main
	self.optionArt.ImageTransparency=1-main
	for _,stroke in self.outline do stroke.Transparency=1-.84*main end
	self.opts.root.GroupTransparency=1-panel
end

function Title:options(value,pad)
	if not self.visible or self.starting or self.open==value then return end
	self.open=value
	self.onSetting(self.settings,"options")
	self.front.Interactable=not value
	self.pressed=nil
	if value then
		self:highlight(nil)
		self.opts:open(self.font,pad)
	else
		self.opts:blur()
		self:highlight(if pad then 2 else nil)
	end
	self.cross={age=0,main=self.mainAlpha,panel=self.panelAlpha}
end

function Title:play(device)
	if not self.visible or self.open or self.starting or self.clock<self.fade then return end
	-- GameMenu.Starting fades Main before loading VapeScene. The tutorial
	-- flag chooses only the destination after the lounge.
	self.starting={device=device,alpha=self.mainAlpha}
	self.cross=nil
	self.front.Interactable=false
	self.onSetting(self.settings,"starting")
end

function Title:key(key,pad)
	if not self.visible or self.starting or self.clock<self.fade then return end
	if self.open then self.opts:key(key,pad) return end
	local group,binding=self.controls.model:find(key)
	if binding==5 then self:play(group)
	elseif key=="Down" or key=="DPadDown" or key=="Up" or key=="DPadUp" or key=="Tab" then
		self:highlight(if self.selected==2 then 1 else 2)
	elseif key=="O" or key=="ButtonSelect" then self:options(true,pad)
	elseif key=="Return" or key=="Space" or key=="ButtonA" or key=="ButtonStart" then
		if self.selected==2 then self:options(true,pad) else self:play(pad) end
	elseif pad and (key=="ButtonB" or key=="ButtonX" or key=="ButtonY") then
		self:play(pad)
	end
end

function Title:frame(i)
	local key=math.floor(i/8)
	if self.chunk~=key then
		self.spin=self.media:buffer("spin"..key)
		self.chunk=key
	end
	local side=self.spinSide
	local bytes=side*side*4
	buffer.copy(self.scratch,0,self.spin,i%8*bytes,bytes)
	self.handle:WritePixelsBuffer(Vector2.zero,V(side,side),self.scratch)
	self.last=i
end

function Title:load()
	self.art=true
	self.shadeImage=self.media:load("shade",40,24)
	self.shadeBuffer=buffer.create(40*24*4)
	bind(self.shade,self.shadeImage)
	resize(self,self.root.AbsoluteSize)
	self.font=self.media:load("font",512,288)
	local face=self.media:load("face",352,470)
	cut(self.logo,face,0,0,352,331)
	cut(self.playArt,face,63,331,226,85)
	cut(self.optionArt,face,63,416,226,54)
	bind(self.brand,self.media:load("brand",246,94))
	self.spinSide=if self.media.index.compact then self.media.index.compact.spin else 192
	local side=self.spinSide
	self.handle=self.media:load("rotation",side,side)
	self.scratch=buffer.create(side*side*4)
	self:frame(0)
	bind(self.coffin,self.handle)
end
function Title:unload()
	if self.basic then self.basic:destroy() self.basic=nil end
	for _,v in {self.wings[1],self.wings[2],self.marks[1],self.marks[2],self.shade,self.brand,self.logo,self.playArt,self.optionArt,self.coffin} do bind(v) end
	self.opts:close()
	self.shadeImage,self.shadeBuffer,self.field,self.lastLight=nil,nil,nil,nil
	self.font,self.handle,self.scratch,self.spin,self.wingKey,self.chunk=nil,nil,nil,nil,nil,nil
	self.media:destroy()
	self.art=false
end

function Title:simplify(err)
	warn("CNOLM | Title graphics fallback",err)
	self:unload()
	resize(self,self.root.AbsoluteSize)
	self.basic=require(script.Parent.TitleBasic).new(self)
	self.fallback.Visible=true
	if self.open then self.opts:open(nil,self.controls.usingPad) end
end

function Title:layout()
	-- Rotating a device can switch to a different pair of background
	-- textures after load. Keep PLAY and the open options usable even
	-- if only the second half of the new image hits the memory limit.
	local ok,err=pcall(resize,self,self.root.AbsoluteSize)
	if not ok then
		if not self.art then error(err) end
		self:simplify(err)
	end
end

function Title:show()
	self.starting=nil
	self.visible=true
	self.clock=0
	self.open=false
	self.fade=if self.shown then 1 else 4/3
	self.shown=true
	self.cross=nil
	self.pressed=nil
	self.front.Interactable=true
	self:opacity(0,0)
	self.root.Visible=true
	self.front.Visible=true
	self.brand.Visible=true
	self:highlight(nil)
	local ok,err=pcall(function() self:load() end)
	if not ok then self:simplify(err) end
	self.fallback.Visible=not ok
end

function Title:hide()
	self.visible=false
	self.open=false
	self.root.Visible=false
	self:unload()
end

function Title:step(dt)
	self.clock+=dt
	local cross=self.cross
	if self.starting then
		local start=self.starting
		start.alpha=math.max(0,start.alpha-dt)
		self:opacity(start.alpha,0)
		if start.alpha<1e-6 then
			self.starting=nil
			self.onPlay(if self.settings.tutorial then 0 else 1,1,start.device)
			return
		end
	elseif cross then
		cross.age+=dt
		self:opacity(Motion.panel(cross.main,if self.open then 0 else 1,cross.age),
			Motion.panel(cross.panel,if self.open then 1 else 0,cross.age))
		if cross.age>=1 then
			self.cross=nil
			if not self.open then self.opts:close() end
		end
	elseif not self.open and self.mainAlpha<1 then
		self:opacity(Motion.face(self.clock,self.fade),0)
	end
	for i,image in self.keys do
		local old=image.ImageColor3.R
		local n=Motion.tint(old,self.pressed==i,self.hover==i,dt)
		if n~=old then image.ImageColor3=Color3.new(n,n,n) end
	end
	local touch=UIS.PreferredInput==Enum.PreferredInput.Touch
	if touch~=self.touch then self:layout() end
	if self.basic then self.basic:step(Motion.angle(self.clock)) end
	if not self.art then return end
	self:light()
	local frame=Motion.angle(self.clock)
	if frame~=self.last then self:frame(frame) end
	-- Subtle field drift. Disable the animated portion for the clean option.
	local drift=if self.settings.vhs then math.sin(self.clock*2)*.7+math.sin(self.clock*31)*.24 else 0
	self.center.Position=UDim2.new(.5,drift,if touch then .47 else .5,0)
	self.orbit.Position=self.center.Position
	self.track.Visible=self.settings.vhs
	self.track.Position=S(0,(1-self.clock*.085)%1)
	self.track.BackgroundTransparency=.973+.011*math.sin(self.clock*53)
end

function Title.new(gui,controls,onPlay,onSetting)
	local self=setmetatable({controls=controls,onPlay=onPlay,onSetting=onSetting,visible=false,
		media=Media.new(script.Parent:WaitForChild("TitleData"))},Title)
	local root=rect(gui,0,0,1,1,rgb(15,35,20))
	root.Name="Title"
	root.ClipsDescendants=true
	root.Visible=false
	root.ZIndex=4
	self.root=root
	self.wings={art(root,"LeftThrone",0,0,0,0),art(root,"RightThrone",0,0,0,0)}
	self.shade=art(root,"MovingLight",0,0,0,0)
	-- Canvas/Wingdings Pattern is in front of the mesh, behind the
	-- buttons and logo. Only the 3D plate receives the travelling shadow.
	local orbit=ui("Frame",root,{Name="Turntable",BackgroundTransparency=1,AnchorPoint=V(.5,.5),Position=S(.5,.5),Size=O(1024,768)})
	self.orbit=orbit
	self.orbitScale=ui("UIScale",orbit,{Scale=1})
	self.coffin=art(orbit,"Coffin",416,39,192,192)
	self.marks={art(root,"WingdingsLeft",0,0,0,0),art(root,"WingdingsRight",0,0,0,0)}
	local center=ui("Frame",root,{Name="Stage",BackgroundTransparency=1,AnchorPoint=V(.5,.5),Position=S(.5,.5),Size=O(1024,768)})
	self.center=center
	self.centerScale=ui("UIScale",center,{Scale=1})
	local main=rect(center,0,0,1,1,black,1)
	main.Name="Main"
	self.front=main
	self.logo=art(main,"CrapLogo",336,188,352,331)
	self.playArt=art(main,"PlayArt",399,519,226,85)
	self.optionArt=art(main,"OptionsArt",399,604,226,54)
	local spare=rect(main,0,0,1,1,black,1)
	self.fallback=spare
	label(spare,"☠",.40,.27,.20,.14,cream,Enum.Font.GothamBold)
	label(spare,"CRAP!",.31,.404,.38,.174,cream,Enum.Font.Arcade)
	label(spare,"NO ONE LOVES ME",.30,.588,.4,.045,cream,Enum.Font.RobotoMono)
	local play=tap(main,"Play",429,529,168,66,function() self:play() end)
	local options=tap(main,"Options",429,603,168,40,function() self:options(true) end)
	self.playButton,self.optionsButton=play,options
	self.outline={focus(play),focus(options)}
	self.keys={self.playArt,self.optionArt}
	for i,b in {play,options} do
		b.MouseEnter:Connect(function()
			if not self.open and not self.touch then self:highlight(i,true) end
		end)
		b.MouseButton1Down:Connect(function() if not self.open then self.pressed=i end end)
		b.MouseButton1Up:Connect(function() self.pressed=nil end)
		b.MouseLeave:Connect(function()
			if self.hover==i then self:highlight(nil) end
			if self.pressed==i then self.pressed=nil end
		end)
	end
	self.brand=art(root,"ArcaneKids",0,0,246,94)
	self.opts=Options.new(self,root)
	self.track=rect(root,0,0,1,.005,cream,.98)
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if self.visible then self:layout() end
	end)
	self:defaults()
	return self
end
return Title
