-- Shuriken, level9. A pair of independent streams per emitter drives
-- the authored settings. Each camera sees the same puffs from its own
-- angle. Time is measured from the scene, including the station.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local C=(CFrame or lib.CFrame).new
local data=if game then require(script.Parent.DancerData) else require("./DancerData")
local Random=if game then require(script.Parent.PlayerRandom) else require("./PlayerRandom")
local recipe=if game then require(script.Parent.SmokeData) else require("./SmokeData")
local Smoke={}
local center=V(0,-215,-690)
local floor=math.floor
local word=buffer.create(4)
local function float(x)
	buffer.writef32(word,0,x)
	return buffer.readf32(word,0)
end
local step=float(1/60)
-- Shuriken wraps its single-precision clock every second. At nominal
-- emission boundaries (60 vs 20 or 50 Hz), accumulating in double
-- precision advances the visible birth by an entire tick.
local function timeline(fields,time)
	local target=math.max(0,math.round(time*60)+11)
	if not fields.frame or fields.frame>target then
		fields.frame,fields.phase,fields.loops=0,0,0
	end
	local phase=fields.phase
	local loops=fields.loops
	for _=fields.frame+1,target do
		phase=float(phase+step)
		if phase>=1 then phase-=1 loops+=1 end
	end
	fields.phase,fields.frame,fields.loops=phase,target,loops
	return loops+phase
end

function Smoke.prepare()
	local fields={dots={},systems={}}
	for i,d in recipe do
		local t=data.smoke[i]
		local cf=C(t[1],t[2],-t[3],-t[4],-t[5],t[6],t[7])
		local group={d=d,base=#fields.dots,cf=cf}
		fields.systems[i]=group
		for j=1,d.count do
			fields.dots[group.base+j]={emitter=i,life=d.life,alpha=d.tint[4]/255}
		end
	end
	return fields
end

local function spawn(p,group,j)
	local d=group.d
	-- One draw serves both size and rotation. The second becomes the
	-- particle's own randomSeed. Shape advances once, or three times
	-- with randomDirection enabled (azimuth and a uniform unit sphere).
	local u=group.init:value()
	group.init:discard(1)
	p.seed=group.init.d
	local theta=group.shape:range(0,6.2831854820251465)
	local radial=V(math.cos(theta),math.sin(theta),0)
	local dir=if d.randomDirection then group.shape:sphere() else radial
	p.pos=radial*d.radius
	p.velocity=dir*d.speed
	p.origin=group.cf*p.pos-center
	p.drift=group.cf:VectorToWorldSpace(p.velocity)
	p.size=d.min+(d.max-d.min)*u
	local angle=(2*u-1)*d.spin
	p.cos,p.sin=math.cos(angle),math.sin(angle)
	p.birth=(floor(j/d.count)-1)*d.life+(j%d.count)/d.rate-(if j<d.count then d.warm else d.phase)
end

-- The pool is smaller than rate*lifetime on two rings. Rejected
-- emissions consume neither stream. Once full, the next accepted run
-- starts as soon as the corresponding particles from the prior run die.
function Smoke.advance(fields,time)
	if fields.time==time then return end
	fields.time=time
	local now=timeline(fields,time)
	for _,group in fields.systems do
		local d=group.d
		local clock=d.life+now-1/d.rate
		-- At 20 Hz the prewarm leaves a small negative fractional credit.
		local credit=if d.rate==20 then -2e-7 else 0
		local index=floor(clock*d.rate+credit)
		local cycle=floor(index/(d.life*d.rate))
		local last=cycle*d.count+math.min(d.count-1,index-cycle*d.life*d.rate)
		local first=math.max(0,last-d.count+1)
		local j=group.cursor
		if not j or j<first or j>last+1 then
			j=first
			group.init=Random.new(d.seed)
			group.shape=Random.new(d.seed+1)
			group.init:discard(j*2)
			group.shape:discard(j*(if d.randomDirection then 3 else 1))
		end
		for k=j,last do
			spawn(fields.dots[group.base+k%d.count+1],group,k)
		end
		group.cursor=last+1
	end
end

function Smoke.particle(p,time)
	local age=math.clamp(time-p.birth,0,p.life)
	local t=age/p.life
	local radius=p.size*(.48593861+t*t*(.03030045+t*.24566577))
	local alpha
	if p.emitter==1 then alpha=1-t
	elseif t<.2 then alpha=5*t
	elseif t<.62647 then alpha=1-(t-.2)*.045978
	else alpha=(1-t)*2.6247 end
	return p.origin+p.drift*age,radius,p.alpha*alpha
end

local function paint(state,time,right,up)
	local pts=state.pts
	Smoke.advance(state.fields,time)
	for i,p in state.fields.dots do
		local pos,radius,alpha=Smoke.particle(p,time)
		local x=(right*p.cos-up*p.sin)*radius
		local y=(up*p.cos+right*p.sin)*radius
		local i0=(i-1)*4
		pts[i0+1],pts[i0+2],pts[i0+3],pts[i0+4]=pos-x-y,pos+x-y,pos+x+y,pos-x+y
		state.mesh:SetColorAlpha(state.colors[i],math.clamp(alpha,0,1))
	end
	state.mesh:BatchSetValues(state.ids,pts)
end

function Smoke.create(texture,registry,shared)
	local service=game:GetService("AssetService")
	local fields=shared or Smoke.prepare()
	local mesh,ids,colors=require(script.Parent.CardMesh)(#fields.dots,Vector3.zAxis,false,fields.systems[4].base)
	table.insert(registry,mesh)
	local cells={mesh=mesh,fields=fields,colors=colors,ids=ids,pts={}}
	for i,p in fields.dots do
		mesh:SetColor(colors[i],if p.emitter<=2 then Color3.new(0,0,0) else Color3.new(1,1,1))
	end
	paint(cells,0,Vector3.xAxis,Vector3.yAxis)
	local part=service:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	part.Name="Clouds"
	part.Anchored=true
	part.CanCollide=false
	part.CanQuery=false
	part.CanTouch=false
	part.CastShadow=false
	part.TextureContent=texture
	part.Color=Color3.new(1,1,1)
	part.Material=Enum.Material.SmoothPlastic
	part.Transparency=.001
	part.CFrame=C(center)
	pcall(function() part.DoubleSided=true end)
	return part,cells
end

function Smoke.draw(state,dancer,cam,force)
	if not state then return end
	if not force and dancer==state.dancer and dancer.tick==state.last and state.rotation==cam.Rotation then return end
	state.last=dancer.tick
	state.rotation=cam.Rotation
	state.dancer=dancer
	paint(state,dancer.tick/60,cam.RightVector,cam.UpVector)
end
return Smoke
