-- Reconstruct Unity's Particles/Additive soft edge in a ViewportFrame.
-- _InvFade = .01. The depth of the closest surface is sampled in gate
-- space, converted to eye depth and applied to the rotating card. The
-- pigment pass uses a representative backdrop for over compositing.
local Portal={}
Portal.__index=Portal
local read,clamp,min,max,floor=buffer.readu8,math.clamp,math.min,math.max,math.floor
local tau=2*math.pi
local bytes=17*17*32*2

function Portal.field(data,at)
	local field=buffer.create(bytes)
	buffer.copy(field,0,data,at,bytes)
	return field
end

local function sample(grid,offset,k,u,v)
	local x,y=floor(u),floor(v)
	local i=offset+k*289+17*y+x
	local a,b=u-x,v-y
	local top=read(grid,i)*(1-a)+read(grid,i+1)*a
	local bottom=read(grid,i+17)*(1-a)+read(grid,i+18)*a
	return top*(1-b)+bottom*b
end

function Portal.fade(grid,band,angle,x,y,depth)
	local u,v=clamp(8+10*x,0,15.99999),clamp(8+10*y,0,15.99999)
	local n=angle%32
	local first=floor(n)
	local mix=n-first
	local a=sample(grid,band,first,u,v)
	local b=sample(grid,band,(first+1)%32,u,v)
	return clamp((a+(b-a)*mix)*(1.05/255)*depth,0,1)
end

function Portal.bind(mesh,center,field)
	-- A fixed mesh can merge coincident positions across UV seams.
	-- Resolve the colour per corner, retaining both handles at a seam.
	local slots,seen={},{}
	for _,face in mesh:GetFaces() do
		local vertices=mesh:GetFaceVertices(face)
		for j,id in mesh:GetFaceColors(face) do
			if seen[id] then continue end
			seen[id]=true
			local p=center+mesh:GetPosition(vertices[j])
			local r2=p.X*p.X+p.Y*p.Y
			if r2<.001 then continue end
			local angle=math.atan2(p.Y,p.X)
			table.insert(slots,{p=p,id=id,phase=angle*32/tau,band=if r2<.14 then 0 else 32*289})
		end
	end
	assert(#slots>=64 and #slots<=96,"portal strips "..#slots)
	return setmetatable({mesh=mesh,field=field,slots=slots},Portal)
end

function Portal:draw(base,scale,cam,spin,time)
	local eye=base:PointToObjectSpace(cam.Position)
	local far=eye.Magnitude>90
	if self.last and time>=self.last and time-self.last<(if far then .075 else 1/45)
		and (eye-self.eye).Magnitude<(if far then 6 else .7) then return end
	self.last,self.eye=time,eye
	local axis=base:VectorToObjectSpace(cam.LookVector)
	local c,s=math.cos(spin),math.sin(spin)
	local turn=spin*32/tau
	for _,slot in self.slots do
		local p=slot.p
		local x=(c*p.X-s*p.Y)*scale.X-eye.X
		local y=(s*p.X+c*p.Y)*scale.Y-eye.Y
		local z=p.Z*scale.Z-eye.Z
		local alpha=1
		if z>.05 then
			x,y=x/z,y/z
			local depth=axis.Z+axis.X*x+axis.Y*y
			alpha=Portal.fade(self.field,slot.band,slot.phase+turn,x,y,depth)
		end
		if not slot.alpha or math.abs(slot.alpha-alpha)>.005 then
			slot.alpha=alpha
			self.mesh:SetColorAlpha(slot.id,alpha)
		end
	end
end

-- An additive source may brighten a white sky, but can never darken it.
-- For a backdrop B and radiance E solve alpha*(C-B)=E in each channel.
-- Only this low-frequency sky estimate depends on the environment.
local palettes={
	[0]={.75,.53,.63},[1]={.80,.69,.80},[2]={.48,.28,.14},
	[3]={.67,.56,.49},[4]={.50,.26,.12},[5]={.13,.13,.21},
	[6]={.18,.055,.16},[7]={.22,.04,.11},[8]={.17,.13,.28},
}
local tables={}
local function byte(x) return floor(clamp(x,0,1)*255+.5) end
function Portal.palette(level,live)
	local key=level*2+(if live then 1 else 0)
	if tables[key] then return tables[key] end
	local bg=palettes[level]
	local dye=if live then {.572414,1,.088235} else {.992647,.167874,.457967}
	local gain=clamp(max(dye[1]/(1-bg[1]),dye[2]/(1-bg[2]),dye[3]/(1-bg[3])),1,
		if level==1 then 1.56 elseif level==0 or level==3 then 1.83 else 2.3)
	local lut={}
	for i=0,255 do
		local energy=if i>=247 then 1 else i/(1.5*255)
		local alpha=min(.98,energy*gain)
		local function channel(k)
			return byte((bg[k]+dye[k]*energy/max(alpha,1e-5))*1.04)
		end
		lut[i]=channel(1)+256*channel(2)+65536*channel(3)+16777216*byte(alpha)
	end
	tables[key]=lut
	return lut
end
return Portal
