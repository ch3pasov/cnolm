-- Only used by the linked build. The same scene, mix and fixed clock can
-- start before the 9 roads arrive. No gameplay runs from a partial bank.
local Run=game:GetService("RunService")
local UIS=game:GetService("UserInputService")
local Clock=require(script.Parent.IntroClock)
local Cards=require(script.Parent.IntroCards)
local Input=require(script.Parent.InputModel)
local Bank=require(script.Parent.StoryBank)
local Score=require(script.Parent.Score)
local Tube=require(script.Parent.TubeFrame)
local ui=require(script.Parent.Widget)
local faceButtons={ButtonA=true,ButtonB=true,ButtonX=true,ButtonY=true}
local S=UDim2.fromScale
local step=1/60

local function play(self,gui,marker)
	local st={scene="Intro",frames=0,cues={}}
	Clock.begin(st)
	self.bank=Bank.new(false,false)
	local screen=ui("ScreenGui",nil,{Name="CNOLMOpening",DisplayOrder=12,ResetOnSpawn=false,
		ScreenInsets=Enum.ScreenInsets.None,ZIndexBehavior=Enum.ZIndexBehavior.Sibling,ClipToDeviceSafeArea=false})
	self.root=screen
	local black=ui("Frame",screen,{Size=S(1,1),BackgroundColor3=Color3.new(),BorderSizePixel=0})
	self.set=ui("Frame",black,{Name="Film",ClipsDescendants=true,BackgroundTransparency=1,
		Size=S(.996,.988),Position=S(.002,.006)})
	Cards.create(self)
	local signal=self.bank.index.Lounge.lighting.signal
	local tube=Tube.story(self.set,self.bank,ui,"intro")
	local keys=Input.new()
	local touch=ui("TextButton",black,{Text="",Size=S(1,1),BackgroundTransparency=1,AutoButtonColor=false,
		Selectable=false,ZIndex=10,Visible=UIS.PreferredInput==Enum.PreferredInput.Touch})
	touch.Activated:Connect(function() Clock.advance(st) end)
	self.input=UIS.InputBegan:Connect(function(input,processed)
		if processed or UIS:GetFocusedTextBox() then return end
		local name=input.KeyCode.Name
		local _,binding=keys:find(name)
		if binding==5 or faceButtons[name] then Clock.advance(st) end
	end)
	-- Streamed recordings and their per-cue fallback share the same mixer
	-- as the rest of the game. Stop this instance before the title plays.
	local ok,err=pcall(function()
		self.output=Instance.new("AudioDeviceOutput")
		self.output.Name="CNOLMOpening"
		self.output.Parent=game:GetService("SoundService")
		self.music=require(script.Parent.Music).new(self.output)
	end)
	if not ok then warn("CNOLM opening audio unavailable",err) end
	local score=Score.new(function(msg)
		if self.music then self.music:cue(msg) end
	end)
	if marker:GetAttribute("ContentFailed") or marker:GetAttribute("ClientOpening")~="preparing" then return false end
	screen.Parent=gui
	local acc=0
	local function draw()
		local dim=black.AbsoluteSize
		if dim.X>1 and dim.Y>1 then
			Cards.draw(self,st,acc)
			tube:draw(true,dim,signal.fisheyeBend,signal.bleedAmount,math.max(0,(st.frames-1)*step+acc),st.card)
		end
		touch.Visible=UIS.PreferredInput==Enum.PreferredInput.Touch
		local now=os.clock()
		for _,event in st.cues do score:story(event[1],0,now) end
		table.clear(st.cues)
	end
	score:room("Intro",os.clock())
	draw()
	marker:SetAttribute("ClientOpening","playing")
	while not st.done do
		local dt=Run.PreRender:Wait()
		if marker:GetAttribute("ContentFailed") or not screen.Parent then return false end
		acc+=math.min(dt,.16)
		while acc+1e-8>=step and not st.done do
			acc=math.max(0,acc-step)
			st.frames+=1
			Clock.tick(st)
		end
		if not st.done then draw() end
	end
	return true
end

return function(gui,marker)
	local self={}
	local ok,result=pcall(play,self,gui,marker)
	if self.input then self.input:Disconnect() end
	if self.music then self.music:destroy() end
	if self.output then self.output:Destroy() end
	if self.root then self.root:Destroy() end
	if self.bank then self.bank:destroy() end
	if not ok then error(result,0) end
	return result
end
