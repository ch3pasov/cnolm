-- TombStone.AxKUpdate and IconHonker. The parent inscription scales
-- separately from its number, including when an award restarts the tween.
local Meter={}
local function elastic(age,duration,low)
	if age>=duration then return 1 end
	local t=age/duration
	return 1-(1-low)*2^(-10*t)*math.cos(2*math.pi*t/.3)
end
local function back(age)
	if age>=.2 then return 1 end
	local t=age/.2-1
	return 1+.6*t*t*(2.70158*t+1.70158)
end
function Meter.step(state,lives,points,dt)
	local lc,pc=state.lives~=lives,state.points~=points
	state.lifeTime=if lc then 0 else math.min(1.6,(state.lifeTime or 1.6)+dt)
	state.tick=if pc then 0 else math.min(.2,(state.tick or .2)+dt)
	state.lives,state.points=lives,points
	return elastic(state.lifeTime,.6,.4),elastic(state.lifeTime,1.6,.001),back(state.tick),lc or pc
end
function Meter.text(lives,points)
	return string.format("%d%03d",math.clamp(lives-1,0,9),math.clamp(points,0,999))
end
function Meter.charge(current,target,dt,active)
	local goal=if active then math.clamp(target,0,1) else 0
	return current+(goal-current)*math.min(1,dt*(if active then 4 else 14))
end
function Meter.intensity(charge)
	local light=math.min(8,charge*16)
	return if light<=.02 then 0 else light
end
-- Tombchrome uses the ambient and direct lights of the loaded scene.
-- Median radiance of the same lower face in seven neutral poses per
-- course (Drift). Do not tint the emissive rods, lettering or lamps.
local slab={
	{106,84,95},{101,66,62},{99,67,76},{101,66,62},
	{84,95,106},{51,40,68},{26,25,27},{81,102,120},
}
function Meter.marble(original,level)
	local target=slab[level] or slab[1]
	local bytes=buffer.len(original)
	local out=buffer.create(bytes)
	buffer.copy(out,0,original,0,bytes)
	for i,base in {104,84,95} do
		local gain=target[i]/base
		if gain==1 then continue end
		for p=i-1,bytes-1,4 do
			buffer.writeu8(out,p,math.min(255,math.round(buffer.readu8(original,p)*gain)))
		end
	end
	return out
end
return Meter
