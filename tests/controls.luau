local Input=require("../src/Race/InputModel")
local m=Input.new()
local function equal(x,y) assert(math.abs(x-y)<1e-7,tostring(x).." vs "..y) end
local function vector(i,x,y)
	local input=m:read(i)
	equal(input.x,x)
	equal(input.y,y)
	return input
end
local a,b="Gamepad1","Gamepad2"
assert(m.keys[1][5]=="C" and m.keys[2][6]=="Slash")
assert(not m:bind(2,3,"C") and not m:bind(2,4,"Escape"))
local wasFirst,wasSecond=m.keys[1],m.keys[2]
assert(m:bind(2,3,"I") and m:find("I")==2)
assert(wasFirst==m.keys[1] and wasSecond~=m.keys[2] and wasSecond[3]=="Up")
m:resetKeys()
assert(not m:find("I"))
m:start(2,{a,b},b)
assert(m.slots[b]==1 and m.slots[a]==2)
m:button(1,1,true)
m:button(1,3,true)
vector(1,-1,1)
m:button(1,2,true)
vector(1,0,1)
m:button(1,4,true)
vector(1,0,0)
m:button(2,5,true)
m:button(2,5,false)
local previewX,previewY=m:axes(2)
assert(type(previewX)=="number" and type(previewY)=="number")
local tap=m:read(2)
assert(tap.press and not tap.jump and not m:read(2).press and not m:read(1).press)
m:button(b,5,true)
assert(m:read(1).press and m:read(1).jump and not m:read(1).press)
m:button(b,5,false)
m:button(b,5,true)
assert(m:read(1).press)
m:button(a,6,true)
assert(m:read(2).dive and not m:read(1).dive)
for degree=0,359 do
	local dx,dy=math.cos(math.rad(degree)),math.sin(math.rad(degree))
	for _,r in {0,.15,.2,.21,.55,.899,.9,1,1.3} do
		m:axis(a,dx*r,dy*r)
		m:axis(b,-dy*r,dx*r)
		local scale=math.clamp((r-.2)/.7,0,1)
		vector(1,-dy*scale,dx*scale)
		vector(2,dx*scale,dy*scale)
	end
end
m:disconnect(b)
assert(not vector(1,0,0).jump)
assert(m:connect(b)==1)
m:clear()
assert(not vector(2,0,0).dive)
m:start(2,{b},1)
assert(m.slots[b]==2)
m:start(1,{},2)
m:button(2,5,true)
assert(m:read(1).press)
m:button(2,5,false)
m:button("touch",5,true)
m:button("touch",6,true)
m.touch.x,m.touch.y=Input.stick(.55,0)
local touch=vector(1,.5,0)
assert(touch.jump and touch.dive and touch.press)
m:button("touch",6,false)
assert(m:read(1).jump and not m:read(1).dive)
m:clear()
assert(not m:read(1).jump)
print("2 keyboards, two independent pad slots, 6480 radial samples, edge latching, touch, release and reconnect")

-- A portrait may turn on a sub-frame key press or stick flick. The same
-- tap must never bleed into walking, the actual steering axes or player 2.
do
	for _,starter in {1,2,a,b} do
		m:start(2,{a,b},starter)
		for i=1,2 do
			local g=m.group[i]
			local other=3-i
			for _,key in {1,2} do
				local x=if key==1 then -1 else 1
				m:button(g,key,true)
				assert(m:axes(i)==x)
				m:button(g,key,false)
				assert(m:axes(i)==0 and m:read(other).x==0)
				assert(m:read(i).x==0,"released axis must not restart a swipe")
				m:button(g,key,true)
				assert(m:axes(i)==x)
				m:button(g,key,false)
				assert(m:read(i).x==0 and m:read(i).x==0)
			end
			m:button(g,1,true)
			m:button(g,2,true)
			assert(m:read(i).x==0)
			m:button(g,2,false)
			assert(m:read(i).x==-1)
			m:button(g,1,false)
			assert(m:read(i).x==0)
		end
		for _,pad in {a,b} do
			local i=m.slots[pad]
			for _,x in {-.95,.78,-.37,0,.27} do
				m:axis(pad,x,0)
				local axis=Input.stick(x,0)
				equal(m:read(i).x,axis)
				m:axis(pad,0,0)
				equal(m:read(i).x,0)
				equal(m:read(i).x,0)
				m:axis(pad,x,0)
				m:axis(pad,0,0)
				equal(m:read(i).x,0)
			end
			m:axis(pad,-1,0)
			m:disconnect(pad)
			assert(m:read(i).x==0)
		end
	end
	print("Portrait axes | four starting devices, both seats, dead zone, chords, release and unplug")
end
