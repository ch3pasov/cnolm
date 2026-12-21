-- Standard/Cool, forward base, D3D9 and D3D11. World normals point
-- out of the mesh. Eye and light vectors point away from the surface.
local Model={}
local max,clamp=math.max,math.clamp
local function fifth(x)
	local q=x*x
	return q*q*x
end
-- Unity's Disney diffuse term also drives the ramp sample. Using only
-- N.L misses its dependence on the grazing angle and roughness.
function Model.diffuse(nl,nv,lv,roughness)
	nl,nv=max(0,nl),max(0,nv)
	local b=(1+lv)*roughness-.5
	return nl*(1+b*fifth(1-nl))*(1+b*fifth(1-nv))
end
function Model.rim(nv)
	local u=clamp(1-nv/.3,0,1)
	return u*u*(3-2*u)
end
-- sharedassets2:133. The colour shader takes the vector length of
-- (1-ramp.rgb), rather than using a single ramp channel as the mix.
function Model.linear(diffuse)
	local u=clamp(diffuse/.6,0,1)
	local gray=clamp((256*u-.5)/255,0,1)
	return max(0,1-1.7320508075688772*(1-gray))
end
-- Level 8. Ambient trilight, 1.3 white key, dielectric metal workflow.
-- With roughness one, the material's dielectric specular is very small.
-- Factoring the result into two passes gives
--    diffuse * (1 - .66 * ramp) + gradient * ramp.
-- Store the weight in alpha and divide the second colour by .66.
function Model.funnel(nl,nv,lv,normalY)
	local diff=Model.diffuse(nl,nv,lv,1)
	local ramp=Model.linear(diff)
	local y2=normalY*normalY
	local sky=if normalY>0 then y2 else 0
	local ground=if normalY<0 then y2 else 0
	local r=.32352942+.12474662*sky+.22794118*ground
	local g=.7151701-.7151701*sky+.2848299*ground
	local b=1-.1484787*ground
	local key=diff*1.3
	return .77908365*(key+.715*r),.77908365*(key+.715*g),
		.77908365*(key+.715*b),ramp*.66
end
-- The same core expression is present in the ps_3_0 and ps_4_0
-- directional variants of sharedassets1:35. Keep the authored response
-- separate from the single neutral light available in a ViewportFrame.
local Vector=if game then Vector3 else require("@lune/roblox").Vector3
local V,white=Vector.new,Vector.one
local abs,min,floor=math.abs,math.min,math.floor
-- Present prelit vertex colours without a second highlight from the
-- ViewportFrame. Aim its shared normal away from the half vector.
function Model.neutral(view,dir,sun)
	local a,b=view.Ambient,view.LightColor
	local h=clamp((1-a.G*a.G)/max(.0001,b.G*b.G),0,1)
	local side=dir-sun*dir:Dot(sun)
	if side.Magnitude<.0001 then
		side=sun:Cross(if abs(sun.Y)<.9 then Vector.yAxis else Vector.xAxis)
	end
	local normal=sun*h-side.Unit*math.sqrt(max(0,1-h*h))
	local reciprocal=V(1/math.sqrt(a.R*a.R+b.R*b.R*h),1/math.sqrt(a.G*a.G+b.G*b.G*h),1/math.sqrt(a.B*a.B+b.B*b.B*h))
	return normal,reciprocal
end
local function vec(a) return V(a[1],a[2],a[3]) end
function Model.material(row)
	local g,m=row[1],row[2]
	local a=vec(row[4])
	local rough=1-g
	local diffuse=.77908365*(1-m)
	local spec=white*(.22091635*(1-m))+a*m
	local power=(10/(math.log(.968*g+.03)/math.log(2)))^2
	return {g=g,metal=m,rough=rough,k=.5*rough*rough,power=power,
		scale=(1+power)/(8*math.pi*math.pi),rim=row[3],diffuse=a*diffuse,spec=spec,
		edge=white*min(1,1+g-diffuse)-spec,fresnel=white-spec,effect=row[9],
		lo=vec(row[6]),slope=vec(row[5])-vec(row[6]),layer=row[7],emission=vec(row[8])}
end
function Model.environment(record,data)
	local env={materials={},width=record.width,lights={}}
	for name,row in record.materials do env.materials[name]=Model.material(row) end
	for level,row in record.levels do
		local cube
		if row[1]>=0 then
			local n=record.width^2*18*record.count
			cube=buffer.create(n)
			buffer.copy(cube,0,data,row[1],n)
		end
		env.lights[tonumber(level)]={cube=cube,width=record.width,key=vec(row[2]),
			a=vec(row[3]),b=vec(row[4]),c=vec(row[5])}
	end
	return env
end
local byte=buffer.readu8
local function pixel(data,n)
	return V(byte(data,n),byte(data,n+1),byte(data,n+2))
end
-- Hot layers only. Four bilinear neighbours need twelve byte reads
-- and four new vectors per sample if fetched straight from the pack.
function Model.warm(light,layer)
	if not light.cube then return end
	if not light.texels then light.texels={} end
	if light.texels[layer] then return end
	local count=6*light.width^2
	local values=table.create(count)
	local offset=count*layer
	for i=1,count do values[i]=pixel(light.cube,(offset+i-1)*3) end
	light.texels[layer]=values
end
function Model.reflect(light,layer,dir)
	-- D3D cube faces +X, -X, +Y, -Y, +Z, -Z in Unity coordinates.
	-- The exported PNG row order starts at the negative V edge.
	local x,y,z=dir.X,dir.Y,-dir.Z
	local ax,ay,az=abs(x),abs(y),abs(z)
	local face,u,v
	if ax>=ay and ax>=az then
		face,u,v=if x>0 then 0 else 1,-z/x,y/ax
	elseif ay>=az then
		face,u,v=if y>0 then 2 else 3,x/ay,-z/y
	else
		face,u,v=if z>0 then 4 else 5,x/z,y/az
	end
	local w,data=light.width,light.cube
	u=clamp(.5*w*(1+u)-.5,0,w-1)
	v=clamp(.5*w*(1+v)-.5,0,w-1)
	local i,j=floor(u),floor(v)
	local pixels=light.texels and light.texels[layer]
	local a,b,c,d
	if pixels then
		local left=(face*w+j)*w+i+1
		local right=if i<w-1 then left+1 else left
		local down=if j<w-1 then w else 0
		a,b,c,d=pixels[left],pixels[right],pixels[left+down],pixels[right+down]
	else
		local left=3*(((layer*6+face)*w+j)*w+i)
		local right=if i<w-1 then left+3 else left
		local down=if j<w-1 then 3*w else 0
		a,b,c,d=pixel(data,left),pixel(data,right),pixel(data,left+down),pixel(data,right+down)
	end
	-- Sharp probes have long rows of identical texels. Only interpolate
	-- vertically if both horizontal pairs agree exactly.
	if a==b and c==d then return a:Lerp(c,v-j)*(1/255) end
	return a:Lerp(b,u-i):Lerp(c:Lerp(d,u-i),v-j)*(1/255)
end
-- Evaluate sky, direct, Fresnel, gradient and signed rim for a single
-- point. N, light direction and surface-to-eye vector are unit length.
local function standard(light,m,n,eye,pass,d,nv,nl,lv,albedo,geometric)
	local ambient=if geometric then light.a+light.b*n.Y+light.c*(geometric.Y^2)
		else light.a+(light.b+light.c*n.Y)*n.Y
	local rgb=(if albedo then m.diffuse*albedo else m.diffuse)*(ambient+light.key*d)+m.emission
	if light.cube then
		local sky=Model.reflect(light,m.layer,n*(2*nv)-eye)
		rgb+=sky*(m.spec+m.edge*fifth(1-nv))
	end
	if nl>0 and pass>0 then
		local nh=clamp((nv+nl)/math.sqrt(max(.001,2+2*lv)),0,1)
		-- With a mirror finish, exponent > 10^7 and a dot below
		-- .9999, the specular weight underflows even in float64.
		if m.power>1e7 and nh<.9999 then return rgb end
		local k=m.k
		local spec=nl*m.scale*nh^m.power/((nl*(1-k)+k)*(nv*(1-k)+k)+.0001)
		local fresnel=fifth(1-math.sqrt(.5+.5*lv))
		-- The figure has a chromatic albedo and no reflection probe.
		-- Its metallic lobe inherits the texture before Fresnel.
		local base=if m.textured and albedo then white*(.22091635*(1-m.metal))+albedo*m.metal else m.spec
		rgb+=light.key*(base+(white-base)*fresnel)*(pass*spec)
	end
	return rgb
end
function Model.standard(light,m,n,eye,sun,pass,albedo,geometric)
	local nv=max(0,n:Dot(eye))
	local nl=max(0,n:Dot(sun))
	local lv=clamp(eye:Dot(sun),-1,1)
	return standard(light,m,n,eye,pass,Model.diffuse(nl,nv,lv,m.rough)*pass,nv,nl,lv,albedo,geometric)
end
-- Standard/Cool with _NORMALMAP. The mapped normal feeds Standard.
-- The secondary normal uses the geometric normal plus one tenth of
-- the mapped one, including in the transparent glass pass.
function Model.mapped(light,m,geometric,n,coat,eye,sun,y,pass,albedo)
	local nv=max(0,n:Dot(eye))
	local nl=max(0,n:Dot(sun))
	local lv=clamp(eye:Dot(sun),-1,1)
	local d=Model.diffuse(nl,nv,lv,m.rough)*pass
	local diff=Model.diffuse(max(0,coat:Dot(sun)),nv,lv,m.rough)*pass
	local amount=if m.ramp==1 then Model.stepped(diff) else Model.linear(diff)
	local rgb=standard(light,m,n,eye,pass,d,nv,nl,lv,albedo,geometric)*(1-amount*m.effect)
	if amount>0 then rgb+=(m.lo+m.slope*y)*amount end
	local edge=coat:Dot(eye)
	if edge<.3 then rgb+=white*(m.rim*Model.rim(edge)) end
	return rgb
end

-- The scenery uses a stepped 32-texel ramp. White samples replace
-- _CoolEffect of the lit surface and add the clip-space gradient.
function Model.stepped(d)
	-- sharedassets1:17 uses Point filtering. The first 21 texels are white.
	return if d<.6*21/32 then 1 else 0
end
function Model.decor(light,m,n,eye,sun,y,pass)
	local nv=max(0,n:Dot(eye))
	local nl=max(0,n:Dot(sun))
	local lv=clamp(eye:Dot(sun),-1,1)
	local d=Model.diffuse(nl,nv,lv,m.rough)*pass
	local w=Model.stepped(d)
	local mix=1-w*m.effect
	local rgb=if mix>0 then standard(light,m,n,eye,pass,d,nv,nl,lv)*mix else white*0
	if w>0 then rgb+=(m.lo+m.slope*y)*w end
	if nv<.3 then rgb+=white*(m.rim*Model.rim(nv)) end
	return rgb
end
-- The skin has a half-strength cool effect. The authored occlusion
-- map affects the Standard coat, not the gradient or white rim.
function Model.bone(light,m,n,eye,sun,y,pass,grain)
	local nv=max(0,n:Dot(eye))
	local nl=max(0,n:Dot(sun))
	local lv=clamp(eye:Dot(sun),-1,1)
	local d=Model.diffuse(nl,nv,lv,m.rough)*pass
	local w=Model.stepped(d)
	local rgb=standard(light,m,n,eye,pass,d,nv,nl,lv)*(grain*(1-w*m.effect))
	if w>0 then rgb+=m.lo+m.slope*y end
	if nv<.3 then rgb+=white*(m.rim*Model.rim(nv)) end
	return rgb
end
-- Tokens.cs records the visible child renderer separately from the pickup
-- root. Only heart receives scene shadows. All three children cast shadows.
function Model.tokenPass(kind,visibility)
	return if kind==5 then visibility or 1 else 1
end
function Model.metal(light,m,n,eye,sun,y,pass)
	local nv=max(0,n:Dot(eye))
	local nl=max(0,n:Dot(sun))
	local lv=clamp(eye:Dot(sun),-1,1)
	local d=Model.diffuse(nl,nv,lv,m.rough)*pass
	local w=Model.linear(d)
	local ramp=m.lo+m.slope*y
	local edge=m.rim*Model.rim(nv)
	if w>=1 then return ramp+white*edge end
	local rgb=standard(light,m,n,eye,pass,d,nv,nl,lv)
	return rgb:Lerp(ramp,w)+white*edge
end
return Model
