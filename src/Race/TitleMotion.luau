-- The coffin keeps turning behind both canvas groups. Only the foreground
-- fades. A reversal starts at the current alpha, including during the intro.
local Motion={}

function Motion.angle(clock)
	return math.floor(clock*22/.75+.5)%480
end

-- 10 Hz samples, evaluated at up to 30 Hz. The last sample already blends
-- to the first to avoid a stutter while the menu is left open.
function Motion.light(clock,enabled)
	local step=if enabled then math.floor(clock*30+.5)%720 else 105
	local a=math.floor(step/3)
	return step,a*960,((a+1)%240)*960,(step%3)/3
end

function Motion.lightPixels(target,data,a,b,t)
	for i=0,959 do
		local from=buffer.readu8(data,a+i)
		buffer.writeu8(target,4*i+3,from+(buffer.readu8(data,b+i)-from)*t+.5)
	end
end

function Motion.face(clock,fade)
	if clock<2/60 then return 0 end
	return math.clamp(clock/fade,0,1)
end

function Motion.panel(source,dest,elapsed)
	local t=math.clamp(elapsed,0,1)
	return dest+(source-dest)*(1-t)^3
end

function Motion.tint(start,pressed,hover,dt)
	local goal=if pressed then .784 elseif hover then .961 else 1
	return start+math.clamp(goal-start,-dt*2.16,dt*2.16)
end
return Motion
