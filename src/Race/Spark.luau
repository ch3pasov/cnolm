-- resources 2886 and 2887. One shared world-space burst for both cameras.
local R=if game then nil else require("@lune/roblox")
local V,C=Vector3 or R.Vector3,CFrame or R.CFrame
local Data=if game then require(script.Parent.SparkData) else require("./SparkData")
local Spark={}
local dt=1/60
local tau=math.pi*2
local cone=math.tan(math.rad(11.92818928))
local terminal=V.new(0,9*19.62*dt,0)
local gold={V.new(174,149,0),V.new(232,41,0),V.new(255,0,0),28334/65535}
local green={V.new(35,174,0),V.new(56,0,232),V.new(93,89,219),40863/65535}
local function ease(t,a,b)
	return a+(b-a)*t*t*(3-2*t)
end
function Spark.look(k,u)
	local t=math.clamp(u,0,1)
	local d=if k==6 then green else gold
	local peak=.0945615023
	local width
	if t<peak then
		local r=t/peak
		width=ease(r,0,1)+34.4894524*peak*r*(1-r)^2
	else
		local r=(t-peak)/(1-peak)
		width=ease(r,1,0)+2.54062819*(1-peak)*r*r*(1-r)
	end
	local color=if t<d[4] then d[1]:Lerp(d[2],t/d[4]) else d[2]:Lerp(d[3],(t-d[4])/(1-d[4]))
	return width,math.max(0,1-t*(65535/52621))*(185/255),color*(1/255)
end
function Spark.dot(cf,x,y,size,life,rotation,delay)
	local axis=cf.RightVector*x+cf.UpVector*y
	local speed=(cf.LookVector+axis*cone).Unit*72
	return {pos=cf.Position+axis*.2,drift=speed-terminal,size=size,life=life,
		cos=math.cos(rotation),sin=math.sin(rotation),delay=delay}
end
function Spark.sample(p,age)
	-- Birth applies the .1 velocity damper with zero advance. Later ticks
	-- add negative gravity first. Sum the geometric progression exactly.
	local f=age*60
	local n=math.floor(f+.000001)
	local k=.9^n
	local speed=p.drift*k+terminal
	local at=p.pos+(p.drift*(9*(1-k))+terminal*n)*dt
	return at+speed*((f-n)*dt),speed
end
function Spark.emit(sim,index,item,at)
	local level=Data[sim.road.level]
	local a=level and level[index]
	local cf
	if a then
		local f,u=V.new(a[1],a[2],a[3]).Unit,V.new(a[4],a[5],a[6])
		local r=f:Cross(u).Unit
		cf=C.fromMatrix(at,r,r:Cross(f),-f)
	else cf=C.new(at)*item.cf.Rotation end
	local state=(index*1753+math.floor(sim.time*60+.5)*93563+sim.serial*6869)%2147483646+1
	local function random()
		state=(state*48271)%2147483647
		return state/2147483647
	end
	local group={since=sim.time,kind=item.kind}
	for i=1,11 do
		local angle=random()*tau
		group[i]=Spark.dot(cf,math.cos(angle),math.sin(angle),.1+random()*.5,.25+random()*.75,random()*tau,if i<=8 then 0 else 4*dt)
	end
	table.insert(sim.sparks,group)
end
function Spark.step(sim)
	while sim.sparks[1] and sim.time-sim.sparks[1].since>1+4*dt do table.remove(sim.sparks,1) end
end
return Spark
