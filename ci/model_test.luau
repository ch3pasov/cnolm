-- Off-platform regression. No Roblox asset IDs and no network access.
local serde=require("@lune/serde")
local api=require("@lune/roblox")
local Mount=require("../delivery/Mount")
local Decode=require("../delivery/Decode")
local function hash(s) return serde.hash("sha256",s) end
local function child(parent,kind,name)
	local item=api.Instance.new(kind)
	item.Name=name
	item.Parent=parent
	return item
end

local model=api.Instance.new("Model")
local folder=child(model,"Model","Bank")
local block=child(folder,"StringValue","StoryData__Index.txt")
block.Value="synthetic"
local spec={count=1,digest=hash(block.Name.." "..hash(block.Value).."\n")}
local race=api.Instance.new("Folder")
local function rejects()
	assert(not pcall(Mount.add,race,model,spec,hash))
	assert(#race:GetChildren()==0,"Invalid model leaked into the live game")
end
block.Value="swapped"
rejects()
block.Value="synthetic"
local duplicate=block:Clone()
duplicate.Parent=folder
rejects()
duplicate:Destroy()
local active=child(folder,"ModuleScript","Unauthorized")
rejects()
active:Destroy()
block.Parent=nil
rejects()
block.Parent=folder
assert(Mount.add(race,model,spec,hash)==1)
assert(race.StoryData.Index.Value=="synthetic" and race.StoryData.Index~=block)
assert(not pcall(Mount.add,race,model,spec,hash),"No overwrite allowed")
model:Destroy()
assert(race.StoryData.Index.Value=="synthetic")

local function bad(s)
	assert(not pcall(Decode.bytes,s),"Accepted invalid content")
end
bad("not a data file")
bad("CNM1\6")
bad("CNM1\3\3\0\0\0ab")
bad("CNM1\0\1")
bad("CNM1\5\255\255\255\255")
bad("CNM1"..string.rep("\5\1\0\0\0\3\1\0\0\0a",50).."\1")
assert(Decode.bytes("CNM1\2"..string.pack("<d",123.25))==123.25)
assert(Decode.bytes("CNM1\1")==true)
print("Model validation, inert copies, duplicates, corruption and typed reader passed")
