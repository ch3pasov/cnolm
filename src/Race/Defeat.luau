-- Time in this sequence is independent of the frozen race stopwatch.
-- The dead player has a separate clock even while the other one is riding.
local Defeat={timeout=9,retryDelay=1,freeze=1}
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local base=.4247268
local clamp=math.clamp

function Defeat.remaining(t)
	return math.max(0,math.floor(Defeat.timeout-t+.50001))
end

function Defeat.pose(t,clock)
	local frame=math.round(t*60)
	local timer=if frame<30 then frame/30 else 1+1/60+(frame-30)/20
	local y=-1.6+1.3*math.sin(math.min(1,timer)*math.pi*.5)
	if frame>=30 then y+=.1*math.sin(timer-1) end
	-- The last pulse leaves the transform at its frame 33 scale.
	local scale=base
	if frame>=21 then
		local k=math.min(33,frame)
		local before=math.min(1,(k-1)/30)
		local at=if k<31 then k/30 else 1+(k-30)/20
		local x=2*(1.1-at)
		scale=base*(1-.3*before)+.3*math.min(x,1-x)^2
	end
	local u=clamp((frame-21)/36,0,1)-1
	local rip=.6305593*(1+2.70158*u^3+1.70158*u^2)
	local wipe=clamp((t-1)/.9,0,1)
	local cover=math.max(0,2*math.sqrt(1-(1-wipe)^2)-1)
	return y,scale,if frame==0 then 0 else math.rad(20)*math.sin(clock*1.4),math.max(0,rip),cover
end

-- Unity detaches the eleven letters before moving the stone on tick
-- 21. Only the four numbered rigidbodies stay in the moving hierarchy.
-- An impulse of one unit towards the camera plus insideUnitSphere gives
-- the initial velocity. The angular impulse is capped at 7 rad/s.
function Defeat.anchor(frame,start)
	local y,scale,yaw=Defeat.pose(frame/60,start+frame/60)
	return CF.new(0,y,-2)*CF.Angles(0,-yaw,0),scale
end
function Defeat.impulse(rng,origin)
	local function sphere()
		return rng:NextUnitVector()*rng:NextNumber()^(1/3)
	end
	local velocity=origin.ZVector+sphere()
	local torque=sphere()*30
	local mag=torque.Magnitude
	return velocity,if mag<=7 then torque else torque*(7/mag)
end
function Defeat.step(body,prior,oldSize,parent,size)
	-- Semi-implicit gravity. The first step consumes the impulse before
	-- angular damping, which starts on the following tick.
	if body.started then body.spin*=1-.05/60 end
	body.started=true
	body.velocity+=V(0,-9.81/60,0)
	local pos=body.cf.Position+body.velocity/60
	local rot=body.cf.Rotation
	local w=body.spin
	if w.Magnitude>1e-8 then rot=CF.fromAxisAngle(w.Unit,w.Magnitude/60)*rot end
	if body.attached then
		local inside=prior:PointToObjectSpace(pos)
		pos=parent:PointToWorldSpace(inside*(size/oldSize))
		rot=parent.Rotation*prior.Rotation:Inverse()*rot
		body.size=size
	end
	body.cf=CF.new(pos)*rot
end

-- Keep the whole inscription visible in the 20%-width eliminated
-- viewport. Scale the VCR glyphs only when a projected edge would clip.
function Defeat.fit(aspect,scale,angle)
	local cos,sin=math.cos(angle),math.sin(angle)
	local center=.045*math.cos(angle-math.rad(20))-.038*math.sin(angle-math.rad(20))
	local extent=math.max(math.abs(center),math.abs(center+.5*.11772424*sin))
	return math.clamp(.965*1.18*aspect/(scale*(extent+1.505576*math.abs(cos))),0,1)
end

function Defeat.split(sim)
	if not sim.firstOut then return .5 end
	local p=sim.players[sim.firstOut]
	local u=1-(5/6)^(60*(p.outAge or 0))
	return .5+(if sim.firstOut==1 then -.3 else .3)*u
end

return Defeat
