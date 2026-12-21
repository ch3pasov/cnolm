-- Load one Zstd block at a time. A title rotation never retains all of
-- its uncompressed frames, and no UI image is kept after leaving the menu.
local Assets=game:GetService("AssetService")
local Encoding=game:GetService("EncodingService")
local Http=game:GetService("HttpService")
local Media={}
Media.__index=Media

function Media.new(folder)
	local index=Http:JSONDecode(folder:WaitForChild("Index").Value)
	return setmetatable({index=index,folder=folder,images={}},Media)
end
function Media:buffer(name)
	local info=self.index[name]
	local pieces=table.create(info.n)
	for i=1,info.n do pieces[i]=self.folder:WaitForChild(name.."_"..i).Value end
	local packed=Encoding:Base64Decode(buffer.fromstring(table.concat(pieces)))
	local raw=Encoding:DecompressBuffer(packed,Enum.CompressionAlgorithm.Zstd)
	assert(buffer.len(raw)==info.bytes,"Incomplete "..name)
	return raw
end
function Media.image(w,h,pixels)
	local size=Vector2.new(w,h)
	local handle=assert(Assets:CreateEditableImage({Size=size}),"Local image memory limit")
	if pixels then handle:WritePixelsBuffer(Vector2.zero,size,pixels) end
	return handle
end
function Media:load(name,w,h)
	local old=self.images[name]
	if old then return old end
	local image=Media.image(w,h,if self.index[name] then self:buffer(name) else nil)
	self.images[name]=image
	return image
end
function Media:release(name)
	if self.images[name] then self.images[name]:Destroy() self.images[name]=nil end
end
function Media:destroy()
	for k in self.images do self:release(k) end
end
return Media
