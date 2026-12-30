-- Original overlay-camera artwork, bound to the current input for this lane.
local Clips=require(script.Parent.LessonClips)
local Lessons=require(script.Parent.Lessons)
local Media=require(script.Parent.Media)
local Input=require(script.Parent.InputModel)
local View={}
View.__index=View
local V,S,O=Vector2.new,UDim2.fromScale,UDim2.fromOffset
local color=Color3.fromRGB
local function create(class,parent,props)
	local x=Instance.new(class)
	for k,v in props do x[k]=v end
	x.Parent=parent
	return x
end
local function pane(parent,name)
	return create("Frame",parent,{Name=name,BackgroundTransparency=1,Visible=false,Size=O(0,0)})
end

local ref
local function acquire()
	if not ref then
		local media=Media.new(script.Parent.LessonData)
		ref={media=media,count=0}
		local ok,msg=pcall(function()
			ref.art=media:load("atlas",Clips.width,Clips.height)
		end)
		if not ok then warn("CNOLM | Training image fallback",msg) end
	end
	ref.count+=1
	return ref
end

function View.new(display)
	-- Reserve one atlas for both lanes before the optional part effects.
	-- The first key press shouldn't decompress a texture during a jump.
	local options=display.road.options
	local shared=if options and options.hints~=false then acquire() else nil
	return setmetatable({root=pane(display.root,"Lesson"),camera=display.camera,display=display,shared=shared},View)
end

local function sprite(parent,art,clip)
	local id,x,y,u,v,w,h=unpack(clip)
	return create("ImageLabel",parent,{Name="Piece"..id,AnchorPoint=V(.5,.5),Position=O(x,y),Size=O(w,h),
		BackgroundTransparency=1,ImageContent=Content.fromObject(art),ImageRectOffset=V(u,v),ImageRectSize=V(w,h)})
end

local arrows={Up="↑",Down="↓",Left="←",Right="→"}
local function keyName(key)
	return arrows[key] or Input.display(key)
end
local function caption(face,label)
	-- TutKey uses Unity's built-in Arial over a pink cap. A real text
	-- object stays readable even if the title atlas has been released.
	create("TextLabel",face,{Name="KeyLetter",Text=label,TextColor3=color(17,6,24),
		Font=if label=="." or label=="," then Enum.Font.ArialBold else Enum.Font.Arial,
		TextScaled=true,BackgroundTransparency=1,
		Size=S(.82,.78),Position=S(.12,.046)})
end

local function shortcut(parent,clip,width)
	local id=clip[1]
	local jump=id==5
	local tint=if jump then color(164,255,76) else color(255,103,204)
	local key=create("Frame",parent,{Name=if jump then "Jump" else "Dive",AnchorPoint=V(.5,.5),
		Position=O(clip[2],clip[3]),Size=O(width,clip[7]),BorderSizePixel=0,BackgroundColor3=color(30,8,29)})
	create("UICorner",key,{CornerRadius=UDim.new(1,0)})
	create("UIStroke",key,{Color=tint,Thickness=2})
	create("TextLabel",key,{Size=S(.89,.76),Position=S(.055,.12),BackgroundTransparency=1,TextColor3=tint,
		TextScaled=true,Font=Enum.Font.RobotoMono,Text=if jump then "A" else "X"})
	return key
end

-- A device can lose the tutorial atlas under memory pressure. Keep
-- the same controls, positions and live press animation using GUI
-- primitives. Keyboard directions must still look like a keyboard.
local titles={
	Strafe={{116,-53,236,"STRAFE WITH"}},
	Jump={{116,-53,211,"JUMP WITH"}},
	Fall={{121,-54,112,"HOLD"},{171,68,218,"TO FALL FAST"}},
	Boost={{225,-205,390,"IN AIR, PRESS & HOLD"},{169,-75,268,"AGAIN TO BOOST"},{132,128,128,"TO AIM"}},
	Economy={{187,-54,294,"THE GREEN BAR"},{187,-11,294,"SHOWS BOOST"},{187,32,294,"STAY GROUNDED"},{187,75,294,"TO REFILL IT"}},
}
local function fallback(parent,lesson)
	for _,line in titles[lesson] do
		local x,y,w,s=unpack(line)
		local bar=create("Frame",parent,{Position=O(x,y),Size=O(w,42),AnchorPoint=V(.5,.5),
			BorderSizePixel=0,BackgroundColor3=color(32,7,29)})
		create("TextLabel",bar,{Size=S(.94,.88),Position=S(.03,.06),BackgroundTransparency=1,
			TextColor3=color(255,119,38),Text=s,TextScaled=true,Font=Enum.Font.Gotham})
	end
end
local function cap(parent,clip,width,id)
	local props={AnchorPoint=V(.5,.5),Position=O(clip[2],clip[3]),Size=O(width,clip[7]),BorderSizePixel=0}
	if id<0 then
		props.BackgroundTransparency=1
		props.Text,props.TextScaled,props.Font=">",true,Enum.Font.ArialBold
		props.Rotation=({180,0,-90,90})[-id]
		return create("TextLabel",parent,props)
	end
	props.BackgroundColor3=color(51,18,39)
	local key=create("Frame",parent,props)
	local top=create("Frame",key,{Size=S(.92,.84),Position=S(.04,.03),BorderSizePixel=0,
		BackgroundColor3=if id==0 then color(146,97,126) else color(220,165,182)})
	local radius=if id==0 then .5 else .2
	for _,part in {key,top} do create("UICorner",part,{CornerRadius=UDim.new(radius,0)}) end
	return key
end

function View:set(name,device,keys)
	local data=Clips.clips[name]
	self.name,self.device,self.keys=name,device,keys
	self.base=data.base[1]
	if self.content then self.content:Destroy() end
	if not self.shared then self.shared=acquire() end
	local root=pane(self.root,name)
	self.content=root
	root.Visible=true
	self.scale=create("UIScale",root,{Scale=1})
	self.pieces={}
	local shared=self.shared
	if shared.art then sprite(root,shared.art,self.base) else fallback(root,name) end
	for _,clip in (if device=="keyboard" then data.keyboard else data.gamepad) do
		local id=clip[1]
		local key=if device=="keyboard" then keys[id] else nil
		local label=key and keyName(key)
		local width=Lessons.pieceWidth(clip,device=="touch",label)
		local face
		if id>=5 and (device=="touch" or (not shared.art and device=="gamepad")) then face=shortcut(root,clip,width)
		else
			face=if shared.art then sprite(root,shared.art,clip) else cap(root,clip,width,id)
			if key then
				face.Name="Key"..key
				caption(face,label)
			end
		end
		self.pieces[id]={face=face,x=clip[2],y=clip[3],w=width,h=clip[7]}
	end
end

function View:draw(sim,p,input,mobile)
	local l=p.lesson
	local visible=sim.phase=="race" and p.mode=="ride" and l~=nil and l.name~=nil
	self.root.Visible=visible
	if not visible then return end
	local device,keys=input:prompt(p.id,mobile)
	if self.name~=l.name or self.device~=device or self.keys~=keys then self:set(l.name,device,keys) end
	local dim=self.display.root.AbsoluteSize
	if dim.Y<1 or dim.X<1 then return end
	local camera=self.camera
	local at=camera.CFrame:PointToObjectSpace(p.pos+Vector3.new(0,.5,0))
	local factor=.5/(math.max(.01,-at.Z)*math.tan(math.rad(camera.FieldOfView*.5)))
	local x,y,ease=l:track(.5+at.X*factor*dim.Y*.9/dim.X,(.5+at.Y*factor)*.9)
	local px,py,scale=Lessons.layout(dim.X,dim.Y,x,y,device,self.base)
	self.root.Position=O(px,py)
	self.scale.Scale=math.max(.001,scale*ease)
	for id,piece in self.pieces do
		local face=piece.face
		if id>0 then
			local f=1-l.held[id]*.30
			face.Size=O(piece.w*f,piece.h*f)
		elseif id==0 then
			face.Position=O(piece.x+15*l.dx,piece.y-13*l.dy)
			face.Rotation=20*l.dx
		else
			local a=l.glow[-id]
			local tint=Color3.new(1-.3*a,.85+.15*a,1-.5*a)
			if self.shared.art then face.ImageColor3=tint else face.TextColor3=tint end
		end
	end
end
function View:destroy()
	self.root:Destroy()
	if not self.shared then return end
	ref.count-=1
	if ref.count==0 then ref.media:destroy() ref=nil end
	self.shared=nil
end
return View
