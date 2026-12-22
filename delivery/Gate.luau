-- The local version already has its banks. Only a linked cloud build needs
-- to wait for the validated server tree to finish replicating.
do
	local storage=game:GetService("ReplicatedStorage")
	local marker=storage:WaitForChild("CNOLMRelease")
	local started=os.clock()
	while true do
		local tree=storage:FindFirstChild("Race")
		local n=tree and tree:GetAttribute("ReadyCount")
		if n and #tree:GetDescendants()>=n then break end
		if marker:GetAttribute("ContentFailed") or os.clock()-started>240 then
			warn("CNOLM content unavailable",marker.Value)
			local overlay=Instance.new("ScreenGui")
			overlay.Name="LoadFailure"
			overlay.IgnoreGuiInset=true
			overlay.DisplayOrder=20
			overlay.ResetOnSpawn=false
			local label=Instance.new("TextLabel")
			label.Size=UDim2.fromScale(1,1)
			label.BackgroundColor3=Color3.fromRGB(20,12,35)
			label.TextColor3=Color3.fromRGB(246,235,205)
			label.Text="CNOLM could not load. Please rejoin."
			label.Parent=overlay
			overlay.Parent=game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
			return
		end
		task.wait(.25)
	end
end
