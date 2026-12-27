-- Orthographic overlay painted after both 3D cameras. Keep the authored
-- positions for player two, including the reversed dive and get-up rows.
local Press=require(script.Parent.PressStart)
local Layout=require(script.Parent.TouchLayout)
local Display=require(script.Parent.Display)
local Input=require(script.Parent.InputModel)
local ui,rect=Display.ui,Display.rect
local V,S=Vector2.new,UDim2.fromScale
local black=Color3.new()
local Overlay={}
Overlay.__index=Overlay
local arrows={Left={"<-",0},Right={"->",0},Up={"<-",90},Down={"<-",-90},Space={"__",90}}
local function bind(cap,name)
	if cap.binding==name then return end
	cap.binding=name
	local art,face=cap.art,cap.face
	local alias=arrows[name]
	local label=if alias then alias[1] else Input.display(name)
	local box=art.atlas["cap"..label]
	local d=cap.item
	if cap.caption then cap.caption:Destroy() end
	local at=S(d[8],d[9])
	local position=V(.5,.5)
	if box then
		cap.caption=ui("ImageLabel",face,{Name="Binding",ImageContent=art.content,ImageColor3=black,
			BackgroundTransparency=1,ImageRectSize=V(box[3],box[4]),ImageRectOffset=V(box[1],box[2]),
			Size=S(.965,1),AnchorPoint=position,Position=at,Rotation=if alias then alias[2] else 0})
	else
		cap.caption=ui("TextLabel",face,{Name="Binding",Text=label,TextColor3=black,Font=Enum.Font.ArialBold,
			TextScaled=true,BackgroundTransparency=1,Size=S(.84,.74),AnchorPoint=position,Position=at})
	end
end
function Overlay.new(parent,art,index,click)
	local root=rect(parent,0,0,1,1,black,1)
	root.Name="PressStart"..index
	root.Visible=false
	root.ZIndex=7
	local self=setmetatable({root=root,art=art,index=index,groups={}},Overlay)
	self.button=ui("TextButton",root,{Name="Use",Text="",BackgroundTransparency=1,Selectable=false,
		AutoButtonColor=false,ZIndex=3,Size=S(0,0)})
	self.button.Activated:Connect(click)
	self.high=Color3.new(unpack(art.hot))
	self.low=Color3.new(unpack(art.cold))
	return self
end
local function make(self,id)
	local group=self.art.views[id][self.index]
	local area=rect(self.root,0,0,1,1,black,1)
	area.Name=id
	local section={data=group,area=area,objects={}}
	self.groups[id]=section
	for _,part in group.items do
		local tag=part[1]
		local sprite=self.art.atlas[tag]
		local f
		if sprite then
			f=ui("ImageLabel",area,{Name=tag,ImageContent=self.art.content,BackgroundTransparency=1,
				ImageRectSize=V(sprite[3],sprite[4]),ImageRectOffset=V(sprite[1],sprite[2])})
		else
			f=rect(area,0,0,1,1,black)
			f.Name=tag
		end
		f.AnchorPoint=V(.5,.5)
		local word=sprite and not table.find({"Key","A","X","Stick","ArrowL","ArrowR","Ring"},tag)
		if sprite and self.art.signal then f.ResampleMode=Enum.ResamplerMode.Pixelated end
		local gradient=if word and not self.art.signal then ui("UIGradient",f,{Rotation=90}) else nil
		table.insert(section.objects,{item=part,face=f,gradient=gradient,art=self.art})
	end
	return section
end
local function paint(self,section,pose,keys,pad,s,w,h,x0,y0,factor,sub,handheld)
	local left,top,right,bottom=w,h,0,0
	-- The join panel is shown before a controller is claimed.
	local device=if pad and section.area.Name~="TO JOIN" then 2 else 1
	local solo=handheld and section.area.Name=="TO JOIN"
	for _,entry in section.objects do
		local d,f=entry.item,entry.face
		local tag,kind,action=d[1],d[2],d[3]
		local enabled=kind==0 or kind==device
		if solo and (tag=="Key" or tag=="BackSeparator" or tag=="BackTO JOIN" or tag=="TO JOIN") then enabled=false end
		if f.Visible~=enabled then f.Visible=enabled end
		if not enabled then continue end
		local x,y,a,b=Press.project(section.data,factor,sub,d)
		if solo and tag=="A" then
			-- Centre the only input cap in the space beside PRESS.
			x-=.11*factor*sub
		end
		x,y,a,b=x0+x*s,y0+y*s,a*s,b*s
		left,top=math.min(left,x),math.min(top,y)
		right,bottom=math.max(right,x+a),math.max(bottom,y+b)
		local cx,cy=x+.5*a,y+.5*b
		if action~=0 then
			local value=pose.held[action]
			local size=1-.3*value
			a,b=a*size,b*size
			if tag=="Key" then bind(entry,keys[action]) end
		elseif entry.gradient then
			local u,v=math.clamp(1-y/h,0,1),math.clamp(1-(y+b)/h,0,1)
			if entry.u~=u or entry.v~=v then
				entry.u,entry.v=u,v
				entry.gradient.Color=ColorSequence.new(self.low:Lerp(self.high,u),self.low:Lerp(self.high,v))
			end
		elseif tag=="ArrowL" or tag=="ArrowR" then
			local glow=pose.glow[if tag=="ArrowL" then 1 else 2]
			f.ImageColor3=Color3.new(.85-.2*glow,.5+.4*glow,.6-.1*glow)
		elseif tag=="Stick" then
			-- JoyStickArt rotates the head by 20 degrees at full travel.
			local angle=20*pose.stick
			cx+=.42*b*math.sin(math.rad(angle))
			f.Rotation=angle
		end
		local size,at=S(a/w,b/h),S(cx/w,cy/h)
		if entry.at~=at then entry.at=at f.Position=at end
		if entry.size~=size then entry.size=size f.Size=size end
	end
	-- Keep the same artwork and animation, but the solo PRESS A prompt
	-- still needs a full finger-sized target when just one row is drawn.
	if handheld then
		local cx,cy=Layout.prompt(w,h,solo)
		local dx,dy=cx-(left+right)*.5,cy-(if solo then (top+bottom)*.5 else bottom)
		section.area.Position=S(dx/w,dy/h)
		local grow=math.max(0,(44-(bottom-top))*.5)
		left,right,top,bottom=left+dx,right+dx,top+dy-grow,bottom+dy+grow
	else
		section.area.Position=S(0,0)
	end
	self.button.Position=S(left/w,top/h)
	self.button.Size=S((right-left)/w,(bottom-top)/h)
end
function Overlay:draw(pose,keys,pad,enabled,hints,handheld)
	local name,scale,sub=pose:current(hints)
	if not name or not enabled then
		if self.root.Visible then self.root.Visible=false end
		return
	end
	local dim=self.root.AbsoluteSize
	if dim.X<=0 or dim.Y<=0 then return end
	local section=self.groups[name] or make(self,name)
	if self.section~=section then
		if self.section then self.section.area.Visible=false end
		self.section=section
		section.area.Visible=true
	end
	local x,y,s=Press.root(dim.X,dim.Y,self.index)
	paint(self,section,pose,keys,pad,s,dim.X,dim.Y,x,y,scale,sub,handheld)
	if not self.root.Visible then self.root.Visible=true end
end
return Overlay
