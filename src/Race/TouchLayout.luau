-- All numbers are Roblox GUI pixels inside the device safe area.
local Layout={}
local min,max,floor=math.min,math.max,math.floor

function Layout.settings(w,h,touch)
	if not touch then return 512,488,max(.1,min((w-20)/512,(h-20)/488,h/768)),false end
	local wide=w/h>1.42
	local x,y=512,if wide then 299 else 246
	return x,y,max(.1,min((w-24)/x,(h-26)/y,1.5)),wide
end

function Layout.menu(w,h)
	local scale=max(.1,min(w/570,h/768))
	local bar=math.clamp(min((w-32)/342,h/341),.65,1.18)
	local tall=h>w
	local growth=math.clamp(1.04/scale,1,if tall then 1.48 else 1.38)
	local width=math.max(176*growth,math.min(304,116/scale))
	local height=math.max(68*growth,math.min(114,44/scale))
	return scale,bar,tall,growth,width,height
end

function Layout.lane(count,i,portrait,ratio,winner)
	if count==1 or winner then return 0,0,1,1 end
	local side=if i==1 then 0 else ratio+.001
	local size=if i==1 then ratio-.001 else .999-ratio
	if portrait then return 0,side,1,size end
	return side,0,size,1
end

function Layout.buttons(w,h,count,slot)
	local stacked=w<h
	local x,y,sw,sh=Layout.lane(count,slot,stacked,.5)
	local width,height=sw*w,sh*h
	local portrait=width<height*.82
	local edge=floor(min(210,width*.327,height*.414))
	local inset=if portrait then 12 else math.clamp(width*.038,11,58)
	local bottom=if portrait then max(52,min(114,width*.226)) else math.clamp(height*.055,16,30)
	local left=x*w+inset
	local right=x*w+width-inset
	local base=y*h+height-bottom
	return left,right,base,edge
end

return Layout
