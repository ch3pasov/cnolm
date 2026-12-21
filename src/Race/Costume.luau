-- Standard/Cool's character pass. The original UVs, tangent-space
-- detail, albedo and skin indices are sampled in the offline mesh pack.
-- Only a lighting sample is shared. Skinning still uses every weight.
local api=if game then nil else require("@lune/roblox")
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local V=(Vector3 or api.Vector3).new
local V2=(Vector2 or api.Vector2).new
local Device=if game then require(script.Parent.DeviceShadow) else require("./DeviceShadow")
local one=V(1,1,1)
local zero=V()
local max,clamp=math.max,math.clamp
local rgb=buffer.readu8
local Costume={}
local projection=.5/math.tan(math.rad(25))
local function normal(raw,i)
	local x,y=buffer.readi8(raw,i)/127,buffer.readi8(raw,i+1)/127
	local z=1-math.abs(x)-math.abs(y)
	if z<0 then
		x,y=(1-math.abs(y))*(if x<0 then -1 else 1),(1-math.abs(x))*(if y<0 then -1 else 1)
	end
	return V(x,y,z).Unit
end

function Costume.decode(raw,d,index,materials)
	assert(index>=1 and index<=d.patch[2])
	local off=d.patch[1]+2*d.nv+(index-1)*15
	local center,step=d.center,d.step
	local read=buffer.readi16
	local point=V(center[1]+read(raw,off)*step[1],center[2]+read(raw,off+2)*step[2],center[3]+read(raw,off+4)*step[3])
	local geom,mapped=normal(raw,off+6),normal(raw,off+8)
	return {joint=1+rgb(raw,off+13),point=point,geom=geom,detail=mapped,coat=(geom+.1*mapped).Unit,
		material=materials[rgb(raw,off+14)],base=V(rgb(raw,off+10),rgb(raw,off+11),rgb(raw,off+12))/255}
end

-- The colour ramp is added *after* sampling the albedo. Multiplying
-- it into the atlas would turn the shaded sides of black clothes black.
local function shade(pass,item,eye,p,n,coat,geom)
	local delta=eye.Position-p
	local view=if delta.Magnitude>.0001 then delta.Unit else -eye.LookVector
	local height=clamp(.5-projection*eye.UpVector:Dot(delta)/max(.05,-eye.LookVector:Dot(delta)),0,1)
	local sun=pass.localSun
	local m=item.material
	local nv=clamp(n:Dot(view),0,1)
	local nl=clamp(coat:Dot(sun),0,1)
	local lv=clamp(view:Dot(sun),-1,1)
	local visible=item.visibleSun or 1
	if pass.depth and visible>0 then visible*=pass:visibility(p) end
	local ramp=if m.ramp==0 then 1 else Light.stepped(Light.diffuse(nl,nv,lv,m.rough)*visible)
	local lit=if ramp>0 then m.lo+m.slope*height else zero
	local mix=1-m.effect*ramp
	if mix>.0001 then
		lit+=Light.standard(pass.light,m,pass.basis:VectorToWorldSpace(n),pass.basis:VectorToWorldSpace(view),
			pass.sun,visible,item.base)*mix
	end
	if pass.fill then lit+=pass:fill(p,view,item,n) end
	local edge=coat:Dot(view)
	if edge<.3 then lit+=one*(m.rim*Light.rim(edge)) end
	if pass.channels then return V(pass.channels(lit.X,lit.Y,lit.Z,pass.signalQ)) end
	local k=pass.ambient+pass.lamp*max(0,geom:Dot(sun))
	return V(clamp(lit.X/math.sqrt(k.X),0,1),clamp(lit.Y/math.sqrt(k.Y),0,1),clamp(lit.Z/math.sqrt(k.Z),0,1))
end

local function skin(frames,item)
	local p,n,g=zero,zero,zero
	local links=item.links
	if links then
		for j=1,#links,2 do
			local f,w=frames[links[j]],links[j+1]
			p+=(f*item.point)*w
			g+=f:VectorToWorldSpace(item.geom)*w
			n+=f:VectorToWorldSpace(item.detail)*w
		end
		n,g=n.Unit,g.Unit
	else
		local f=frames[item.joint]
		p=f*item.point
		n=f:VectorToWorldSpace(item.detail)
		g=f:VectorToWorldSpace(item.geom)
	end
	return p,n,g
end

function Costume.shade(pass,item,frame,eye,frames)
	if item.links then
		local p,n,g=skin(frames,item)
		return shade(pass,item,eye,p,n,(g+.1*n).Unit,g)
	end
	return shade(pass,item,eye,frame*item.point,frame:VectorToWorldSpace(item.detail),
		frame:VectorToWorldSpace(item.coat),frame:VectorToWorldSpace(item.geom))
end

-- MenuArm's rig uses 18x presentation coordinates. Illuminate the same
-- vertex at its actual world position before the stencil depth change.
function Costume.handVertex(pass,frames,item,eye,shadow)
	local p,n,g=skin(frames,item)
	if shadow then item.visibleSun=Device.visibility(shadow,p) end
	return shade(pass,item,eye,eye*(p/pass.scale),eye:VectorToWorldSpace(n),
		eye:VectorToWorldSpace((g+.1*n).Unit),eye:VectorToWorldSpace(g)),p
end
local function weights(raw,d,i,item)
	local base=d.patch[1]-6*d.nf-8*d.nv+(i-1)*8
	if rgb(raw,base+4)~=255 then
		local links={}
		for j=0,3 do
			local w=rgb(raw,base+4+j)
			if w>0 then
				table.insert(links,rgb(raw,base+j)+1)
				table.insert(links,w/255)
			end
		end
		item.links=links
	end
	return item
end

function Costume.wristSample(raw,d,i,materials)
	return weights(raw,d,i,Costume.decode(raw,d,i,materials))
end

function Costume.vertexSample(raw,d,i,materials)
	local off=d.detail+(i-1)*6
	local vo=d.at+(i-1)*6
	local center,step=d.center,d.step
	local read=buffer.readi16
	local geom=normal(raw,d.at+6*d.nv+(i-1)*2)
	local mapped=normal(raw,off)
	local item={joint=1+rgb(raw,d.patch[1]-6*d.nf-8*d.nv+(i-1)*8),
		point=V(center[1]+read(raw,vo)*step[1],center[2]+read(raw,vo+2)*step[2],center[3]+read(raw,vo+4)*step[3]),
		geom=geom,detail=mapped,coat=(geom+.1*mapped).Unit,material=materials[rgb(raw,off+5)],
		base=V(rgb(raw,off+2),rgb(raw,off+3),rgb(raw,off+4))/255}
	return weights(raw,d,i,item)
end

local bands=4
-- Geometry is shared by both viewers and survives level changes. Put
-- one triangle's three lighting values into a 2x2 texel tile, sampled
-- at texel centres. The fourth texel extends the hypotenuse. Updating a
-- small image leaves the mesh pool available for live road geometry.
local width=256
local function height(d)
	return math.ceil(d.nf/(width/2))*2
end
local function tile(i)
	local offset=(i-1)*2
	return offset%width,math.floor(offset/width)*2
end
function Costume.uv(mesh,d,i)
	local x,y=tile(i)
	local h=height(d)
	return {mesh:AddUV(V2((x+.5)/width,(y+.5)/h)),mesh:AddUV(V2((x+1.5)/width,(y+.5)/h)),
		mesh:AddUV(V2((x+.5)/width,(y+1.5)/h))}
end

function Costume.bind(pass,media,part)
	if part.tones then return pass.palette:bind(part,media) end
	local rig=pass.clothes[part.key]
	if not rig then
		local groups={}
		for i=1,bands do groups[i]={} end
		rig={groups=groups,at=1,frames={},panels={},seen={},changes={}}
		pass.clothes[part.key]=rig
	end
	local d,raw=part.descriptor,part.raw
	local h=height(d)
	local image=media:load((pass.prefix or "").."Tiles/"..part.key.."/"..d.at,width,h)
	local pixels=buffer.create(width*h*4)
	local panel={image=image,size=V2(width,h),bytes=pixels}
	table.insert(rig.panels,panel)
	local lookup=table.create(d.patch[2])
	for i=1,d.patch[2] do
		local group=rig.groups[i%bands+1]
		local item=if d.skin then Costume.wristSample(raw,d,i,pass.hand)
			else Costume.decode(raw,d,i,pass.costume)
		item.panel,item.offsets=panel,{}
		lookup[i]=item
		group[#group+1]=item
	end
	local short=buffer.readu16
	if d.skin then
		assert(d.nv==d.patch[2])
		if d.tag=="device" then
			rig.bezel=lookup
		else
			local triangles=table.create(d.nf*3)
			local start=d.patch[1]-6*d.nf
			for i=1,d.nf*3 do triangles[i]=1+short(raw,start+2*i-2) end
			local caster={items=lookup,triangles=triangles}
			rig[string.lower(d.tag)]=caster
			if not rig.shadow then rig.shadow=Device.new() end
			table.insert(rig.shadow.parts,caster)
		end
	end
	local fine
	if d.detail and pass.lane then
		if not rig.close then
			rig.close=table.create(bands)
			for i=1,bands do rig.close[i]={} end
		end
		fine=table.create(d.nv)
		for i=1,d.nv do
			local item=Costume.vertexSample(raw,d,i,pass.costume)
			item.panel,item.offsets=panel,{}
			fine[i]=item
			table.insert(rig.close[i%bands+1],item)
		end
	end
	local alpha
	if d.strands then
		-- Standard/Cool ALPHAPREMULTIPLY_ON modulates diffuse by
		-- coverage. Reflections and the coloured rim survive it.
		alpha=table.create(d.nv)
		local sums,counts={},{}
		for i=1,d.nv do
			local a=rgb(raw,d.strands+i-1)/255
			local opacity=1-.77908365*(1-a)
			alpha[i]=math.round(255*opacity)
			if fine then
				fine[i].base*=a
				fine[i].opacity=opacity
			end
			local key=short(raw,part.patch+2*(i-1))
			sums[key]=(sums[key] or 0)+a
			counts[key]=(counts[key] or 0)+1
		end
		for i,item in lookup do
			local a=sums[i]/counts[i]
			item.base*=a
			item.opacity=1-.77908365*(1-a)
		end
	elseif d.tag=="Hair" then
		local mask=media:buffer("Strands"..part.key:sub(-1))
		alpha=table.create(d.nv)
		local uv=d.at+8*d.nv
		for i=1,d.nv do
			local x=clamp(math.floor((d.low[1]+short(raw,uv)*d.stepTex[1])*256),0,255)
			local y=clamp(math.floor((d.low[2]+short(raw,uv+2)*d.stepTex[2])*256),0,255)
			alpha[i]=rgb(mask,(y*256+x)*4+3)
			uv+=4
		end
	end
	local function link(vertex,offset)
		local list=lookup[short(raw,part.patch+2*vertex)].offsets
		list[#list+1]=offset
		if fine then table.insert(fine[vertex+1].offsets,offset) end
		buffer.writeu8(pixels,offset+3,if alpha then alpha[vertex+1] else 255)
	end
	local at=part.patch-6*d.nf
	for i=1,d.nf do
		local x,y=tile(i)
		local p=(x+width*y)*4
		local b=short(raw,at+2)
		link(short(raw,at),p)
		link(b,p+4)
		link(short(raw,at+4),p+width*4)
		link(b,p+width*4+4)
		at+=6
	end
	return image
end

local function recolor(sample,c)
	local panel=sample.panel
	local data=panel.bytes
	-- Roblox accepts straight RGBA for this tile. Undo only the final
	-- blend operation, after the source diffuse and specular passes.
	if sample.opacity then
		local k=sample.opacity
		c=V(math.min(1,c.X/k),math.min(1,c.Y/k),math.min(1,c.Z/k))
	end
	local n=math.round(255*c.X)+256*math.round(255*c.Y)+65536*math.round(255*c.Z)
	for _,offset in sample.offsets do
		buffer.writeu32(data,offset,n+rgb(data,offset+3)*16777216)
	end
	panel.dirty=true
end

local function flush(outfit)
	for _,panel in outfit.panels do
		if not panel.dirty then continue end
		panel.image:WritePixelsBuffer(V2(),panel.size,panel.bytes)
		panel.dirty=false
	end
end

function Costume.hand(pass,poses,eye)
	local skin=pass.clothes.Hand
	if not skin then return end
	-- Only the lighting is reused, for the same pose with millimetre
	-- camera drift. Geometry and scrolling stay on the presentation clock.
	local old=skin.eye
	local same=old and (old.Position-eye.Position).Magnitude<.003
		and old.LookVector:Dot(eye.LookVector)>.999997 and old.UpVector:Dot(eye.UpVector)>.999997
	if same then
		for i,frame in poses do
			if skin.frames[i]~=frame then same=false break end
		end
		if same then return end
	end
	skin.eye=eye
	skin.revision=(skin.revision or 0)+1
	for i,frame in poses do skin.frames[i]=frame end
	local shadow=skin.shadow
	if shadow then
		for _,mesh in shadow.parts do
			local masked=mesh.clipped
			for _,sample in mesh.items do
				local c,p=Costume.handVertex(pass,poses,sample,eye)
				sample.live=p
				if not sample.last or (c-sample.last).Magnitude>.004 then
					if not masked then recolor(sample,c) end
					sample.last=c
				end
			end
		end
		Device.draw(shadow,poses[pass.glass],eye:VectorToObjectSpace(pass.sun))
	end
	if skin.bezel then
		for _,sample in skin.bezel do
			local c=Costume.handVertex(pass,poses,sample,eye,shadow)
			if not sample.last or (c-sample.last).Magnitude>.004 then
				recolor(sample,c)
				sample.last=c
			end
		end
	end
	flush(skin)
end

-- Compare each bone to its last shaded transform, not to the previous
-- tick. A slow drift therefore accumulates and invalidates the cache.
local function changedBones(outfit,index,eye,all,frames)
	local last=outfit.seen[index]
	if not last then last={} outfit.seen[index]=last end
	local old=last.eye
	local moved=all or not old or (old.Position-eye.Position).Magnitude>.006
		or old.LookVector:Dot(eye.LookVector)<.999994 or old.UpVector:Dot(eye.UpVector)<.999994
	if moved then last.eye=eye end
	local changes=outfit.changes
	local active=false
	for i,x in frames do
		local b=last[i]
		local dirty=moved or not b or (x.Position-b.Position).Magnitude>.006
			or x.LookVector:Dot(b.LookVector)<.999989 or x.UpVector:Dot(b.UpVector)<.999989
		changes[i]=dirty
		if dirty then last[i]=x active=true end
	end
	return if active then changes else nil
end
local function influenced(v,changes)
	if changes[v.joint] then return true end
	local links=v.links
	if links then
		for j=3,#links,2 do if changes[links[j]] then return true end end
	end
	return false
end

function Costume.update(pass,eye,force)
	for _,outfit in pass.clothes do
		local actor=outfit.rig
		if not actor or not actor.model.Parent or not actor.at then outfit.started=false continue end
		local use=outfit.groups
		if outfit.close then
			local h=eye:PointToObjectSpace(actor.at*V(0,1.72,0))
			-- The phone aperture spans 0.36 times its depth. Keep a
			-- further margin for shoulders and both edges of a swipe.
			local depth=max(0,-h.Z)
			if h.Z>1.25 or math.abs(h.X)>1.28+depth*(pass.width or 1) then
				outfit.started=false
				continue
			end
			if h.Z<-.05 and depth<3.3 and math.abs(h.X)<.34+.21*depth and math.abs(h.Y)<.75+.43*depth then
				use=outfit.close
			end
		end
		local changed=use~=outfit.using
		local all=force or not outfit.started or changed
		outfit.using=use
		local frames=outfit.frames
		for i,pose in actor.poses do frames[i]=actor.at*pose end
		for i,list in use do
			if not all and i~=outfit.at then continue end
			local changes=if outfit.close then changedBones(outfit,i,eye,all,frames) else nil
			if outfit.close and not changes then continue end
			for _,sample in list do
				if changes and not all and not influenced(sample,changes) then continue end
				local c=Costume.shade(pass,sample,frames[sample.joint],eye,frames)
				if changed or not sample.last or (c-sample.last).Magnitude>.006 then
					recolor(sample,c)
					sample.last=c
				end
			end
		end
		flush(outfit)
		outfit.started=true
		outfit.at=outfit.at%bands+1
	end
end
return Costume
