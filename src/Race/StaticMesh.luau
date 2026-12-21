-- Use data-model-local geometry for meshes whose vertex attributes no
-- longer change. The cache holds only the current place's bounded set of
-- immutable assets, shared across both cameras and repeated visits.
-- Older clients or clients out of storage can still use a fixed mesh.
local assets=game:GetService("AssetService")
local StaticMesh={}
local bySurface={}
local function snapshot(mesh)
	return assets:CreateDataModelContentAsync(Content.fromObject(mesh))
end
function StaticMesh.get(slot)
	return bySurface[slot]
end
function StaticMesh.save(slot,mesh)
	local ok,status,content=pcall(snapshot,mesh)
	if ok and status==Enum.CreateContentResult.Success then
		bySurface[slot]=content
		return content
	end
	return nil
end
return StaticMesh
