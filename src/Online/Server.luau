-- Roblox adapter. The simulation, queue and relay have no platform calls.
local Players=game:GetService("Players")
local Run=game:GetService("RunService")
local Http=game:GetService("HttpService")
local Teleport=game:GetService("TeleportService")
local Store=game:GetService("MemoryStoreService")
local Storage=game:GetService("ReplicatedStorage")
local Pool=require(script.Parent.Matchmaking)
local Router=require(script.Parent.Router)
local Server={}

function Server.start(race)
	local stream=require(race.CoopStream)
	local courses=require(race.Courses)
	local studio=Run:IsStudio()
	local localRows={}
	local random=Random.new()
	local function guid() return Http:GenerateGUID(false) end
	local remote=Instance.new("RemoteEvent")
	remote.Name="CNOLMOnline"
	local io={studio=studio,enabled=studio or Players.MaxPlayers>=2,
		job=if studio then guid() else game.JobId,
		guid=guid,seed=function() return random:NextInteger(1,2147483646) end,
		now=os.time,spawn=task.defer}
	local map
	local function store()
		if not map then map=Store:GetHashMap("CNOLM-"..game.PlaceId.."-duos-"..Router.version) end
		return map
	end
	function io.read(key)
		if studio then return localRows[key] end
		return store():GetAsync(key)
	end
	function io.update(key,transform)
		if studio then
			localRows[key]=transform(localRows[key])
			return localRows[key]
		end
		return store():UpdateAsync(key,transform,Pool.ttl)
	end
	function io.send(player,...)
		if player.Parent==Players then remote:FireClient(player,...) end
	end
	function io.friend(p,id)
		return studio or p:IsFriendsWithAsync(id)
	end
	function io.teleport(p,trip)
		assert(not studio and p.Parent==Players)
		local options=Instance.new("TeleportOptions")
		options.ReservedServerId=trip.info.pair
		options:SetTeleportData(trip.info)
		Teleport:TeleportAsync(game.PlaceId,{p},options)
	end

	local router=Router.new(io,stream,#courses)
	local pending={}
	local function connect(p)
		if router.players[p] or pending[p] then return end
		local function begin()
			if p.Presence~=Enum.PlayerPresence.Connected then return end
			if pending[p] then pending[p]:Disconnect() pending[p]=nil end
			if p.Parent~=Players or router.players[p] then return end
			local join=p:GetJoinData()
			local arrival=if studio then nil else Pool.arrival(join,p.UserId,os.time(),Router.version,
				game.PlaceId,game.GameId,game.PrivateServerId)
			router:connect(p,arrival,Pool.invite(join.LaunchData))
		end
		pending[p]=p:GetPropertyChangedSignal("Presence"):Connect(begin)
		begin()
	end
	remote.OnServerEvent:Connect(function(p,op,...)
		if op=="hello" then connect(p)
		else router:receive(p,op,...) end
	end)
	Players.PlayerRemoving:Connect(function(p)
		if pending[p] then pending[p]:Disconnect() pending[p]=nil end
		router:disconnect(p)
	end)
	Teleport.TeleportInitFailed:Connect(function(p,_,_,place,options)
		local state=router.players[p]
		local trip=state and state.travel
		if trip and place==game.PlaceId and options and options.ReservedServerId==trip.info.pair then
			router:failed(p,trip)
		end
	end)
	Run.Heartbeat:Connect(function(dt) router:step(dt) end)
	remote.Parent=Storage
end
return Server
