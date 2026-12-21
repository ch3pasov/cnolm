-- Only detached, pinned models containing text values are accepted. The
-- place owns every executable. No inserted instance enters the live hierarchy.
local Instance=if game then Instance else require("@lune/roblox").Instance
local Mount={}
local function attach(race,key,value)
	local dir,base=key:match("^([%w_]+)__([%w_.@]+)$")
	local parent=race
	if dir then
		parent=race:FindFirstChild(dir)
		if not parent then
			parent=Instance.new("Folder")
			parent.Name=dir
			parent.Parent=race
		end
		assert(parent.ClassName=="Folder","Content path conflict")
	else
		base=key
	end
	local name=base:match("^([%w_]+)%.txt$")
	if not name then
		local slot,page=base:match("^([%w_]+)%.luau@([1-9]%d*)$")
		assert(slot and page,"Bad content entry")
		parent=assert(parent:FindFirstChild(slot),"Missing data reader")
		assert(parent.ClassName=="ModuleScript","Wrong data reader")
		name="Page"..page
	end
	assert(not parent:FindFirstChild(name),"Duplicate content value")
	local item=Instance.new("StringValue")
	item.Name=name
	item.Value=value
	item.Parent=parent
end

function Mount.add(race,pack,spec,hash)
	local parts,keys={},{}
	assert(pack.ClassName=="Model","Expected a model")
	for _,v in pack:GetDescendants() do
		local kind=v.ClassName
		if kind=="Model" or kind=="Folder" or kind=="PackageLink" then continue end
		assert(kind=="StringValue" and #v:GetChildren()==0,"Unexpected object in content model")
		local k=v.Name
		assert(#k<100 and k:match("^[%w_.@]+$") and not parts[k],"Invalid content key")
		assert(#v.Value<=190000 and #v.Value>0,"Bad page size")
		parts[k]=v
		table.insert(keys,k)
	end
	assert(#keys==spec.count,"Incomplete model")
	table.sort(keys)
	local lines={}
	for i,k in keys do
		lines[i]=k.." "..hash(parts[k].Value).."\n"
	end
	assert(hash(table.concat(lines))==spec.digest,"Wrong content model version")
	for _,k in keys do attach(race,k,parts[k].Value) end
	return #keys
end
return Mount
