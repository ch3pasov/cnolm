-- An upload gets a new owner-only model ID for each content digest.
-- Never run a script from an asset. Mount checks the entire bank before use.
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
	if #raw==64 and raw:match("^%x+$") then return string.lower(raw) end
	assert(#raw==32,"Unexpected SHA-256 representation")
	local pieces=table.create(#raw)
	for i=1,#raw do pieces[i]=hex[string.byte(raw,i)] end
	return table.concat(pieces)
end

local function load(spec)
	assert((spec.asset~=nil)~=(spec.version~=nil),"Expected one content reference")
	local fetch=if spec.asset then Insert.LoadAsset else Insert.LoadAssetVersion
	for attempt=1,3 do
		local ok,model=pcall(fetch,Insert,spec.asset or spec.version)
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
	local total,done=0,0
	for _,entry in sources do total+=entry.count end
	marker:SetAttribute("Pages",total)
	-- Overlap two network requests at most. Mount and the cursor updates
	-- never yield. Only the complete, verified tree may leave ServerStorage.
	local cursor,finished,failed=1,0,nil
	local function consume()
		while not failed and cursor<=#sources do
			local entry=sources[cursor]
			cursor+=1
			load(entry)
			done+=entry.count
			marker:SetAttribute("Verified",done)
		end
	end
	local function worker()
		local ok,reason=pcall(consume)
		if not ok then failed=reason or "Content load failed" end
		finished+=1
	end
	task.spawn(worker)
	worker()
	while finished<2 do task.wait(.03) end
	assert(not failed,failed)
	assert(done==total,"Incomplete content")
	race:SetAttribute("ReadyCount",#race:GetDescendants())
	race.Parent=Replicated
end
local ok,err=pcall(prepare)
if not ok then
	marker:SetAttribute("ContentFailed",true)
	warn("CNOLM could not load its pinned content",err)
end
