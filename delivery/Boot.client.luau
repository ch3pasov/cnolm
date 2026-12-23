-- Runs before the 8 content models or the game's UI exist. All of the
-- lettering and the little skull are local, even on a cold client.
local first=game:GetService("ReplicatedFirst")
local store=game:GetService("ReplicatedStorage")
local player=game:GetService("Players").LocalPlayer
local gui=player:WaitForChild("PlayerGui")
local rgb,px,scale=Color3.fromRGB,UDim2.fromOffset,UDim2.fromScale
local ink,cream,pink=rgb(7,19,25),rgb(255,248,225),rgb(255,0,145)
local function make(class,parent,props)
	local item=Instance.new(class)
	for key,value in props do item[key]=value end
	item.Parent=parent
	return item
end
local function panel(parent,x,y,w,h,color,r)
	local p=make("Frame",parent,{BorderSizePixel=0,Position=px(x,y),Size=px(w,h),
		BackgroundColor3=color or ink,BackgroundTransparency=if color then 0 else 1})
	if r then make("UICorner",p,{CornerRadius=UDim.new(0,r)}) end
	return p
end
local function typeLine(parent,text,x,y,w,h,size,font,color,angle)
	return make("TextLabel",parent,{AutoLocalize=false,Text=text,Font=font,TextSize=size,
		TextColor3=color,BackgroundTransparency=1,Size=px(w,h),Position=px(x,y),Rotation=angle or 0})
end
local boot=make("ScreenGui",nil,{Name="CNOLMBoot",DisplayOrder=10,ResetOnSpawn=false,
	ScreenInsets=Enum.ScreenInsets.None,ClipToDeviceSafeArea=false,ZIndexBehavior=Enum.ZIndexBehavior.Sibling})
local field=make("Frame",boot,{BorderSizePixel=0,Size=scale(1,1),BackgroundColor3=Color3.new(1,1,1)})
make("UIGradient",field,{Rotation=81,Color=ColorSequence.new({
	ColorSequenceKeypoint.new(0,rgb(4,11,20)),ColorSequenceKeypoint.new(.57,rgb(8,52,48)),
	ColorSequenceKeypoint.new(1,rgb(83,105,44))})})
-- Low-contrast repeating suit marks, as on the title card.
for i=0,8 do
	local a=make("TextLabel",field,{BackgroundTransparency=1,Position=scale(-.1,i/8-.045),
		Size=scale(1.2,.09),Font=Enum.Font.RobotoMono,TextScaled=true,TextTransparency=.91,
		TextColor3=cream,AutoLocalize=false,Text=string.rep(if i%2==0 then "  +    x    o    " else "  o    +    x    ",6)})
	a.Rotation=-3
end
local card=panel(field,0,0,440,390)
card.AnchorPoint=Vector2.new(.5,.5)
card.Position=scale(.5,.5)
local fit=make("UIScale",card,{})
local function resize()
	local v=field.AbsoluteSize
	fit.Scale=math.clamp(math.min(v.X/515,v.Y/690),.25,2.5)
end
resize()
local resized=field:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
local skull=panel(card,166,18,108,110)
for _,angle in {-31,31} do
	local bone=panel(skull,10,82,88,6,cream,3)
	bone.Rotation=angle
	for _,x in {-2,82} do
		panel(bone,x,-5,10,10,cream,6)
		panel(bone,x,1,10,10,cream,6)
	end
end
panel(skull,23,0,62,54,cream,27)
panel(skull,35,35,38,28,cream,7)
for _,x in {32,59} do panel(skull,x,23,17,19,ink,9) end
panel(skull,51,43,6,7,ink,2).Rotation=45
for x=44,64,10 do panel(skull,x,57,2,7,ink) end
-- The menu uses a condensed hand-set wordmark. Scale as one unit so the
-- tracking stays tight even on clients which cap the font's pixel size.
local word=panel(card,220,182,0,0)
make("UIScale",word,{Scale=1.6})
local letters={{"C",-57,1,-3},{"R",-21,3,-4},{"A",14,-2,2},{"P",48,0,3},{"!",71,-1,2}}
for _,c in letters do
	typeLine(word,c[1],c[2]-67,c[3]-65,140,136,100,Enum.Font.Oswald,ink,c[4])
	local letter=typeLine(word,c[1],c[2]-70,c[3]-68,140,136,100,Enum.Font.Oswald,cream,c[4])
	make("UIStroke",letter,{Color=cream,Thickness=1.2})
end
typeLine(card,"No One Loves Me",0,247,440,43,33,Enum.Font.Kalam,cream)
local track=panel(card,64,321,312,18,ink,3)
local inset=panel(track,4,4,304,10,rgb(35,57,50),1)
local bar=panel(inset,0,0,0,10,pink,1)
local shine=panel(inset,0,0,3,10,cream)
local status=typeLine(card,"L O A D I N G",0,348,440,24,16,Enum.Font.RobotoMono,cream)
boot.Parent=gui
first:RemoveDefaultLoadingScreen()

-- The mixer adopts these exact players. Neither decoding nor a missing
-- permission is allowed to hold up the first frame.
local warmClips={}
local warm
if next(warmClips) then
	warm=make("Folder",game:GetService("SoundService"),{Name="CNOLMOpeningAudio"})
	for name,id in warmClips do
		make("AudioPlayer",warm,{Name=name,Volume=0,AutoLoad=true,Asset="rbxassetid://"..id})
	end
end

-- Server verification, replication, and first usable scene. The moving
-- highlight is independent of progress, so a slow request never fakes 100%.
local start=os.clock()
local displayed=0
local replicated=0
local function canShow()
	-- Do not advance the title cards behind a mobile pre-roll.
	local ok,loading=pcall(function() return player.Presence==Enum.PlayerPresence.Loading end)
	return not ok or not loading
end
local function tryOpening(marker)
	if marker:GetAttribute("ClientReady") or marker:GetAttribute("ClientOpening") then return end
	local firstPack=store:FindFirstChild("CNOLMOpening")
	local count=firstPack and firstPack:GetAttribute("ReadyCount")
	if not count or #firstPack:GetDescendants()<count or not canShow() then return end
	-- This latch and ClientReady are local to this player. Reserve the
	-- opening before any yielding mesh, audio or module creation.
	marker:SetAttribute("ClientOpening","preparing")
	task.spawn(function()
		local ok,played=pcall(function() return require(firstPack.FirstPlay)(gui,marker) end)
		if not ok then warn("CNOLM will use the normal intro",played) end
		if marker:GetAttribute("ClientOpening")~="normal" then
			marker:SetAttribute("ClientOpening",if ok and played then "done" else "normal")
		end
	end)
end
while boot.Parent do
	local marker=store:FindFirstChild("CNOLMRelease")
	local race=store:FindFirstChild("Race")
	local gameGui=gui:FindFirstChild("CNOLM")
	local phase=gameGui and gameGui:GetAttribute("Phase")
	-- The real client's curtain now covers the sky. Do not flash the
	-- loading card between the last white frame and the title.
	local state=marker and marker:GetAttribute("ClientOpening")
	if gameGui and marker and marker:GetAttribute("ClientReady") and (state=="playing" or state=="done") then
		boot.Enabled=false
	end
	if phase and phase~="Loading" then
		bar.Size=scale(1,1)
		shine.Visible=false
		if not marker or marker:GetAttribute("ClientOpening")~="done" then task.wait(.10) end
		break
	end
	if gui:FindFirstChild("LoadFailure") then break end
	local t=os.clock()-start
	if (marker and marker:GetAttribute("ContentFailed")) or t>240 then
		boot.Enabled=true
		status.Text="Could not load. Please rejoin."
		shine.Visible=false
	else
		local target=.025
		if marker then
			if not gameGui then tryOpening(marker) end
			local total=marker:GetAttribute("Pages") or 1
			target=.06+.32*(marker:GetAttribute("Verified") or 0)/math.max(1,total)
		end
		local count=race and race:GetAttribute("ReadyCount")
		if count and count>0 then
			if replicated<1 then replicated=math.min(1,#race:GetDescendants()/count) end
			target=.38+.54*replicated
		end
		if phase=="Loading" then target=.97 end
		displayed=math.max(displayed,displayed+(target-displayed)*.4)
		bar.Size=scale(displayed,1)
		shine.Position=px(math.floor(301*(t*.71%1)),0)
		skull.Rotation=math.sin(t*2.7)*4
	end
	task.wait(.06)
end
resized:Disconnect()
if warm then warm:Destroy() end
boot:Destroy()
