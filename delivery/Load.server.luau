-- An upload gets a new owner-only model ID for each content digest.
-- Never run a script from an asset. Mount checks the entire bank before use.
local Storage=game:GetService("ServerStorage")
local Insert=game:GetService("InsertService")
local Replicated=game:GetService("ReplicatedStorage")
local Encoding=game:GetService("EncodingService")
local sources=require(script.Parent.Versions)
local Mount=require(script.Parent.Mount)
local typeset=require(script.Parent.TapeSign)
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

-- Only trusted code from this place and a handful of already verified
-- values can enter the opening. The full Race tree is still atomic.
local priority={Effects=1,StoryAtoM=2,StoryNtoZ=3}
local function opening()
	local root=Instance.new("Folder")
	root.Name="CNOLMOpening"
	local function copy(from,to,name,kind)
		local item=assert(from:FindFirstChild(name),"Missing opening item "..name)
		assert(item.ClassName==kind and #item:GetChildren()==0,"Invalid opening item "..name)
		item:Clone().Parent=to
	end
	for _,name in {"FirstPlay","IntroCards","IntroClock","IntroStage","InputModel","Widget",
		"Media","StaticMesh","StoryBank","StoryClip","HandsetMotion",
		"TubeFrame","Tape","TapeArt","SignalTexture","VideoSignal",
		"AudioIds","Arrangement","EffectScore","Music","Recordings","Score","SoundMix"} do
		copy(race,root,name,"ModuleScript")
	end
	copy(race,root,"TapeField","StringValue")
	for directory,names in {
		StoryData={"Index","miragecat_1","snakeoil_1","Arcane_1","Stage_1","tex1_1","Ride_matte_1","Ride_tracking_1"},
		Notation={"Index","sfxintro_1","sfxarcane_1"},
	} do
		local group=Instance.new("Folder")
		group.Name=directory
		group.Parent=root
		for _,name in names do copy(race[directory],group,name,"StringValue") end
	end
	root:SetAttribute("ReadyCount",#root:GetDescendants())
	root.Parent=Replicated
end

local function loungeSign()
	local page=race.StoryData.Sign_1
	-- The placement of the capital is specific to this source typeface.
	assert(hash(page.Value)=="afc260523a625986a44350b9ad45f2fb30a62acbfe519ae221583133e30a3730","Unexpected sign layout")
	local codec=Enum.CompressionAlgorithm.Zstd
	local pixels=Encoding:DecompressBuffer(Encoding:Base64Decode(buffer.fromstring(page.Value)),codec)
	typeset(pixels)
	page.Value=buffer.tostring(Encoding:Base64Encode(Encoding:CompressBuffer(pixels,codec,3)))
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
	-- Issue the three opening requests first. A slow or invalid optional
	-- preview cannot bypass the checks on the full package.
	local queue,remaining={},3
	for _,entry in sources do
		local rank=priority[entry.name]
		if rank then queue[rank]=entry end
	end
	for _,entry in sources do
		if not priority[entry.name] then table.insert(queue,entry) end
	end
	assert(#queue==#sources,"Missing opening bank")
	local cursor,finished,failed=1,0,nil
	local function consume()
		while not failed and cursor<=#queue do
			local entry=queue[cursor]
			cursor+=1
			load(entry)
			if priority[entry.name] and not failed then
				remaining-=1
				if remaining==0 then
					local ok,why=pcall(opening)
					if not ok then warn("CNOLM opening deferred",why) end
				end
			end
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
	-- Only the Roblox edition uses the new name. Finish it in ServerStorage,
	-- before either the local solo camera or a second view can see the room.
	loungeSign()
	race:SetAttribute("ReadyCount",#race:GetDescendants())
	race.Parent=Replicated
end
local ok,err=pcall(prepare)
if not ok then
	marker:SetAttribute("ContentFailed",true)
	local preview=Replicated:FindFirstChild("CNOLMOpening")
	if preview then preview:Destroy() end
	warn("CNOLM could not load its pinned content",err)
end
