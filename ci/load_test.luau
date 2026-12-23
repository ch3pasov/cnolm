-- Run the actual server loader, generated readers and client gate from the
-- locally built place. No networking or script execution from asset files.
local fs=require("@lune/fs")
local rb=require("@lune/roblox")
local luau=require("@lune/luau")
local serde=require("@lune/serde")
local Packed=require("../tests/packed")
local shell=fs.readFile("CNOLM.rbxl")
local gate=fs.readFile("delivery/Gate.luau")
local layout=serde.decode("json",fs.readFile("layout.json"))
local files=serde.decode("json",fs.readFile("ci/content.lock.json"))

rb.implementMethod("Instance","WaitForChild",function(self,key)
    return assert(self:FindFirstChild(key),"Missing "..self.Name.."."..key)
end)
local encoding={Base64Decode=Packed.b64}
function encoding:DecompressBuffer(value,codec)
    assert(codec==rb.Enum.CompressionAlgorithm.Zstd)
    return buffer.fromstring(serde.decompress("zstd",buffer.tostring(value)))
end
function encoding:CompressBuffer(value,codec,level)
    assert(codec==rb.Enum.CompressionAlgorithm.Zstd and level==3)
    return buffer.fromstring(serde.compress("zstd",buffer.tostring(value)))
end
function encoding:Base64Encode(value)
    local chars="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local bytes=buffer.len(value)
    local output=buffer.create((bytes+2)//3*4)
    for i=0,bytes-1,3 do
        local a=buffer.readu8(value,i)
        local b=if i+1<bytes then buffer.readu8(value,i+1) else 0
        local c=if i+2<bytes then buffer.readu8(value,i+2) else 0
        local pos=i//3*4
        buffer.writeu8(output,pos,chars:byte(1+a//4))
        buffer.writeu8(output,pos+1,chars:byte(1+(a%4)*16+b//16))
        buffer.writeu8(output,pos+2,if i+1<bytes then chars:byte(1+(b%16)*4+c//64) else 61)
        buffer.writeu8(output,pos+3,if i+2<bytes then chars:byte(1+c%64) else 61)
    end
    return output
end
function encoding:ComputeStringHash(s,algo)
    assert(algo==rb.Enum.HashAlgorithm.Sha256)
    local binary=serde.hash("sha256",s):gsub("%x%x",function(pair)
        return string.char(tonumber(pair,16))
    end)
    return binary
end

local function run(scenario)
    local place=rb.deserializePlace(shell)
    local folder=place:GetService("ServerScriptService").Content
    local storage=place:GetService("ReplicatedStorage")
    local marker=storage.CNOLMRelease
    local gui=rb.Instance.new("PlayerGui")
    local rows=luau.load(folder.Versions.Source)()
    assert(#rows==#layout.packs and #rows>1)
    for i,spec in rows do
        local expected=layout.packs[i]
        assert(spec.digest==expected.digest and spec.name==expected.name)
        assert((spec.version~=nil)~=(spec.asset~=nil))
        -- Test both entry points on the offline shell. For a release candidate
        -- keep the actual registry and resolve each ID to its local file.
        if spec.version==0 then
            if i%2==0 then spec.version=nil spec.asset=i+100 else spec.version=i end
        end
    end
    local byName={}
    for _,row in rows do byName[row.name]=row end
    local order={byName.Effects,byName.StoryAtoM,byName.StoryNtoZ}
    for _,row in rows do
        if not table.find(order,row) then table.insert(order,row) end
    end
    local function preview()
        local p=assert(storage:FindFirstChild("CNOLMOpening"),"No opening before tracks")
        local bytes,items=0,0
        assert(p:GetAttribute("ReadyCount")==#p:GetDescendants() and p.FirstPlay and not p:FindFirstChild("RaceData"))
        for _,o in p:GetDescendants() do
            if o.ClassName=="StringValue" then
                local key=(if o.Parent==p then "" else o.Parent.Name.."/")..o.Name..".txt"
                assert(serde.hash("sha256",o.Value)==files[key][2],"Wrong opening asset "..key)
                items+=1
                bytes+=#o.Value
            else
                assert(o.ClassName=="Folder" or o.ClassName=="ModuleScript")
            end
        end
        assert(items==12 and bytes<350000,"Opening is too large")
        return bytes
    end
    local attempts,waits={},{}
    local nextBank,other=1,nil
    local function runOther()
        local worker=assert(other,"Unexpected scheduler wait")
        other=nil
        worker()
    end
    local insert={}
    local function resolve(kind,id)
        local i
        for j,row in order do if row[kind]==id then i=j break end end
        assert(id and i,"Wrong InsertService call")
        if not attempts[i] then
            assert(i==nextBank,"Skipped a bank")
            nextBank+=1
        end
        assert(not storage:FindFirstChild("Race"),"Premature replication")
        if i<=3 or scenario=="retry" then
            assert(not storage:FindFirstChild("CNOLMOpening"),"Opening appeared before validation")
        elseif i==4 then
            print("Opening verified before roads",preview(),"bytes")
        end
        attempts[i]=(attempts[i] or 0)+1
        if i==1 and scenario=="retry" then
            -- Complete the other queue while the first fetch is pending.
            runOther()
            assert(attempts[#rows]==1 and not storage:FindFirstChild("Race"),"First request bypassed")
            assert(marker:GetAttribute("Verified")==marker:GetAttribute("Pages")-rows[1].count)
        end
        if i==2 and (scenario=="missing" or (scenario=="retry" and attempts[i]==1)) then
            error("Temporary failure")
        end
        local model=rb.deserializeModel(fs.readFile("models/"..order[i].name..".rbxm"))[1]
        if (i==2 and scenario=="corrupt") or (i==4 and scenario=="late") then
            model:GetChildren()[1].Value="changed"
        end
        -- InsertService wraps the imported model in a detached container.
        local wrapper=rb.Instance.new("Model")
        model.Parent=wrapper
        return wrapper
    end
    function insert:LoadAssetVersion(id) return resolve("version",id) end
    function insert:LoadAsset(id) return resolve("asset",id) end
    local services={EncodingService=encoding,InsertService=insert,Players={
        LocalPlayer={WaitForChild=function(_,key) assert(key=="PlayerGui") return gui end},
    }}
    local env={
        game={GetService=function(_,key) return services[key] or place:GetService(key) end},
        Enum=rb.Enum, Instance=rb.Instance, CFrame=rb.CFrame, Color3=rb.Color3, UDim2=rb.UDim2,
        task={spawn=function(fn)
            assert(not other)
            other=fn
        end,wait=function(t)
            if t==.03 then
                runOther()
                return
            end
            assert(#waits<3,"Stalled loader")
            table.insert(waits,t)
        end},
        warn=function(...) if scenario=="retry" then print(...) end end,
    }
    local function call(obj,src)
        env.script=obj
        return luau.load(src or obj.Source,{environment=env,debugName=obj.Name})()
    end
    local mounted=call(folder.Mount)
    local typeset=call(folder.TapeSign)
    env.require=function(module)
        if module==folder.Mount then return mounted end
        if module==folder.TapeSign then return typeset end
        assert(module==folder.Versions)
        return rows
    end
    call(folder.Load)
    local pages=0
    for _,spec in rows do pages+=spec.count end
    assert(marker:GetAttribute("Pages")==pages)
    local expected=if scenario=="retry" then pages elseif scenario=="late" then order[1].count+order[2].count+order[3].count else order[1].count
    assert(marker:GetAttribute("Verified")==expected)
    local race=storage:FindFirstChild("Race")
    local ride=place:GetService("StarterPlayer").StarterPlayerScripts.Ride
    assert(ride.Source:sub(1,#gate)==gate)
    local function ready()
        return call(ride,ride.Source:sub(1,#gate).."\nreturn true")
    end
    if scenario~="retry" then
        assert(marker:GetAttribute("ContentFailed") and not race and not storage:FindFirstChild("CNOLMOpening"))
        assert(not attempts[if scenario=="late" then 5 else 3])
        assert(not ready() and gui:FindFirstChild("LoadFailure"))
        if scenario=="missing" then
            assert(attempts[2]==3 and #waits==2 and waits[1]==1 and waits[2]==2)
        else
            assert(attempts[2]==1 and #waits==0)
        end
        print(scenario,"blocked before race replication, client showed failure")
        return
    end
    assert(race and not marker:GetAttribute("ContentFailed") and nextBank==#rows+1)
    preview()
    assert(attempts[2]==2 and #waits==1 and waits[1]==1)
    assert(race:GetAttribute("ReadyCount")==#race:GetDescendants())
    -- The client must wait for the very last descendant, including a page
    -- beneath a ModuleScript, before requiring any of the race modules.
    local page=race.Training.Page1
    page.Parent=nil
    local resumed=false
    env.task.wait=function(t)
        assert(t==.25 and not resumed,"Client did not resume when complete")
        resumed=true
        page.Parent=race.Training
    end
    assert(ready() and resumed and #gui:GetChildren()==0)
    local decoder=call(race.Decode)
    env.require=function(module) assert(module==race.Decode) return decoder end
    local tables,texts=0,0
    for path,record in files do
        local obj=race
        for _,piece in string.split(path:match("^(.+)%.%w+$"),"/") do
            obj=assert(obj:FindFirstChild(piece),path)
        end
        if layout.modules[path] then
            assert(call(obj)~=nil,"Reader failed: "..path)
            tables+=1
        elseif path=="StoryData/Sign_1.txt" then
            assert(not storage.CNOLMOpening.StoryData:FindFirstChild("Sign_1"))
            local bytes=encoding:Base64Decode(buffer.fromstring(obj.Value))
            local pixels=encoding:DecompressBuffer(bytes,rb.Enum.CompressionAlgorithm.Zstd)
            assert(serde.hash("sha256",buffer.tostring(pixels))==
                "a282dc9b5f6431443309fed2b844d3cb9d0c0efa72d7cc8d40b5c2740e1fa1c0","Wrong lounge sign")
            assert(#obj.Value<190000,"Sign does not fit the original page")
        else
            assert(serde.hash("sha256",obj.Value)==record[2],path)
            texts+=1
        end
    end
    local courses=serde.decode("json",race.RaceData.Index.Value)
    for i=0,8 do assert(courses["race"..i]) end
    print("Recovered from failed request and delayed page,",#rows,"banks,",tables,
          "readers,",texts,"text hashes, The Tape Beyond, 9 courses")
end

run("missing")
run("corrupt")
run("late")
run("retry")
