local UIS=game:GetService("UserInputService")
local GuiService=game:GetService("GuiService")
local Display=require(script.Parent.Display)
local Input=require(script.Parent.InputModel)
local VCR=require(script.Parent.VCR)
local Layout=require(script.Parent.TouchLayout)
local ui=Display.ui
local S,O=UDim2.fromScale,UDim2.fromOffset
local V,rgb=Vector2.new,Color3.fromRGB
local pink,berry,lime,cream,orchid=rgb(248,0,151),rgb(47,19,41),rgb(159,251,70),rgb(255,246,227),rgb(254,142,212)
local Options={}
Options.__index=Options
local directions={Left={-1,0},Right={1,0},Up={0,-1},Down={0,1},DPadLeft={-1,0},DPadRight={1,0},DPadUp={0,-1},DPadDown={0,1}}

local function panel(parent,name,x,y,w,h,ink,kind)
	local p=ui(kind or "Frame",parent,{Name=name,Size=O(w,h),Position=O(x,y),BorderSizePixel=0,BackgroundColor3=ink or berry})
	if kind then
		p.Text=""
		p.AutoButtonColor=false
		p.Selectable=false
	end
	ui("UICorner",p,{CornerRadius=UDim.new(0,5)})
	return p
end

local function caption(parent,value,x,y,w,h,tint)
	local holder=ui("Frame",parent,{Name="Type",Size=O(w,h),Position=O(x,y),BackgroundTransparency=1})
	local set=VCR.line(holder,value,tint)
	return {set=set,value=value,holder=holder}
end

local function box(face,x,y,w,h)
	face.Position=O(x,y)
	face.Size=O(w,h)
end
function Options:layout(dim,touch)
	local w,h,scale,wide,center=Layout.settings(dim.X,math.max(dim.Y,1),touch,GuiService.TopbarInset.Max.Y)
	self.root.Size=O(w,h)
	self.scale.Scale=scale
	self.root.Position=S(.5,center)
	-- This is the size Roblox actually gives this client. The game cannot
	-- set an operating-system display mode from a LocalScript.
	local dimensions=string.format("%d x %d",math.round(dim.X),math.round(dim.Y))
	if self.sizeLabel.value~=dimensions then
		self.sizeLabel.value=dimensions
		self.sizeLabel.set(dimensions,self.font)
	end
	if self.touch==touch and self.wide==wide then return end
	self.touch,self.wide=touch,wide
	self.drag,self.pointer,self.capture=nil,nil,nil
	for _,frame in self.keyboard do frame.Visible=not touch end
	if touch and self.focus and self.focus.row>3 then self.focus=nil end
	local root=self.root
	local x=0
	local y=74
	local bw=512
	box(root.Flags,x,y,bw,if wide then 123 else 74)
	for i,b in self.rows[2] do
		local width=(bw-12)/#self.rows[2]
		box(b.face,x+8+(i-1)*width,y+4,width-4,if wide then 115 else 66)
		local side=if wide then 47 else 32
		box(b.face.Box,if wide then (width-4-side)/2 else 1,if wide then 8 else 17,47,47)
		b.face.Box.UIScale.Scale=side/47
		for j,line in b.lines do
			local left=if wide then 2 else 35
			box(line.holder,left,(if wide then 61 else 8)+(j-1)*24,width-left-6,24)
		end
	end
	y=if wide then 208 else 155
	box(root.Audio,x,y,bw,if touch then 91 else 74)
	for i,b in self.rows[3] do
		local width=239
		box(b.face,x+10+(i-1)*(width+14),y+3,width,if touch then 84 else 68)
		box(b.title.holder,5,if touch then 9 else 4,width-10,29)
		box(b.rail,54,if touch then 55 else 45,131,8)
		b.knob.Size=if touch then O(32,32) else O(22,22)
	end
	if self.root.Visible then self:refresh() end
end

function Options:refresh()
	local settings=self.menu.settings
	local keys=self.menu.controls.model.keys
	for _,row in self.rows do
		for _,b in row do
			local focus=self.focus==b
			b.stroke.Enabled=focus or b.hover
			b.stroke.Color=if focus then cream else orchid
			if b.flag then
				b.check.Visible=settings[b.flag]
			elseif b.slider then
				b.knob.Position=S(settings[b.slider]/10,.5)
			elseif b.group then
				local value=Input.actions[b.id].."  "..Input.display(keys[b.group][b.id])
				if self.capture==b then value="Press Any Key" end
				if b==self.rejected then value=self.reason end
				b.text.value=value
			end
		end
	end
	for _,label in self.labels do label.set(label.value,self.font) end
end

function Options:blur()
	self.root.Interactable=false
	self.capture,self.drag,self.rejected,self.focus=nil,nil,nil,nil
end

function Options:close()
	self:blur()
	self.root.Visible=false
	self.font=nil
	for _,label in self.labels do label.set("",nil) end
end

function Options:open(font,pad)
	self.root.Interactable=true
	self.root.Visible=true
	self.font=font
	self.focus=if pad then self.rows[2][1] else nil
	for _,row in self.rows do
		for _,b in row do
			b.hover=false
		end
	end
	self:refresh()
end

function Options:activate(b)
	if not self.menu.open then return end
	self.rejected=nil
	if self.capture then
		self.capture=nil
		self:refresh()
		if b.group then return end
	end
	b.click()
	self:refresh()
end

function Options:move(dx,dy)
	if not self.focus then self.focus=self.rows[2][1] end
	local b=self.focus
	local row=self.rows[b.row]
	if b.slider and dx~=0 then
		self.menu:set(b.slider,math.clamp(self.menu.settings[b.slider]+dx,0,10))
	elseif dx~=0 then
		self.focus=row[1+(b.col-1+dx)%#row]
	else
		local other=self.rows[1+(b.row-1+dy)%(if self.touch then 3 else #self.rows)]
		self.focus=other[1+math.floor((b.col-.5)*#other/#row)]
	end
	self:refresh()
end

function Options:key(key,pad)
	if self.capture then
		local b=self.capture
		if pad and key~="ButtonB" then return end
		self.capture=nil
		if key~="Escape" and key~="ButtonB" then
			local ok,reason=self.menu.controls.model:bind(b.group,b.id,key)
			if ok then self.menu.controls:rebind()
			else
				self.rejected=b
				self.reason=reason
				task.delay(.75,function()
					if self.rejected==b then self.rejected=nil self:refresh() end
				end)
			end
		end
		self:refresh()
	elseif key=="ButtonB" or key=="M" or key=="O" or key=="ButtonSelect" or key=="Escape" or key=="Backspace" then
		self.menu:options(false,pad)
	elseif directions[key] then
		self:move(unpack(directions[key]))
	elseif key=="ButtonA" or key=="Return" or key=="Space" or key==self.menu.controls.model.keys[1][5] then
		if self.focus and not (self.focus.group and pad) then self:activate(self.focus) end
	end
end

function Options.new(menu,parent)
	local self=setmetatable({menu=menu,rows={},labels={},keyboard={}},Options)
	local base=ui("CanvasGroup",parent,{Name="OptionsPanel",Visible=false,GroupTransparency=1,AnchorPoint=V(.5,.5),Position=S(.5,.487),
		Size=O(512,488),BackgroundTransparency=1})
	self.root=base
	self.scale=ui("UIScale",base,{Scale=1})
	local function letter(...)
		local result=caption(...)
		table.insert(self.labels,result)
		return result
	end
	local function control(row,name,x,y,w,h,ink,fn)
		local f=panel(base,name,x,y,w,h,ink,"TextButton")
		local r=self.rows[row] or {}
		self.rows[row]=r
		local b={face=f,row=row,col=#r+1,click=fn}
		b.stroke=ui("UIStroke",f,{ApplyStrokeMode=Enum.ApplyStrokeMode.Border,Thickness=2.5,Enabled=false,Color=cream})
		f.Activated:Connect(function() if not b.slider then self:activate(b) end end)
		f.MouseEnter:Connect(function()
			if menu.open and UIS.PreferredInput==Enum.PreferredInput.KeyboardAndMouse then b.hover=true self.focus=nil self:refresh() end
		end)
		f.MouseLeave:Connect(function() b.hover=false self:refresh() end)
		table.insert(r,b)
		return b
	end
	local back=control(1,"Back",4,4,126,52,pink,function() menu:options(false) end)
	letter(back.face,"BACK",6,8,114,36)
	self.sizeLabel=letter(base,"",143,14,194,32,cream)
	local reset=control(1,"Reset",350,4,158,52,pink,function()
		menu.controls.model:resetKeys()
		menu.controls:rebind()
		menu:defaults()
	end)
	letter(reset.face,"RESET",5,0,148,26)
	letter(reset.face,"OPTIONS",5,24,148,26)
	panel(base,"Flags",0,74,512,74)
	for i,option in {{"tutorial","PLAY","TUTORIAL"},{"hints","SHOW","HINTS"},{"vhs","VHS","EFFECTS"},{"full","FULL","DETAIL"},{"vanilla","VANILLA","GAME"}} do
		local name=option[1]
		local b=control(2,name,8+(i-1)*100,78,96,66,berry,function()
			menu:set(name,not menu.settings[name])
		end)
		b.flag=name
		local box=panel(b.face,"Box",2,9,47,47,lime)
		ui("UIScale",box,{Scale=1})
		b.check=panel(box,"Tick",11,23,13,4,berry)
		b.check.Rotation=45
		panel(b.check,"Stroke",3,-10,26,4,berry).Rotation=-98
		b.lines={letter(b.face,option[2],50,8,66,24),letter(b.face,option[3],50,32,66,24)}
	end
	panel(base,"Audio",0,155,512,74)
	local function slide(input)
		local b=self.drag
		if not b then return end
		local x=(input.Position.X-b.rail.AbsolutePosition.X)/b.rail.AbsoluteSize.X
		local level=math.clamp(math.round(x*10),0,10)
		if level~=menu.settings[b.slider] then menu:set(b.slider,level) self:refresh() end
	end
	for i,id in {"sfx","music"} do
		local x=10+(i-1)*253
		local b=control(3,id,x,158,239,68,berry,function() end)
		b.slider=id
		b.title=letter(b.face,if i==1 then "SFX VOL" else "MUSIC VOL",10,4,219,29)
		b.rail=panel(b.face,"Rail",54,45,131,8,cream)
		b.knob=panel(b.rail,"Thumb",0,0,22,22,if i==1 then lime else orchid)
		b.knob.AnchorPoint=V(.5,.5)
		b.knob.UICorner.CornerRadius=UDim.new(1,0)
		b.face.InputBegan:Connect(function(input)
			if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then
				self.capture=nil
				self.drag,self.pointer=b,input
				slide(input)
			end
		end)
	end
	UIS.InputChanged:Connect(function(input)
		if self.drag and (self.pointer==input or (input.UserInputType==Enum.UserInputType.MouseMovement and
			self.pointer.UserInputType==Enum.UserInputType.MouseButton1)) then slide(input) end
	end)
	UIS.InputEnded:Connect(function(input) if input==self.pointer then self.pointer,self.drag=nil,nil end end)
	UIS.WindowFocusReleased:Connect(function() self.pointer,self.drag=nil,nil end)
	for group=1,2 do
		local x=(group-1)*261
		table.insert(self.keyboard,panel(base,"Player"..group,x,234,251,254))
		table.insert(self.keyboard,letter(base,"P"..group,x+7,234,237,23,orchid).holder)
		for id=1,6 do
			local b
			b=control(3+id,"P"..group..Input.actions[id],x+22,258+(id-1)*38,207,30,pink,function() self.capture=b end)
			table.insert(self.keyboard,b.face)
			b.group,b.id=group,id
			b.text=letter(b.face,"",3,0,201,30)
		end
	end
	return self
end
return Options
