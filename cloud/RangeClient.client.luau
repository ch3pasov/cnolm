-- Closed deployment smoke course. Keyboard, pad and touch use the real Controls.
local Players=game:GetService("Players")
local RunService=game:GetService("RunService")
local Input=game:GetService("UserInputService")
local StarterGui=game:GetService("StarterGui")
local Replicated=game:GetService("ReplicatedStorage")
local release=Replicated:WaitForChild("CNOLMRelease")
local Race=Replicated:WaitForChild("Race")
local Session=require(Race:WaitForChild("RangeSession"))
local View=require(Race:WaitForChild("RangeView"))
local Controls=require(Race:WaitForChild("Controls"))
local TouchActions=require(Race:WaitForChild("TouchActions"))
local player=Players.LocalPlayer
local gui=Instance.new("ScreenGui")
gui.Name="CNOLM"
gui.ResetOnSpawn=false
gui.IgnoreGuiInset=true
gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
gui.DisplayOrder=5
gui.Parent=player:WaitForChild("PlayerGui")
-- Web Play shows a player list even for a single driver. It covers the score.
-- Leave the Roblox controls and menu available.
task.spawn(function()
	for _=1,5 do
		local ok=pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList,false)
		end)
		if ok then return end
		task.wait(.25)
	end
end)
local run=Session.new()
local view=View.new(gui,run.road)
local acc=0
local function restart()
	run:reset()
	acc=0
end
local controls=Controls.new(gui,function(key)
	if key=="R" or key=="ButtonY" then restart() end
end)
local shortcuts,retry=TouchActions.new(gui,"Restart",false)
retry.Activated:Connect(restart)
local function touch()
	local mobile=Input.PreferredInput==Enum.PreferredInput.Touch
	controls:showTouch(mobile,true)
	shortcuts.Visible=mobile
	view.counter.Position=UDim2.new(.974,if mobile then -48 else 0,.04,0)
end
controls:start(1)
touch()
Input:GetPropertyChangedSignal("PreferredInput"):Connect(touch)
local clock=0
local function present(dt)
	clock+=dt
	acc+=math.min(.16,dt)
	while acc>=Session.dt do
		acc-=Session.dt
		run:step(controls.model:read(1))
	end
	view:draw(run,acc,clock)
end
present(0)
gui:SetAttribute("Revision",release.Value)
gui:SetAttribute("Profile",release:GetAttribute("Profile"))
print("CNOLM | Private range",release.Value)
RunService.PreRender:Connect(present)
