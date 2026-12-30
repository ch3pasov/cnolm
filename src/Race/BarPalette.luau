-- Four lighting probes in the bar. Each palette entry maps one group of
-- surface vertices to four RGB values and a single hair coverage value.
-- Bones, lens motion, gesture timing and the phone stencil remain live.
local api=if game then nil else require("@lune/roblox")
local Costume=if game then require(script.Parent.Costume) else require("./Costume")
local Case=if game then require(script.Parent.CaseLight) else require("./CaseLight")
local V=(Vector3 or api.Vector3).new
local C=(CFrame or api.CFrame).new
local RGB=Color3 or api.Color3
local rgb=RGB.fromRGB
local V2=(Vector2 or api.Vector2).new
local Palette={}
Palette.__index=Palette
local byte,short=buffer.readu8,buffer.readu16

function Palette.decode(data)
	assert(buffer.readstring(data,0,4)=="BAR1","Unknown bar palette")
	local offset=4
	local eyes,groups={},{}
	for i=1,4 do
		local x={}
		for j=1,12 do x[j]=buffer.readf32(data,offset) offset+=4 end
		eyes[i]=C(unpack(x))
	end
	while offset<buffer.len(data) do
		local key=byte(data,offset)
		local k=if key==0 then "Hand" else "Hero"..key
		local at=buffer.readu32(data,offset+1)
		local n,count=short(data,offset+5),short(data,offset+7)
		offset+=9
		local entries=offset+2*n
		local probe={{},{},{},{}}
		for i=1,count do
			for j=1,4 do
				local p=entries+16*(i-1)+4*(j-1)
				probe[j][i]=rgb(byte(data,p),byte(data,p+1),byte(data,p+2))
			end
		end
		groups[k]=groups[k] or {}
		groups[k][at]={data=data,entry=entries,offset=offset,n=n,colors=probe}
		offset=entries+16*count
	end
	assert(offset==buffer.len(data),"Incomplete bar palette")
	return {groups=groups,eyes=eyes}
end
local baked
function Palette.new(pass,data)
	if not data then
		if not baked then
			local e=game:GetService("EncodingService")
			local b=e:Base64Decode(buffer.fromstring(script.Parent:WaitForChild("BarTones").Value))
			baked=Palette.decode(e:DecompressBuffer(b,Enum.CompressionAlgorithm.Zstd))
		end
		data=baked
	end
	return setmetatable({source=data,pass=pass,surfaces={},weights=table.create(4,0)},Palette)
end

-- The bar has a coloured environment on the near camera layer. The
-- diffuse samples alone leave the unlit phone case neutral grey. Fit
-- the residual to both the lit and unlit sides of the source handset.
-- Do this once when binding a palette, before the tape colour transform.
local function indirect(c,tag,amount)
	local r,g,b=c.R,c.G,c.B
	if tag=="device" then
		r+=.103*amount
		g+=.098*amount
		b+=.146*amount
	elseif tag=="Grip" or tag=="Palm" or tag=="Thumb" then
		r+=.069*amount
		g+=.074*amount
		b+=.104*amount
	elseif tag=="Hair" then
		r+=.093*amount
		g+=.068*amount
		b+=.075*amount
	else
		-- Preserve the lower, saturated ramp on the shaded side of clothing.
		local gain=.115*math.clamp((r+g+b-1.61)*1.42,0,1)*amount
		r+=gain
		g+=gain
		b+=gain
	end
	return RGB.new(math.min(r,1),math.min(g,1),math.min(b,1))
end
local function handSurface(pass,d,raw,source,s)
	local items,triangles={},{}
	for i=1,d.nv do
		local v=Costume.wristSample(raw,d,i,pass.hand)
		v.group=short(source.data,source.offset+2*(i-1))+1
		items[i]=v
	end
	local first=d.patch[1]-6*d.nf
	for i=1,d.nf*3 do triangles[i]=1+short(raw,first+2*(i-1)) end
	return {items=items,triangles=triangles,paint=s}
end
function Palette:surface(d,key,raw)
	local group=self.source.groups[key]
	local source=group and group[d.at]
	assert(source and source.n==d.nv,"Bar palette does not match "..key.."/"..d.tag)
	local s={tones=source,key=key,tag=d.tag,patch=d.patch[1],descriptor=d,raw=raw}
	if key=="Hand" and d.tag~="device" and d.skin then
		local hand=self.pass.clothes.Hand or {frames={},revision=0}
		s.part=handSurface(self.pass,d,raw,source,s)
		hand[string.lower(d.tag)]=s.part
		if d.tag=="Palm" then self.palm=s end
		self.pass.clothes.Hand=hand
	end
	return s
end
-- Keep the skinned geometry immutable. Rebuilding the GPU skin for
-- vertex-colour changes blocks display on large swipes in Studio.
function Palette:bind(s,media)
	local src,d,raw=s.tones,s.descriptor,s.raw
	local pass=self.pass
	local width=256
	local h=math.ceil(d.nf/128)*2
	s.image=media:load(pass.prefix.."Tiles/"..s.key.."/"..d.at,width,h)
	s.dim=V2(width,h)
	s.bytes=buffer.create(width*h*4)
	s.colors={{},{},{},{}}
	s.links,s.alpha,s.prev={},{},{}
	for n=1,#src.colors[1] do
		s.links[n]={}
		s.alpha[n]=byte(src.data,src.entry+(n-1)*16+3)*16777216
		for j=1,4 do
			local v=indirect(src.colors[j][n],s.tag,pass.reflection or 0)
			if pass.channels then v=RGB.new(pass.channels(v.R,v.G,v.B,pass.signalQ)) end
			-- Native vectors keep the blends in registers. Constructing up
			-- to three Color3 objects per entry stalls the camera on a swipe.
			s.colors[j][n]=V(v.R,v.G,v.B)
		end
	end
	local function link(id,p)
		local group=short(src.data,src.offset+id*2)+1
		local a=s.links[group]
		a[#a+1]=p
	end
	local at=s.patch-6*d.nf
	for i=0,d.nf-1 do
		local p=(i%128)*8+math.floor(i/128)*2048
		local b=short(raw,at+2)
		link(short(raw,at),p)
		link(b,p+4)
		link(short(raw,at+4),p+1024)
		link(b,p+1028)
		at+=6
	end
	s.values=table.clone(s.colors[4])
	s.actor=tonumber(s.key:match("Hero(%d)"))
	if s.key=="Hand" and s.tag=="device" and pass.depth and not pass.reduced then
		self.case=Case.new(pass,d,raw,s)
	end
	s.raw=nil
	table.insert(self.surfaces,s)
	return s.image
end
local write,round=buffer.writeu32,math.round
local function upload(s,u,v,w,valuesOnly)
	local x,y,z,t=unpack(s.colors)
	local out,prev=s.values,s.prev
	local buf,alpha,links=s.bytes,s.alpha,s.links
	local dirty=false
	for i=1,#out do
		local col
		if w==0 then
			col=x[i]+(y[i]-x[i])*u
		elseif w==1 then
			col=z[i]+(t[i]-z[i])*v
		else
			local low=x[i]+(y[i]-x[i])*u
			local high=z[i]+(t[i]-z[i])*v
			col=low+(high-low)*w
		end
		out[i]=col
		if valuesOnly then continue end
		local q=round(col.X*255)+round(col.Y*255)*256+round(col.Z*255)*65536+alpha[i]
		if prev[i]~=q then
			prev[i]=q
			dirty=true
			for _,offset in links[i] do write(buf,offset,q) end
		end
	end
	if dirty then s.image:WritePixelsBuffer(V2(),s.dim,buf) end
end

-- Quantise only light changes. The camera, joints and stencil still move
-- on every presentation. Ignore the original 2 cm camera sway at rest.
function Palette:mix(eye)
	local w=self.weights
	local sum,peak,index=0,0,1
	for i,probe in self.source.eyes do
		local d=eye.Position-probe.Position
		local k=.001+d:Dot(d)+1.5*(1-math.min(1,eye.LookVector:Dot(probe.LookVector)))
		local m=1/k
		w[i]=m
		sum+=m
		if m>peak then index,peak=i,m end
	end
	local key,amount=0,0
	for i=1,4 do
		if i~=index then
			local a=math.floor(w[i]*64/sum+.5)
			w[i]=a/64
			amount+=a
		end
	end
	w[index]=(64-amount)/64
	for i=1,4 do key=key*65+w[i]*64 end
	return key
end

function Palette:update(eye)
	local key=self:mix(eye)
	if self.key==key and not self.pending then return end
	self.key=key
	local a,b,c,d=unpack(self.weights)
	local u=if a+b>0 then b/(a+b) else 0
	local v=if c+d>0 then d/(c+d) else 0
	self.turn=(self.turn or 0)%3+1
	self.pending=false
	-- The moving grip reads colours directly. Its hidden skinned parts
	-- still have textures for the fallback path, but need no uploads.
	local hand=self.pass.clothes.Hand
	local live=self.case and hand and hand.palm and hand.palm.clipped
	for _,s in self.surfaces do
		if s.revision==key then continue end
		if live and (s==self.case.target or s.tag=="Thumb") then continue end
		if s.actor and s.painted and s.actor~=self.turn then
			self.pending=true
			continue
		end
		upload(s,u,v,c+d,live and s.part and s.part.clipped)
		s.painted,s.revision=true,key
	end
end
local function deform(surface,poses,keepColors)
	local values=surface.paint.values
	for _,v in surface.items do
		local links=v.links
		if links then
			local p=V()
			for i=1,#links,2 do p+=poses[links[i]]*v.point*links[i+1] end
			v.live=p
		else v.live=poses[v.joint]*v.point end
		if not keepColors then v.last=values[v.group] end
	end
end
function Palette:wrist(poses,eye,deferred)
	local skin=self.pass.clothes.Hand
	if not skin or not skin.palm or not skin.palm.clipped then return end
	local changed=skin.key~=self.key or skin.relight
	if self.case and (not skin.eye or (eye.Position-skin.eye.Position).Magnitude>.004
		or skin.eye.LookVector:Dot(eye.LookVector)<.999997) then changed=true end
	for i,f in poses do
		if skin.frames[i]~=f then changed=true skin.frames[i]=f end
	end
	if not changed then return end
	skin.key=self.key
	skin.eye=eye
	skin.revision+=1
	deform(skin.palm,poses)
	if skin.grip then deform(skin.grip,poses) end
	-- Keep the phone, stencil, grip and thumb at the current pose.
	-- Share the more expensive specular and hand shadow pass between
	-- the two views. The first exposure always needs valid colours.
	if self.case and deferred and skin.lit then
		deform(skin.thumb,poses,true)
		skin.relight=true
	elseif self.case then
		self.case:draw(skin,poses,eye)
		skin.lit,skin.relight=true,false
	elseif skin.thumb then deform(skin.thumb,poses) end
end
return Palette
