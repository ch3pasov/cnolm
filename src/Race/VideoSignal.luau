-- Sampling math for the two enabled postVHSPro passes. Coordinates in
-- the captured D3D9 render texture start at the top left. The game
-- uses 400 picture rows, a separate 240-row noise field, no scanline
-- dimming, no film grain and the old three-phase colour response.
local Signal={}
local abs,cos,sin,floor,clamp=math.abs,math.cos,math.sin,math.floor,math.clamp
local tau=2*math.pi
local function frac(t) return t-floor(t) end
local function smooth(t) return t*t*(3-2*t) end
Signal.lines=400
Signal.noiseLines=240
Signal.q=1.09

-- Averaging the fractional row error in postVHSPro_First is a small
-- sawtooth, not a fixed camera shake. For a window of H pixels, the
-- centres sample H/gcd(H,400) equally spaced phases. The half-pixel
-- offset is important, particularly at 400 and 800 pixels.
function Signal.grid(height)
	local h=math.max(1,math.round(height))
	local a,b=h,Signal.lines
	while b~=0 do a,b=b,a%b end
	return h/a,.5*(Signal.lines/a%2),a/Signal.lines
end
function Signal.roll(t,phases,offset,step)
	return (frac(phases*frac(t)+offset)-.5)*step
end

-- The three holds in postVHSPro_First advance at different rates.
-- A hold repeats one input row across the interval to its trailing edge.
local function stretch(y,lines,phase,edge,maximum)
	local stop=floor((1-frac(edge))*lines)
	local row=y*lines
	if row>=stop or row<=stop-maximum then return y end
	local p=floor(phase*2)*.5
	local a=frac(p)
	local envelope=math.max(.5,.5+.5*cos(tau*y*a+p))
	local span=floor(maximum*envelope*(.5+.5*cos(tau*y*2*(1-a)+math.pi-p)))
	if row>stop-span then return stop/lines end
	return y
end
function Signal.line(t,y,lines,noiseLines)
	lines=lines or Signal.lines
	noiseLines=noiseLines or Signal.noiseLines
	local phase=frac(t)
	y=(floor(y*lines+phase)-phase)/lines
	y=stretch(y,lines,t,.5*t,15)
	y=stretch(y,lines,1.2*t,.45*t+.5,8)
	y=stretch(y,lines,.5*t,.25-.35*t,11)
	-- In the final scene the two grids coincide. The shader bypasses
	-- the second floor, including on a stretched picture sample.
	local noise=if noiseLines==lines then y else (floor(y*noiseLines+phase)-phase)/noiseLines
	local shift=if frac(y*lines*.5)<.5 then .5*sin(t*13000) else 0
	return y,noise,shift
end
-- The original's moving horizontal disturbance is a thresholded
-- remainder. Suppress the division at zero and invisible samples.
function Signal.tracking(t,y)
	local p=t*5
	local period=abs(sin(p))
	if period<=.95 then return 0 end
	local u=(.5*p+sin(p+sin(p*.63))+4*y)%period
	if u<=.95 then return 0 end
	return smooth((u-.95)/u)*20
end
-- Both ends of the interpolated hash land on integer samples. Cache
-- them in a bounded ring, including the key to avoid a repeating pattern.
local keys,hashes=table.create(2048),table.create(2048)
local function hash(i)
	local k=1+i%2048
	if keys[k]~=i then
		keys[k]=i
		hashes[k]=frac(sin(i)*43758.546875)
	end
	return hashes[k]
end
local function valueNoise(t,base)
	local i=floor(t)+base
	local a,b=hash(i),hash(i+1)
	return a+(b-a)*smooth(frac(t))
end
-- The slowly varying term is shared by all samples on a noise row.
function Signal.envelope(t,y,minimum)
	local a=valueNoise(.01*y+2*t,170)
	if minimum and a<minimum then return 0 end
	local b=a*valueNoise(.011*y+2*t,1170)
	if minimum and b<minimum then return 0 end
	return b*valueNoise(.51*y+2*t,591)
end
function Signal.grain(t,x,y)
	local a,b,c,d=frac(y*470.782715),frac((x+.01*t)*491.187103),frac((x+.01*t)*443.897491),frac(y*397.297302)
	local h=a*(c+19.19)+b*(d+19.19)+c*(b+19.19)+d*(a+19.19)
	return frac((c+h)*(d+h))
end
function Signal.speckle(t,x,y)
	local p=t*5
	local q=((.5*x+1+8*p)*12.9898+(y+3+16*p*cos(p))*78.233)/3.14
	local w=frac(sin(frac(q)*3.14)*43758.546875)
	return w*w
end
function Signal.noise(t,x,y,threshold)
	local v=.3+Signal.envelope(t,y)*(.3+Signal.grain(t,x,y))
	local line=Signal.tracking(t,y)
	return if v>=threshold then .1*v else 0,if line>0 then line*Signal.speckle(t,x,y) else 0
end
-- Run once for both cameras. Adjacent rows pointing at the same noise
-- sample form one strip, including the three travelling line holds.
-- The first dimension is bounded, so a very noisy frame cannot grow
-- the number of UI objects or allocate a new table on every draw.
function Signal.bands(t,height,threshold,rows,limit,holds,lines)
	lines=lines or Signal.lines
	local noiseLines=math.min(lines,Signal.noiseLines)
	local n,last,current=0,nil,nil
	local count,previous,span=0,nil,nil
	local phase=frac(t)
	local canTrack=abs(sin(t*5))>.95
	-- A direct viewport only has the two-row line-noise texture.
	-- No work on the quiet frames when it has no tape atlas or holds.
	if not (canTrack or threshold or holds) then return 0,0 end
	local minimum=threshold and (threshold-.3)/1.3
	for j=0,lines-1 do
		local source,noise,shift=Signal.line(t,(j+.5)/lines,lines,noiseLines)
		-- A hold must point at one *picture* sample, not just the same
		-- coarser noise sample. Consecutive holds can also run together.
		if holds then
			if source==previous and abs(source*lines-math.round(source*lines))<1e-6 then
				if not span then
					count+=1
					span=holds[count] or {}
					holds[count]=span
					span.first,span.source=j-1,math.round(source*lines)
				end
				span.stop=j+1
			else
				span=nil
			end
			previous=source
		end
		if noise==last then
			if current then current.top=j+1 end
			continue
		end
		last,current=noise,nil
		local y=noise*height
		local gain=if canTrack then Signal.tracking(t,y) else 0
		local env=if threshold then Signal.envelope(t,y,minimum) else 0
		local peak=.3+1.3*env
		if gain<.002 and (not threshold or peak<threshold) then continue end
		local cut=if env>0 then clamp((threshold-.3)/env-.3,0,1) else 1
		local power=.1*peak
		local track=gain>power*(1-cut)
		local weight=if track then gain else power*(1-cut)
		if weight<.002 then continue end
		local k=n+1
		if n==limit then
			k=1
			for i=2,n do if rows[i].weight<rows[k].weight then k=i end end
			if weight<=rows[k].weight then continue end
		else
			n=k
		end
		local band=rows[k] or {}
		rows[k]=band
		current=band
		band.bottom,band.top,band.shift=j,j+1,shift
		band.gain,band.weight=if track then gain else power,weight
		band.sample=if track then 16 else math.min(15,floor(cut*16))
		band.seed=math.round(noise*noiseLines+phase)
	end
	return n,count
end
function Signal.bend(u,v,amount)
	local x,y=u-.5,v-.5
	local scale=1+1.2*amount*x*x*y*y
	return .5+x*scale,.5+y*scale
end
-- Distinct luma/chroma filters from constants c12..c23. Use the same
-- data for offline response checks and for live edge and echo weights.
local yk={.000134711,-.000226705,-.000777988,-.000997809,-.000522802,.000344691,.000768930,.000275591,-.000373434,.000522796,.003813817,.007502825,.006786001,-.002636726,-.019461183,-.033792481,-.029921971,.005032552,.071226463,.151755914,.218166471,.071226463}
local ck={.001845562,.002381606,.003040177,.003838976,.004795341,.005925312,.007242534,.008757043,.010473987,.012392365,.014503872,.016791957,.019231195,.021787070,.024416251,.027067414,.029682614,.032199200,.034552198,.036677007,.038512316,.040003043}
local yd,cd=0,0
for k=1,22 do
	yk[k]*=2.22793484
	ck[k]*=2.52450657
	yd+=yk[k]*(22.5-k)
	cd+=ck[k]*(22.5-k)
end
function Signal.delay(bleed) return yd*bleed,cd*bleed end
function Signal.encode(r,g,b)
	return .2989*r+.5959*g+.2115*b,.587*r-.2744*g-.5229*b,.114*r-.3216*g+.3114*b
end
function Signal.decode(y,i,q,gamma)
	local r,g,b=y+i+q,.956*y-.272*i-1.106*q,.621*y-.6474*i+1.7046*q
	if gamma~=1 then r,g,b=abs(r)^gamma,abs(g)^gamma,abs(b)^gamma end
	return clamp(r,0,1),clamp(g,0,1),clamp(b,0,1)
end
function Signal.sample(read,x,y,bleed,gamma)
	local l,i,q=0,0,0
	for k=1,22 do
		local a,b,c=Signal.encode(read(floor(x-(22.5-k)*bleed),y))
		l+=a*yk[k]
		i+=b*ck[k]
		q+=c*ck[k]
	end
	return Signal.decode(l,i,q*Signal.q,gamma)
end
-- Normalised step response for a vertical luminance or chroma edge.
function Signal.step(x,bleed)
	local l,c=0,0
	for k=1,22 do
		if x>=(22.5-k)*bleed then l+=yk[k] c+=ck[k] end
	end
	return l,c
end
return Signal
