-- If even the compact scene cannot allocate, put the rigid actor
-- behind the same animated aperture. This path needs no editable assets.
local Motion=require(script.Parent.HandsetMotion)
local Display=require(script.Parent.Display)
local Scene=require(script.Parent.StoryScene)
local Phone={}
Phone.__index=Phone
local O,V=UDim2.fromOffset,Vector2.new
local V3=Vector3.new
local white=Color3.new(1,1,1)
local rgb=Color3.fromRGB
local halfTan=math.tan(math.rad(25))
local function project(cf,point,w,h)
	local q=cf*point
	if q.Z>=-.03 then return nil end
	return V(w,h)*.5+V(q.X,-q.Y)*(-h/(2*halfTan*q.Z))
end
function Phone.new(parent,scene)
	local info=scene.bank.index
	local self=setmetatable({scene=scene,gestures=info.PhoneWorld,corners={},samples={},glass=info.Hand.glass},Phone)
	for i,v in info.Hand.screen do self.corners[i]=V3(unpack(v)) end
	local body=Display.rect(parent,0,0,1,1,white,1)
	body.Name="Phone"
	body.Visible=false
	body.ZIndex=5
	self.root=body
	local glass=Display.rect(body,0,0,0,0,white)
	glass.AnchorPoint=V(.5,.5)
	glass.Name="Profile"
	glass.ZIndex=2
	self.frame=Display.ui("UIStroke",glass,{Color=rgb(36,25,61),Thickness=10})
	self.glassView=glass
	Scene.gradient(glass,{rgb(255,221,76),rgb(248,177,129),rgb(173,103,251)})
	local portrait,lens=Scene.window(glass,"Portrait",36,2)
	portrait.Ambient=rgb(73,64,155)
	portrait.LightColor=rgb(235,251,255)
	portrait.LightDirection=scene.sun
	local wash=Display.rect(glass,0,0,1,1,white)
	wash.ZIndex=3
	Scene.gradient(wash,{rgb(255,144,173),rgb(95,81,255),rgb(42,245,224)},{.925,.855,.63})
	self.portrait=portrait
	self.lens=lens
	self.mark=Display.label(glass,"",.03,.36,.94,.28,rgb(239,225,165))
	self.mark.ZIndex=4
	return self
end
function Phone:subject(rig)
	if rig==self.actor then return end
	if self.actor then self.actor.model.Parent=self.scene.window end
	self.actor=rig
	if rig then rig.model.Parent=self.portrait end
end
function Phone:render(p,snap,clock,t)
	local selecting=p.mode=="select"
	if not selecting and p.mode~="pick" then
		if self.root.Visible then
			self:subject(nil)
			self.root.Visible=false
		end
		return
	end
	self.root.Visible=true
	local anim,sec,no,yes=Motion.pose(self.gestures,p,clock,t)
	local poses=self.scene.bank:clip(anim):sample(sec,false,self.samples)
	local center=poses[self.glass]
	local w,h=self.root.AbsoluteSize.X,self.root.AbsoluteSize.Y
	local corners=self.corners
	local a,b=project(center,corners[1],w,h),project(center,corners[2],w,h)
	local c,d=project(center,corners[3],w,h),project(center,corners[4],w,h)
	self.mark.Text=if no>.1 then "NO" elseif yes>.1 then "LOVE" else ""
	if not a or not b or not c or not d or h<1 then self.glassView.Visible=false self:subject(nil) return end
	local middle=(a+b+c+d)*.25
	local x,y=(a-d+c-b)*.5,(d-b+a-c)*.5
	local width,height=x.Magnitude,y.Magnitude
	if middle.Y>h*1.7 or middle.Y<-h*.7 or height>h*1.25 or width<h*.07 or x.X<0 or y.Y<0 then
		self.glassView.Visible=false
		self:subject(nil)
		return
	end
	local glass=self.glassView
	glass.Visible=true
	glass.Position=O(middle.X,middle.Y)
	glass.Size=O(width,height)
	glass.Rotation=math.deg(math.atan2(x.Y,x.X))
	self.frame.Thickness=math.max(3,width*.079)
	-- Reproduce the original stencil window using a second lens into
	-- the live scene. Aim through the centre of the animated screen,
	-- so the previous avatar slides out before the next one enters.
	local id=snap.id
	if anim=="Swipe" and sec<.431 and p.lastId then id=p.lastId end
	local focal=h/(2*halfTan)
	local ray=V3(middle.X-w*.5,h*.5-middle.Y,-focal)
	local eye=self.scene.camera.CFrame
	local lens=eye*CFrame.lookAt(Vector3.zero,ray)*CFrame.Angles(0,0,-math.rad(glass.Rotation))
	self.lens.CFrame=lens
	self.lens.FieldOfView=math.clamp(math.deg(2*math.atan(height*.5/focal)),4,90)
	local actor=self.scene.lens.spawn[id].Position
	local here=lens:PointToObjectSpace(actor+V3(0,1.51,0))
	if here.Z>-.21 or math.abs(here.X)>.46-here.Z*width*.5/focal
		or math.abs(here.Y)>.82-here.Z*height*.5/focal then
		self:subject(nil)
		return
	end
	self:subject(self.scene.rigs[id])
end
return Phone
