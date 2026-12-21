-- Shared by the client and the deterministic test drive in CI.
local Sim=if game then require(script.Parent.Simulation) else require("./Simulation")
local Chase=if game then require(script.Parent.Chase) else require("./Chase")
local Flight=if game then require(script.Parent.Flight) else require("./Flight")
local RenderPose=if game then require(script.Parent.RenderPose) else require("./RenderPose")
local Range=if game then require(script.Parent.Range) else require("./Range")

local Session={dt=Sim.dt}
Session.__index=Session

function Session.new()
	local self=setmetatable({road=Range.new()},Session)
	self:reset()
	return self
end

function Session:reset()
	self.sim=Sim.new(self.road,1,false,false)
	self.driver=self.sim.players[1]
	self.camera=Chase.new(self.road)
	self.pose=RenderPose.new()
	self.ending=0
	self.ticks=0
	self.pose:capture(self.driver,self.camera:fixed(self.driver),0)
end

function Session:step(input)
	local sim,p=self.sim,self.driver
	if sim.phase~="race" then
		self.ending+=Sim.dt
		if self.ending>=2 or (input.press and self.ending>.25) then self:reset() end
		return
	end
	sim:tick({input})
	self.ticks+=1
	if p.mode=="ride" then Flight.step(p,input,Sim.dt) end
	self.pose:capture(p,self.camera:fixed(p),sim.time)
end

function Session:sample(rest)
	self.pose:sample(self.driver,rest)
	return self.pose
end
return Session
