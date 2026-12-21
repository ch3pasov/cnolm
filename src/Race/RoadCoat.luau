-- The image alpha carries attenuation; the vertex palette carries the
-- two-tone light and shadow geometry. The camera and half-vector can
-- now move relative to the original normals without repainting the road.
local Assets=game:GetService("AssetService")
local Coat={}

local function make(spec,load)
	local layer=Assets:CreateSurfaceAppearanceAsync({
		ColorMap=Content.fromObject(load(spec.ink)),
		NormalMap=Content.fromObject(load(spec.slope)),
		MetalnessMap=Content.fromObject(load(spec.metal)),
		RoughnessMap=Content.fromObject(load(spec.rough)),
	})
	layer.Name="Knurl"
	layer.AlphaMode=Enum.AlphaMode.Overlay
	return layer
end

function Coat.prepare(pool,spec,load,variant)
	local key=if variant then spec.ink..variant else spec.ink
	local first=pool[key]
	if first==false then return false end
	local layer
	if first then
		layer=first:Clone()
	else
		local ok,result=pcall(make,spec,load)
		if not ok then
			pool[key]=false
			warn("CNOLM | using diffuse road surface",result)
			return false
		end
		layer=result
		pool[key]=layer
	end
	return layer
end
function Coat.attach(pool,part,spec,load,layer)
	layer=layer or Coat.prepare(pool,spec,load)
	if not layer then return false end
	-- A nonempty TextureContent takes priority over the entire material
	-- in a ViewportFrame. Release it only once all four maps are ready.
	part.TextureContent=Content.none
	layer.Parent=part
	return true
end

return Coat
