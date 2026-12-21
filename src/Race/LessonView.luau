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
	return setmetatable({root=pane(display.root,"Lesson"),camera=display.camera,display=display},View)
end

local function sprite(parent,art,clip)
	local id,x,y,u,v,w,h=unpack(clip)
	return create("ImageLabel",parent,{Name="Piece"..id,AnchorPoint=V(.5,.5),Position=O(x,y),Size=O(w,h),
		BackgroundTransparency=1,ImageContent=Content.fromObject(art),ImageRectOffset=V(u,v),ImageRectSize=V(w,h)})
end

local arrows={Up={"<-",90},Down={"<-",-90},Left={"<-",0},Right={"->",0},Space={"__",90}}
local function keyName(key)
	return if arrows[key] then arrows[key][1] else Input.display(key)
end
local function caption(face,label,rotation)
	-- TutKey uses Unity's built-in Arial over a pink cap. A real text
	-- object stays readable even if the title atlas has been released.
	create("TextLabel",face,{Name="KeyLetter",Text=label,TextColor3=color(17,6,24),
		Font=if label=="." or label=="," then Enum.Font.ArialBold else Enum.Font.Arial,
		TextScaled=true,BackgroundTransparency=1,Rotation=rotation or 0,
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
		TextScaled=true,Font=Enum.Font.RobotoMono,Text=if jump then "JUMP" else "DIVE"})
	return key
end

local function fallback(parent,lesson,device,keys,clip)
	local x,y,w,h=clip[2],clip[3],clip[6],clip[7]
	local jump,dive=if device=="touch" then "JUMP" elseif device=="gamepad" then "A" else keyName(keys[5]),
		if device=="touch" then "DIVE" elseif device=="gamepad" then "X" else keyName(keys[6])
	local steer=if device=="keyboard" then keyName(keys[1]).." / "..keyName(keys[2]) else "STICK"
	local aim=if device=="keyboard" then keyName(keys[3]).." / "..keyName(keys[4]).." / "..steer else steer
	local words={Strafe="STRAFE WITH "..steer,Jump="JUMP WITH "..jump,Fall="HOLD "..dive.." TO FALL FAST",
		Boost="IN AIR, PRESS & HOLD\n"..jump.."\nAGAIN TO BOOST\n"..aim.." TO AIM",
		Economy="THE GREEN BAR SHOWS BOOST AMOUNT\nGET BOOST BY BEING GROUNDED"}
	create("TextLabel",parent,{Position=O(x,y),Size=O(w,h),AnchorPoint=V(.5,.5),BorderSizePixel=0,
		TextColor3=color(255,176,59),BackgroundColor3=color(32,7,29),Text=words[lesson],TextWrapped=true,
		TextScaled=true,Font=Enum.Font.RobotoMono})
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
	if not shared.art then fallback(root,name,device,keys,self.base) return end
	sprite(root,shared.art,self.base)
	for _,clip in (if device=="keyboard" then data.keyboard else data.gamepad) do
		local id=clip[1]
		local width=Lessons.pieceWidth(clip,device=="touch")
		local face
		if device=="touch" and id>=5 then face=shortcut(root,clip,width)
		else
			face=sprite(root,shared.art,clip)
			if device=="keyboard" then
				local key=keys[id]
				face.Name="Key"..key
				caption(face,keyName(key),if arrows[key] then arrows[key][2] else 0)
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
			face.ImageColor3=Color3.new(1-.3*a,.85+.15*a,1-.5*a)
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
