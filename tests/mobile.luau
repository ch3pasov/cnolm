local M=require("../src/Race/TouchLayout")
local Input=require("../src/Race/InputModel")

local checked=0
local smallest=math.huge
for _,size in {{320,568},{375,621},{390,713},{390,844},{402,801},{440,956},
	{506,295},{614,360},{765,374},{912,420},{742,544},{768,980},{1019,708},{1136,823},
	{1312,943},{1440,716},{1440,863},{1920,1080}} do
	local w,h=unpack(size)
	local pw,ph,scale=M.settings(w,h,true)
	assert(pw*scale<=w-23 and ph*scale<=h-25)
	local title,bar,tall,growth,tapW,tapH=M.menu(w,h)
	assert(title*tapW>76 and title*tapH>=37)
	assert(bar*342<=w)
	local actionsBottom=h*.47+((if tall then 580 else 562)-384+1.48*tapH)*title
	assert(actionsBottom<h-11)
	for count=1,2 do
		for i=1,count do
			local x,y,sw,sh=M.lane(count,i,w<h,.5)
			local l,r,b,n=M.buttons(w,h,count,i)
			assert(l>=x*w and r<=(x+sw)*w and b<=(y+sh)*h and b-n>=y*h)
			assert(l+n<r-n and n>=72)
			smallest=math.min(n*.5,smallest)
			local _,_,wx,wy=M.lane(count,i,w<h,.5,i)
			assert(wx==1 and wy==1)
			checked+=1
		end
	end
end

local m=Input.new()
m:start(2,{})
m.touch.x,m.touch.y=Input.stick(-1,0)
m.touch2.x,m.touch2.y=Input.stick(0,1)
m:button("touch",5,true)
m:button("touch2",6,true)
m:button("touch2",5,true)
local a,b=m:read(1),m:read(2)
assert(a.press and a.jump and not a.dive and a.x==-1 and a.y==0)
assert(b.press and b.jump and b.dive and b.x==0 and b.y==1)
m:button("touch",5,false)
assert(not m:read(1).jump and m:read(2).jump and m:read(2).dive)
m:clear()
for i=1,2 do
	local neutral=m:read(i)
	assert(not neutral.press and not neutral.dive and not neutral.jump and neutral.x==0 and neutral.y==0)
end
print(string.format("PASS %d touch layouts, smallest dive diameter %.1f px and independent dual input",checked,smallest))
