-- One frame describes simultaneous notes on 18 sustained voices and two
-- percussion bands. Frequencies use 6400 equal intervals per octave above 16 Hz.
local A={}
local clamp,min=math.clamp,math.min
-- The sampler loops inclusive end points. Four full periods fit 490 samples.
local root=4*48000/490
local loGain,hiGain=.29/.066,.29/.014
local read8,read16=buffer.readu8,buffer.readu16
-- MusicLord re-arms its counter immediately inside the final 0.1 s.
-- At the simulation rate there are six increments per pass, independent
-- of the user's display speed. The comparison is strictly greater than.
function A.release(seconds,limit)
	if limit<=0 then return math.huge end
	return seconds*(1+math.floor(limit/6))-.1+(limit%6)/60
end
function A.gain(elapsed,fade,remaining,maximum)
	local blend=clamp(elapsed/math.max(.001,fade),0,1)
	-- The last fade subtracts 0.1 absolute units each second. Its first
	-- decrement runs in the same frame as StartCoroutine(FadeOut).
	local drop=if remaining<=0 then (.016666666666667-remaining)*.1 else 0
	return math.max(0,maximum*blend-drop),maximum*(1-blend),drop>0 and drop>=maximum*blend
end
function A.frame(index,song,elapsed,maximum)
	local spec=index[song[1]]
	local t=elapsed%spec.duration
	local f=math.min(math.floor(t*index.tick),spec.frames-1)
	return f,A.gain(elapsed,song[2],A.release(spec.duration,song[3])-elapsed,maximum or 1)
end
function A.note(bytes,offset)
	local a=read8(bytes,offset+2)/255
	if a==0 then return 0,0 end
	local c=read16(bytes,offset)
	local hz=16*2^(c/6400)
	return hz/root,a*a*loGain
end
function A.noise(bytes,offset)
	local x=read8(bytes,offset)/255
	return min(4,x*x*hiGain)
end
return A
