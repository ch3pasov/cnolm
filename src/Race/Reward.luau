-- Prop.Update runs after the trigger callback. The capsule and all 34
-- child sensors can keep overlapping while the token changes size.
local Reward={}
local function duration(kind) return if kind==5 then .5 else .4 end
local dt=1/60
function Reward.scale(kind,age)
	local t=math.clamp(age/duration(kind),0,1)
	if t==0 then return 1 elseif t==1 then return 0 end
	if kind==0 then
		-- AxKEasing.EaseOutBack(1,0,t)
		local x=t-1
		return -x*x*(2.70158*x+1.70158)
	end
	-- ExtraLife and DoubleCollectible use EaseInOutElastic. The factor
	-- passes through zero. Keep the sign when moving the model's pivot.
	local x=2*t-1
	local wave=math.sin((x-.075)*(2*math.pi/.3))
	return if x<0 then 1+.5*2^(10*x)*wave else -.5*2^(-10*x)*wave
end
function Reward.step(sim)
	for i,since in sim.shrinking do
		if sim.time-since>duration(sim.road.items[i].kind)+1e-6 then
			sim.shrinking[i]=nil
			for _,p in sim.players do p.overlap[i]=nil end
		end
	end
end
function Reward.factor(sim,i,visual)
	local start=sim.shrinking and sim.shrinking[i]
	if not start then return if sim.collected[i] then 0 else 1 end
	local extra=if visual then dt+(sim.renderRemainder or 0) else 0
	return Reward.scale(sim.road.items[i].kind,sim.time-start+extra)
end
return Reward
