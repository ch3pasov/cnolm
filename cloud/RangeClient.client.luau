-- Closed deployment smoke course. Keyboard, pad and touch use the real Controls.
local Players=game:GetService("Players")
local RunService=game:GetService("RunService")
local Input=game:GetService("UserInputService")
local Replicated=game:GetService("ReplicatedStorage")
local release=Replicated:WaitForChild("CNOLMRelease")
local Race=Replicated:WaitForChild("Race")
local Session=require(Race:WaitForChild("RangeSession"))
local View=require(Race:WaitForChild("RangeView"))
local Controls=require(Race:WaitForChild("Controls"))
local player=Players.LocalPlayer
local gui=Instance.new("ScreenGui")
gui.Name="CNOLM"
gui.ResetOnSpawn=false
gui.IgnoreGuiInset=true
gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling
gui.DisplayOrder=5
gui.Parent=player:WaitForChild("PlayerGui")
local run=Session.new()
local view=View.new(gui,run.road)
local acc=0
local controls=Controls.new(gui,function(key)
	if key=="R" or key=="ButtonY" then
		run:reset()
		acc=0
	end
end)
local function touch()
	controls:showTouch(Input.PreferredInput==Enum.PreferredInput.Touch,true)
end
controls:start(1)
touch()
Input:GetPropertyChangedSignal("PreferredInput"):Connect(touch)
Input.WindowFocusReleased:Connect(function() controls:clear() end)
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
