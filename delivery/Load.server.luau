-- One pinned content version per bank for the lifetime of this server.
local Storage=game:GetService("ServerStorage")
local Insert=game:GetService("InsertService")
local Replicated=game:GetService("ReplicatedStorage")
local Encoding=game:GetService("EncodingService")
local sources=require(script.Parent.Versions)
local Mount=require(script.Parent.Mount)
local race=Storage:WaitForChild("Race")
local marker=Replicated:WaitForChild("CNOLMRelease")
local hex={}
for i=0,255 do hex[i]=string.format("%02x",i) end
local function hash(value)
	local raw=Encoding:ComputeStringHash(value,Enum.HashAlgorithm.Sha256)
	local pieces=table.create(#raw)
	for i=1,#raw do pieces[i]=hex[string.byte(raw,i)] end
	return table.concat(pieces)
end

local function load(spec)
	for attempt=1,3 do
		local ok,model=pcall(Insert.LoadAssetVersion,Insert,spec.version)
		if ok and model then
			local valid,reason=pcall(Mount.add,race,model,spec,hash)
			model:Destroy()
			assert(valid,reason)
			return
		end
		if attempt<3 then task.wait(attempt) end
	end
	error("Unavailable content model "..spec.name)
end
local function prepare()
	assert(#sources>0 and not Replicated:FindFirstChild("Race"),"Unexpected server state")
	for _,entry in sources do load(entry) end
	race:SetAttribute("ReadyCount",#race:GetDescendants())
	race.Parent=Replicated
end
local ok,err=pcall(prepare)
if not ok then
	marker:SetAttribute("ContentFailed",true)
	warn("CNOLM could not load its pinned content",err)
end
