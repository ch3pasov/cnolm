-- The finale owns its meshes only after the last race has been released.
-- The four camera moves and the score orbit share a single render target.
local Bank=require(script.Parent.StoryBank)
local Scene=require(script.Parent.StoryScene)
local Display=require(script.Parent.Display)
local Actions=require(script.Parent.TouchActions)
local View={}
View.__index=View
local C,V,S,O=CFrame.new,Vector3.new,UDim2.fromScale,UDim2.fromOffset
local rgb,ui,rect=Color3.fromRGB,Display.ui,Display.rect
local white,black,rose=Color3.new(1,1,1),Color3.new(),rgb(250,34,163)
local function unit(u) return math.clamp(u,0,1) end
local function block(parent,name,cf,size,color,ball)
	local p=ui("Part",parent,{Name=name,Anchored=true,CanCollide=false,CanQuery=false,CanTouch=false,
		Material=Enum.Material.SmoothPlastic,CFrame=cf,Size=size,Color=color})
	if ball then p.Shape=Enum.PartType.Ball end
	return p
end

local function scenery(self,meta)
	local bank=self.bank
	self.abyss=bank:clone("Abyss",self.stage)
	self.rig=bank:rig("Falling",self.stage)
	self.heart=self.abyss.Heart
	-- The palette initially stores light radius and incidence. The clone
	-- uses the same EditableMesh, so each update affects both materials.
	local mesh=self.heart.MeshContent.Object
	self.lights={}
	self.mesh=mesh
	for _,id in mesh:GetColors() do
		local code=mesh:GetColor(id)
		if math.round(code.B*255)~=198 then continue end
		table.insert(self.lights,{id,math.round(code.R*255)/12,math.round(code.G*255)/4})
		mesh:SetColor(id,white)
	end
	self.burn=self.heart:Clone()
	self.burn.Name="Incandescent"
	self.burn.Size=self.heart.Size*.992
	self.burn.TextureContent=Content.fromObject(bank:image("HeartGlow"))
	self.court=bank:clone("Audience",nil)
	self.court.Island.Material=Enum.Material.Neon
	self.pool=bank:template("Tally")
	self.shade=ui("ImageLabel",self.film,{Name="Corners",BackgroundTransparency=1,ZIndex=4,
		Size=S(1,1),ImageContent=Content.fromObject(bank:image("EndShade"))})
end
local function simple(self,meta)
	local abyss=ui("Model",self.stage,{Name="Abyss"})
	for _,r in meta.pillars do
		block(abyss,"Tower",C(unpack(r[1])),V(unpack(r[2])),Color3.new(unpack(r[3])))
	end
	self.heart=block(abyss,"Heart",C(-3.41,-16.2,35.87),V(12.4,15,8.5),rose,true)
	local rig=ui("Model",self.stage,{Name="Falling"})
	self.abyss=abyss
	self.parts={}
	for _,r in meta.parts do
		local p=block(rig,"Bone"..r[1],C(),V(unpack(r[3])),rose,r[4])
		self.parts[#self.parts+1]={p=p,id=r[1],at=C(unpack(r[2]))}
	end
	self.rig={model=rig}
	local throne=ui("Model",nil,{Name="Audience"})
	local base=C(unpack(meta.spin))*CFrame.Angles(0,-1.27,0)
	local function piece(x,y,z,sx,sy,sz,c,curve)
		return block(throne,"Court",base*C(x,y,z),V(sx,sy,sz),c,curve)
	end
	local burgundy=rgb(105,35,85)
	local gold=rgb(245,173,35)
	piece(0,-2.25,0,7,.22,7,rgb(225,204,237),true)
	piece(0,.52,.58,1.86,3,.34,burgundy)
	piece(0,1.9,.59,1.86,.99,.34,burgundy,true)
	piece(0,-.6,-.1,1.9,.47,1.47,burgundy)
	piece(-.25,.31,0,.77,1.48,.57,rgb(200,96,142),true)
	piece(-.25,1.18,0,.6,.63,.56,rgb(190,121,160),true)
	piece(.42,.39,-.32,.42,.42,.42,rose,true)
	piece(.44,-.14,-.3,.48,.69,.39,rose,true)
	for j=-1,1,2 do
		piece(.87*j,.2,.39,.085,4.06,.1,gold)
		piece(.82*j,-1.43,-.66,.16,1.49,.16,burgundy)
		piece(j*.14-.26,-.27,-.48,.32,.31,1.05,rgb(209,113,176),true)
		piece(j*.14-.26,-.99,-.86,.28,1.24,.28,rgb(193,98,156),true)
	end
	self.court=throne
end
local function slot(self,i)
	if self.pool then
		local caption=self.pool["Player"..i]:Clone()
		self.cards[i]={caption=caption,size=caption.Size,at=caption.CFrame,digits={}}
	else
		local t=Display.label(self.film,"",0,0,1,1,rgb(18,9,33),Enum.Font.GothamMedium)
		t.AnchorPoint=Vector2.new(.5,.5)
		t.RichText=true
		t.ZIndex=3
		t.TextStrokeTransparency=1
		t.Visible=false
		self.cards[i]={text=t}
	end
end
local function button(self,action)
	self.button=Actions.new(self.root,"Skip",function() action("Skip",1) end)
end
function View:create(parent,state,action)
	self.root=rect(parent,0,0,1,1,black)
	self.root.Visible=false
	self.root.Name="Finale"
	self.root.ZIndex=2
	local frame=rect(self.root,0,0,1,1,white)
	self.film=frame
	frame.Name="Film"
	frame.ClipsDescendants=true
	self.sky=Scene.gradient(frame,{rgb(247,255,251),rgb(130,221,190),rgb(0,162,114)})
	self.stage,self.camera=Scene.window(frame,"Scene",60,2)
	self.veil=rect(frame,0,0,1,1,white,1)
	self.veil.ZIndex=3
	self.stage.Ambient=rgb(209,203,238)
	self.stage.LightColor=rgb(132,120,111)
	self.stage.LightDirection=V(-.12,-.43,-.9).Unit
	self.bank=Bank.new(self.light,self.basic)
	if self.vhs and not self.basic then
		self.signal=self.bank.index.Lounge.lighting.signal
		self.tube=require(script.Parent.TubeFrame).story(frame,self.bank,ui,"finale")
	end
	if self.basic then simple(self,state.meta) else scenery(self,state.meta) end
	self.dust={}
	if not self.light then
		local random=Random.new(105)
		for i=1,53 do
			local x,y=random:NextNumber(-1,1),random:NextNumber(-1,1)
			local p=block(self.abyss,"Dust",C(),V(.009,.011,.014),white)
			self.dust[i]={p,random:NextNumber(),x,y}
		end
	end
	self.cards={}
	for i=1,state.count do slot(self,i) end
	button(self,action)
end
function View.new(parent,state,action,light,model,vhs)
	for _,basic in {false,true} do
		local self=setmetatable({light=light or basic,basic=basic,pose={},path={},model=model,vhs=vhs},View)
		local ok,msg=pcall(self.create,self,parent,state,action)
		if ok then return self end
		self:destroy()
		if basic then error(msg) end
		warn("CNOLM | Simplifying the final scene",msg)
	end
end

-- Falling has the pink key light baked into its two vertex palettes.
-- A second pass of the courtroom lighting turned the ribs dark purple.
-- Balance only this shot, then restore the same mesh before the heart.
local function fallLight(self,enter)
	if self.basic then return end
	if enter then
		self.ambient,self.keyLight=self.stage.Ambient,self.stage.LightColor
		self.stage.Ambient=white
		self.stage.LightColor=rgb(255,249,240)
		self.original={}
		for _,part in self.rig.model:GetChildren() do
			if not part:IsA("MeshPart") then continue end
			local mesh=part.MeshContent.Object
			if not mesh or self.original[mesh] then continue end
			local saved={}
			self.original[mesh]=saved
			for _,key in mesh:GetColors() do
				local c=mesh:GetColor(key)
				saved[key]=c
				mesh:SetColor(key,Color3.new(unit(c.R*1.2),unit(c.G*(.93+1.55*c.G)),unit(c.B*.69+.32)))
			end
		end
	elseif self.original then
		for mesh,saved in self.original do
			for key,c in saved do mesh:SetColor(key,c) end
		end
		self.original=nil
		self.stage.Ambient,self.stage.LightColor=self.ambient,self.keyLight
	end
end

local function lightHeart(self,t,eye)
	local age=math.max(t-2.2,0)
	if age==0 then return end
	local intensity=age*3
	local reach=.4+age*2
	local tick=math.floor(age*(if self.light then 15 else 30))
	if tick~=self.lit and (age<4.9 or not self.lit) then
		self.lit=tick
		for _,v in self.lights do
			local d=math.max(.15,v[2])
			local cone=unit(1-d/reach)
			local k=unit((.35+v[3]*.65)*cone*cone*intensity/d*.35)
			local color=Color3.new(.6+.4*k,.12+.88*k,.28+.72*k)
			self.mesh:SetColor(v[1],white:Lerp(color,unit(age*1.5)))
		end
	end
	-- Scale about the camera to keep both projections coincident, including
	-- at the 1 degree zoom. Fade between the two baked colour ramps.
	local k=unit((age-.12)*.98)
	if k>0 then
		local hot=self.burn
		hot.CFrame=C(eye.Position:Lerp(self.heart.Position,.992))*self.heart.CFrame.Rotation
		hot.Transparency=1-k
		if not hot.Parent then hot.Parent=self.abyss end
		if k==1 then self.heart.Transparency=1 end
	end
	self.veil.BackgroundTransparency=1-.92*unit((age-4.52)/1.58)^3
end
local function pose(self,st,t)
	local id=st.cut
	local path=self.bank:clip("EndShot"..id):sample(t,false,self.path)
	self.camera.CFrame=path[2]
	if not self.last or id~=self.cut or not self.light or t-self.last>=1/30-1e-6 then
		local poses=self.bank:clip("EndRig"..id):sample(t,false,self.pose)
		if self.basic then
			for _,part in self.parts do part.p.CFrame=path[1]*poses[part.id]*part.at end
		else self.rig:apply(poses,path[1]) end
		self.last=t
	elseif self.basic then
		for _,part in self.parts do part.p.CFrame=path[1]*self.pose[part.id]*part.at end
	else self.rig.model:PivotTo(path[1]) end
	if id==1 then
		for _,g in self.dust do
			local f=(g[2]+t*.67)%1
			g[1].CFrame=path[2]*C(g[3]*3,g[4]*2,-.22-f*7)
			g[1].Transparency=.15+.72*f
		end
		self.film.BackgroundColor3=white
		self.veil.BackgroundTransparency=1-.82*unit((t-8.9)/1.9)^2
	elseif id==2 then
		self.veil.BackgroundTransparency=1
	end
	if id==4 then
		local k=unit((t-2.2)*.55)
		local fade=unit((t-3.2)*.49)
		if not self.basic then lightHeart(self,t,path[2]) end
		local tint=if self.basic then rgb(144,20,65):Lerp(rgb(255,222,94),k)
			else rgb(144,143,187):Lerp(white,k)
		self.heart.Color=tint
		self.stage.Ambient=rgb(204,193,224):Lerp(white,k)
		local color=if self.basic then rose else white
		color=color:Lerp(rgb(10,5,16),fade)
		for _,p in self.rig.model:GetChildren() do p.Color=color end
	end
end
local function show(self,p,base,size,k,at)
	if k<.012 then
		if p.Parent then p.Parent=nil end
		return
	end
	p.CFrame=base*C(at.Position*k)*at.Rotation
	if k~=1 or p.Size~=size then p.Size=size*k end
	if not p.Parent then p.Parent=self.stage end
end
local function figures(self,card,text,base,k)
	if card.width~=#text then
		card.width=#text
		for _,d in card.digits do d.part:Destroy() end
		table.clear(card.digits)
	end
	for j=1,#text do
		local name="Digit"..text:sub(j,j)
		local d=card.digits[j]
		if not d or d.part.Name~=name then
			if d then d.part:Destroy() end
			local p=self.pool[name]:Clone()
			d={part=p,size=p.Size,at=C((j-#text)*.42,0,0)*p.CFrame}
			card.digits[j]=d
		end
		show(self,d.part,base,d.size,k,d.at)
	end
end
local function tally(self,st,t,acc)
	local eye=st.previous:Lerp(st.eye,unit(acc*60))
	self.camera.CFrame=eye
	self.veil.BackgroundTransparency=unit((t-1.81)/.92)
	local k,bounce=st:scale(t)
	if k<.012 then return end
	local dim=self.film.AbsoluteSize
	local q=math.min(1,dim.X/math.max(1,dim.Y)/(if st.count==1 then .86 else 1.43))
	local scale=k*q
	local shift=if st.count==1 then .8 else 0
	for i,card in self.cards do
		local x=(if i==1 then -.824 else .839)+shift
		-- ArcaneTextField updates after the counter coroutine. Keep its
		-- one-frame handoff even on a higher refresh rate display.
		local value=math.min(st.points[i],math.max(0,math.floor(t*60+.0001)-st.countAt))
		local label=string.format("%03d",value)
		local numberScale=scale*math.min(1,3/#label)
		if card.text then
			card.text.Visible=true
			card.text.Size=O(.47*dim.Y*numberScale,.41*dim.Y*scale)
			card.text.Position=UDim2.new(.5,x*dim.Y*q*.4,.5,0)
			card.text.Text="PLYR  "..i.."\n<b>"..label.."</b>"
			card.text.TextColor3=if i==st.champion then rgb(168,69,9) else rgb(18,9,33)
		else
			local base=eye*C(x*q,0,-2)
			show(self,card.caption,base,card.size,scale,card.at)
			figures(self,card,label,base*C(.21*(#label-3)*numberScale,0,0),numberScale)
		end
	end
	if bounce>.011 and self.pool then
		if not self.crown then
			self.crown=self.pool.Crown:Clone()
			self.crownSize=self.crown.Size
			self.crownAt=self.crown.CFrame
			self.pivot=C(unpack(st.meta.crowns[st.champion]))
		end
		local p=self.pivot
		local at=C((p.X+shift)*q,p.Y*q,p.Z)*p.Rotation*CFrame.Angles(0,-math.rad(40*t),0)
		show(self,self.crown,eye*at,self.crownSize,bounce*q,self.crownAt)
	end
end
function View:step(st,acc,dt,touch,pad)
	local size=self.root.AbsoluteSize
	if size.X<2 or size.Y<2 then return end
	if self.bounds~=size then
		self.bounds=size
		local gap=if size.X>size.Y*1.7 then .048 else .017
		self.film.Position=S(.002,gap)
		self.film.Size=S(.996,1-gap*2)
	end
	local t,fov=st:sample(acc)
	local id=st.cut
	if self.cut~=id then
		if id==1 or self.cut==1 then fallLight(self,id==1) end
		if self.cut and self.cut<5 then
			-- A finished shot will not be revisited. Release its raw pose
			-- buffer and the decoded CFrames before sampling the next one.
			self.bank.clips["EndRig"..self.cut]=nil
			self.bank.clips["EndShot"..self.cut]=nil
		end
		if id>1 then
			for _,g in self.dust do g[1]:Destroy() end
			table.clear(self.dust)
		end
		if id==5 then
			self.abyss.Parent=nil
			self.rig.model.Parent=nil
			self.court.Parent=self.stage
			self.stage.Ambient=rgb(255,255,255)
			self.stage.LightColor=rgb(95,91,95)
			self.sky.Enabled=false
		end
	end
	if self.tube then
		self.tube:draw(true,size,self.signal.fisheyeBend,self.signal.bleedAmount,st.time+acc)
	end
	self.camera.FieldOfView=fov
	if id<5 then pose(self,st,t) else tally(self,st,t,acc) end
	self.cut=id
	if self.ready~=st.ready then
		self.ready=st.ready
		self.button:SetAttribute("End",st.ready==true)
	end
	self.button.Visible=touch
end
function View:destroy()
	for _,card in self.cards or {} do
		if card.caption then card.caption:Destroy() end
		for _,d in card.digits or {} do d.part:Destroy() end
	end
	if self.crown then self.crown:Destroy() end
	if self.burn then self.burn:Destroy() end
	if self.rig then self.rig.model:Destroy() end
	if self.abyss then self.abyss:Destroy() end
	if self.court then self.court:Destroy() end
	if self.root then self.root:Destroy() end
	if self.bank then self.bank:destroy() end
end
return View
