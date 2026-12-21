-- Local arcade cabinet. Both players share a single Roblox client.
game:GetService("Players").CharacterAutoLoads = false
local preview=workspace:FindFirstChild("EditorPreview")
if preview then preview:Destroy() end
