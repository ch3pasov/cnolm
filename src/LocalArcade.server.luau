-- Each client draws the game in its own viewports. There are no Workspace
-- characters, including when two accounts share a run.
game:GetService("Players").CharacterAutoLoads = false
local preview=workspace:FindFirstChild("EditorPreview")
if preview then preview:Destroy() end

-- The practice track has no campaign or online lobby. The linked build
-- publishes Race atomically after the content banks have been checked.
local online=script.Parent:FindFirstChild("Online")
if online then
	local store=game:GetService("ReplicatedStorage")
	local race=store:WaitForChild("Race",180)
	if race then require(online.Server).start(race) end
end
