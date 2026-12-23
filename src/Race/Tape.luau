-- OverlayEffect, sharedassets1. A .5 s clip is played on spawn,
-- skeleton ejection and finish. Tangents are in units per second.
local Signal=if script then require(script.Parent.VideoSignal) else require("./VideoSignal")
local Tape={}
Tape.__index=Tape
Tape.top=.05
Tape.height=1-2*Tape.top

local function span(t,d,a,b,da,db)
	local u=math.clamp(t/d,0,1)
	return a+(b-a)*u*u*(3-2*u)+d*u*(1-u)*(da*(1-u)-db*u)
end
function Tape.sample(t)
	if t>=.5 then return 0,.2,1.1,1 end
	local bleed=if t<.125 then span(t,.125,4,7.498851776,79.087882996,-1.768264294)
		else span(t-.125,.375,7.498851776,0,-2.292121887,-.099397585)
	local bend=span(t,.5,.201015219,.2,2.847466946,-.39137277)
	local noise=span(t,.375,.5,1.1,.949703097,2.900968552)
	local gamma=if t<.15625 then span(t,.15625,1,.431573689,-.446557492,-.992162347)
		else span(t-.15625,.34375,.431573689,1,-.992162347,-.70393616)
	return bleed,bend,noise,gamma
end

-- Convert a uniform field with the YIQ matrices in postVHSPro_Second.
-- The two 22-tap filters have unit DC gain. This colour transform can
-- therefore be applied before rasterisation, away from contrast edges.
local function clipped(x) return math.clamp(x,0,1) end
function Tape.channels(r,g,b,q)
	r,g,b=clipped(r),clipped(g),clipped(b)
	local y,i,c=Signal.encode(r,g,b)
	return Signal.decode(y,i,c*q,1)
end
Tape.delay=Signal.delay
function Tape.corner(bend)
	local u,v=Signal.bend(1,.95,bend)
	return u-1,v-.95
end
-- postVHSPro_First, lineNoise pass. Use a small fixed pool for the
-- brightest scan rows. The noise within a row lives in Ride_tracking.
function Tape.scan(clock,height,rows,limit)
	local p=clock*5
	local period=math.abs(math.sin(p))
	if period<=.95 then return 0 end
	local frac=clock%1
	local n=0
	for row=12,228 do
		local v=(row-frac)/240
		local gain=Signal.tracking(clock,height*v)
		if gain>=.002 then
			local i=n+1
			if i>limit then
				i=1
				for j=2,limit do if rows[j][2]<rows[i][2] then i=j end end
				if gain<rows[i][2] then continue end
			else
				n=i
			end
			local band=rows[i] or {}
			band[1],band[2]=(.95-v)/.9,gain
			rows[i]=band
		end
	end
	return n
end

-- The known black-to-picture boundary can be sampled directly.
-- Bake the two kernels once. Inside the picture the available coverage
-- falls as the chroma response catches up, revealing the live scene.
local rimColor,rimAlpha
local function boundary(x)
	if x<0 then return 0,0,0 end
	return .90,.90,.90
end
local function response()
	if rimColor then return rimColor,rimAlpha end
	local colors,alpha={},{}
	local base=Signal.delay(1)
	for i,x in {base,1.51,2.49,2.51,3.49,3.51,4.51,5.51,6.51,7.51,9.51,11.51,13.51,16.51,19.51,22} do
		local u=(x-base)/(22-base)
		local r,g,b=Signal.sample(boundary,x,0,1,1)
		local _,c=Signal.step(x,1)
		colors[i]=ColorSequenceKeypoint.new(u,Color3.new(r,g,b))
		alpha[i]=NumberSequenceKeypoint.new(u,math.clamp(c,0,1))
	end
	rimColor,rimAlpha=ColorSequence.new(colors),NumberSequence.new(alpha)
	return rimColor,rimAlpha
end

function Tape.new(display,hud)
	local self=setmetatable({d=display,hud=hud},Tape)
	local scene=display.scene
	local rim=Instance.new("Frame")
	rim.Name="SignalEdge"
	rim.Size=UDim2.fromScale(0,1)
	rim.BorderSizePixel=0
	rim.BackgroundColor3=Color3.new(1,1,1)
	rim.Visible=false
	rim.ZIndex=2
	local soft=Instance.new("UIGradient")
	soft.Color,soft.Transparency=response()
	soft.Parent=rim
	rim.Parent=scene
	self.rim=rim
	-- Roblox does not expose the rendered pixels of a ViewportFrame.
	-- Project ghost images of the moving subjects into a small separate pass.
	-- Clones share mesh content, so skinning still runs only once.
	local ghost=Instance.new("ViewportFrame")
	ghost.Name="SignalEcho"
	ghost.BackgroundTransparency=1
	ghost.CurrentCamera=display.camera
	ghost.Ambient=Color3.new(1,1,1)
	ghost.LightColor=Color3.new(.14,.14,.14)
	ghost.LightDirection=Vector3.new(-1,-1,-1).Unit
	ghost.Size=UDim2.fromScale(1,1)
	ghost.Visible=false
	ghost.Parent=scene
	self.ghost=ghost
	return self
end
function Tape:clear()
	if not self.live then return end
	self.live=false
	self.ghost.Visible=false
	self.rim.Visible=false
	self.d.scene.Position=UDim2.fromScale(0,Tape.top)
	self.d.scene.Size=UDim2.fromScale(1,Tape.height)
	self.ghost:ClearAllChildren()
	if self.hud:IsA("ViewportFrame") then
		self.hud.Position=UDim2.fromScale(.5,1)
		self.hud.ImageTransparency=0
	end
	if self.echoes then
		for _,echo in self.echoes do echo.frame:Destroy() end
		self.echoes=nil
	end
	self.copies=nil
	self.source=nil
end
function Tape:copy(subject,shards)
	local ghost=self.ghost
	ghost:ClearAllChildren()
	self.source=subject
	self.copies={}
	for _,model in {subject,shards} do
		for _,part in model:GetChildren() do
			if not part:IsA("BasePart") or part.Transparency>.98 then continue end
			local function double(tint)
				local im=part:Clone()
				if im:IsA("MeshPart") then im.TextureContent=Content.none end
				im.Color=tint
				im.Transparency=.31
				im.Parent=ghost
				return im
			end
			table.insert(self.copies,{part,double(Color3.fromRGB(109,115,184)),double(Color3.fromRGB(223,207,134))})
		end
	end
end

local function makeEcho(hud,lift)
	local frame=Instance.new("ViewportFrame")
	frame.CurrentCamera=hud.CurrentCamera
	frame.AnchorPoint=hud.AnchorPoint
	frame.Name=if lift then "CounterLuma" else "CounterChroma"
	frame.LightDirection=hud.LightDirection
	frame.LightColor=hud.LightColor
	frame.Ambient=Color3.new(1,1,1)
	frame.BackgroundTransparency=1
	frame.ImageColor3=if lift then Color3.fromRGB(247,236,237) else Color3.fromRGB(176,154,225)
	local ratio=hud:FindFirstChildOfClass("UIAspectRatioConstraint")
	if ratio then ratio:Clone().Parent=frame end
	frame.Parent=hud.Parent
	return {frame=frame,parts={},lift=lift}
end
function Tape:counter(base,lag,power,lift,full)
	local hud=self.hud
	if not hud:IsA("ViewportFrame") then return end
	hud.Position=UDim2.fromScale(.5+base,1)
	hud.ImageTransparency=if full then power*.18 else 0
	if full and hud.Visible and not self.echoes then
		self.echoes={makeEcho(hud,false),makeEcho(hud,true)}
	end
	if not self.echoes then return end
	for _,echo in self.echoes do
		local f=echo.frame
		f.Visible=hud.Visible and full
		if not f.Visible then continue end
		f.Size=hud.Size
		f.Position=hud.Position+UDim2.fromScale(lag*(if echo.lift then -.16 else .49),0)
		f.ImageTransparency=1-(if echo.lift then .11*power+.56*lift else .28*power)
		for part,mirror in echo.parts do
			if not part.Parent then
				mirror:Destroy()
				echo.parts[part]=nil
			end
		end
		for _,part in hud:GetChildren() do
			if not part:IsA("BasePart") then continue end
			local mirror=echo.parts[part]
			if not mirror then
				mirror=part:Clone()
				if echo.lift and not part.Name:find("Digit") and not part.Name:find("Label") then
					if mirror:IsA("MeshPart") then mirror.TextureContent=Content.none end
					mirror.Color=Color3.new(1,1,1)
				end
				mirror.Parent=f
				echo.parts[part]=mirror
			end
			mirror.Transparency=part.Transparency
			mirror.Size=part.Size
			mirror.CFrame=part.CFrame
		end
	end
end

-- VHSEffectController has one Animation, including in split screen.
-- A later trigger restarts the same clip after ScreenLord combines both cameras.
function Tape.age(sim)
	local extra=sim.renderRemainder or 0
	if sim.phase=="won" then return sim.finished+extra end
	if sim.phase=="advance" then return if sim.departure>=1.5 then sim.departure-1.5+extra else 1 end
	local at=-math.huge
	for _,rider in sim.players do at=math.max(at,rider.signalAt) end
	return math.max(0,sim.time+sim.finished+extra-at)
end

function Tape:draw(sim,p)
	local d=self.d
	local options=d.road.options
	local time=Tape.age(sim)
	if time>=.5 or (options and not options.vhs) then self:clear() return 0,.2,0,1.1 end
	local amount,bend,threshold,gamma=Tape.sample(math.max(0,time))
	local power=math.clamp(amount/7.5,0,1)
	local exposure=math.max(0,1-gamma)
	local size=d.root.AbsoluteSize
	-- The filters are in framebuffer pixels, not fractions of the frame.
	-- Limit their extent on a narrow phone in split screen.
	local surface=d.root:FindFirstAncestorOfClass("SurfaceGui")
	local width=math.max(320,size.X)
	local left=d.root.Position.X.Scale<=.001
	local offset,chroma=Tape.delay(amount)
	local base=offset/width
	d.scene.Position=UDim2.fromScale(if left then base else 0,Tape.top)
	self.live=true
	self.rim.Visible=left and power>.01
	self.rim.Size=UDim2.fromScale((22*amount-offset)/width,1)
	self.rim.BackgroundTransparency=math.max(.12,1-power*1.65)
	local full=not options or options.full
	self:counter(base,(chroma-offset)/width,power,exposure,full)
	local actor=d.actors[d.id]
	local subject=if p.mode=="bones" or p.mode=="out" or p.mode=="wait" then actor.skeleton elseif p.mode=="ride" then actor.coffin else nil
	local ghosts=subject~=nil and subject.Parent~=nil and full
	self.ghost.Visible=ghosts
	if ghosts then
		if self.source~=subject then self:copy(subject,actor.shards) end
		local camera=d.camera
		local eye=camera.CFrame
		local lag=(chroma-offset)*size.X/width
		local world=eye.RightVector*(lag*math.tan(math.rad(camera.FieldOfView*.5))*2/math.max(1,d.scene.AbsoluteSize.Y))
		for _,group in self.copies do
			local cf=group[1].CFrame
			local x=world*math.max(0,(cf.Position-eye.Position):Dot(eye.LookVector))
			group[2].CFrame=cf+x*.71
			group[3].CFrame=cf+x*.18
		end
		self.ghost.ImageTransparency=1-power*.42
	end
	return exposure*(if surface then .57 else .79),bend,amount,threshold
end
return Tape
