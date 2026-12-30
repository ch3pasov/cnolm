-- All numbers are Roblox GUI pixels inside the device safe area.
local Layout={}
local min,max,floor=math.min,math.max,math.floor

function Layout.settings(w,h,touch,topInset)
	if not touch then return 512,488,max(.1,min((w-20)/512,(h-20)/488,h/768)),false,.487 end
	-- Keep all five labels below their checkboxes on touch. In portrait,
	-- a side-by-side label is too small and the vertical space is free.
	local x,y=512,299
	-- The Back button shares the top-left corner with the Roblox menu.
	-- Shift only an otherwise overlapping panel down below the top bar.
	local top=max(13,topInset or 0)
	local scale=max(.1,min((w-24)/x,(h-top-13)/y,1.5))
	return x,y,scale,true,max(.5,(top+y*scale*.5)/max(1,h))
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

-- With two cameras the riders sit at the quarter marks. A single set
-- of controls spans the device online, so keep both thumbs outboard
-- of those marks and stack the two action buttons more vertically.
function Layout.controls(w,h,count,slot,online)
	local left,right,base,size=Layout.buttons(w,h,count,slot)
	if online and count==1 and w>h then
		local inset=math.clamp(w*.014,5,26)
		local edge=min(size,max(110,floor(min(w*.16,h*.34))))
		return inset,w-inset,base,edge,.67,.223,.365,.78
	end
	return left,right,base,size,.66,.355,.182,.716
end

-- Solo hints sit clear of the stick and the centre of the handset.
-- Leave room for its 14 px hit margin as well as the prompt's pop-in.
function Layout.prompt(w,h,joining)
	if joining then return w*.5,h*.89 end
	local left,_,base,size=Layout.buttons(w,h,1,1)
	return left+.5*size,base-size-22
end

return Layout
