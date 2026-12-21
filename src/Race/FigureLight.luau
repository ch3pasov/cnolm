-- The same skin palette drives the renderer, the animated shadow mask,
-- Standard/Cool and the live gaze. Geometry is shared by both viewers.
-- The spotlight is fixed, the view direction and ramp height are not.
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local R=if not game then require("@lune/roblox") else nil
local C,V=(if game then CFrame else R.CFrame).new,(if game then Vector3 else R.Vector3).new
local color=(if game then Color3 else R.Color3).new
local clamp,max=math.clamp,math.max
local read,f=buffer.readu8,buffer.readf32
local Figure={}
local black=color(0,0,0)
local function vec(b,i) return V(f(b,i),f(b,i+4),f(b,i+8)) end
local function normal(b,i)
	local s=buffer.readi8
	return V(s(b,i),s(b,i+1),s(b,i+2)).Unit
end
local function matrix(j)
	return C(j[2],j[3],-j[4],-j[5],-j[6],j[7],j[8])
end
function Figure.materials(data,ambient)
	local skin=Light.material(data.testboss_Body_diffuse)
	skin.textured,skin.ramp=true,1
	local env=Light.environment({materials={},levels={["8"]=data.light}})
	local a=ambient[1]
	return {skin=skin,gold=Light.material(data.Gold),sky=env.lights[8],
		gain=V(1/a[1],1/a[2],1/a[3])}
end

-- FixedSize may reorder every attribute ID. The builder puts the two
-- low bytes of the original vertex index in the initial colour.
local function palette(mesh)
	local ids={}
	for _,id in mesh:GetColors() do
		local c=mesh:GetColor(id)
		local k=math.round(c.R*255)+math.round(c.G*255)*256
		assert(not ids[k],"Repeated figure pigment")
		ids[k]=id
	end
	return ids
end

local function unpackSkin(data,at,bases,p,n,m)
	local flag=read(data,at)
	local count=bit32.band(flag,127)
	local links=if count>1 then table.create(count) else nil
	local first
	at+=1
	for j=1,count do
		local key,weight=read(data,at),f(data,at+1)
		local bind=bases[key]
		local r=bind.cf
		at+=5
		local localPoint
		if flag>128 then localPoint=vec(data,at) at+=12 else localPoint=r*p end
		local w=if count==1 then 1 else weight*bind.scale
		local v={k=key,p=localPoint,n=r:VectorToWorldSpace(n)*w,m=r:VectorToWorldSpace(m)*w,w=weight}
		if links then links[j]=v end
		if j==1 then first=v end
	end
	return first,links,at
end

function Figure.bind(part,mesh,desc,data,base,env)
	local info,skin=desc.figure,desc.skin
	local ring=not skin
	local pitch,ticks=info.pitch,info.frames
	local bits=buffer.create(pitch*ticks)
	buffer.copy(bits,0,data,base+info.shadow,buffer.len(bits))
	local ids=palette(mesh)
	local batches={}
	local count=if ring then 1 else 4
	for i=1,count do batches[i]={ids={},vertices={},colors={}} end
	local at=skin and skin.start
	local bases={}
	if skin then
		for _,j in skin.joints do
			bases[j[1]]={cf=matrix(j),scale=skin.scales[tostring(j[1])]}
		end
	end
	for i=1,desc.nv do
		local p=vec(data,desc.offset+20*(i-1))
		local v,links
		if skin then
			local a=base+info.pigment+(i-1)*9
			local pigment=V(read(data,a),read(data,a+1),read(data,a+2))*(1/255)
			v,links,at=unpackSkin(data,at,bases,p,normal(data,a+3),normal(data,a+6))
			v={bone=v,links=links,pigment=pigment}
		else v={p=p+part.Position,n=normal(data,desc.normals+(i-1)*3)} end
		if not ids[i] then continue end
		v.index=i
		v.byte=math.floor((i-1)/8)
		v.mask=bit32.lshift(1,(i-1)%8)
		local batch=batches[1+(i-1)%count]
		local j=#batch.ids+1
		batch.ids[j],batch.vertices[j]=ids[i],v
	end
	assert(not skin or at==skin.stop,"Baroness pigment weights")
	return {mesh=mesh,batches=batches,ring=ring,pitch=pitch,ticks=ticks,mask=bits,
		material=if ring then env.gold else env.skin,light=env.sky,
		gain=if ring then env.gain else env.gain*(1/.92)}
end

local function posed(v,pose)
	local b=v.bone
	local tr=pose[b.k]
	local p,n,m=tr*b.p,tr:VectorToWorldSpace(b.n),tr:VectorToWorldSpace(b.m)
	local links=v.links
	if links then
		p*=b.w
		for j=2,#links do
			local w=links[j]
			local t=pose[w.k]
			p+=(t*w.p)*w.w
			n+=t:VectorToWorldSpace(w.n)
			m+=t:VectorToWorldSpace(w.m)
		end
		n,m=n.Unit,m.Unit
	end
	return p,n,m
end
Figure.posed=posed

local function paint(s,batch,dancer,cam,sun)
	local cf=cam.CFrame
	local from,axis,up=cf.Position,cf.LookVector,cf.UpVector
	local slope=.5/math.tan(math.rad(cam.FieldOfView)*.5)
	local pose,turn=dancer.pose,dancer.chest
	local ring,gain,light,m=s.ring,s.gain,s.light,s.material
	local mask,start=s.mask,(dancer.tick%s.ticks)*s.pitch
	local colors=batch.colors
	for i,v in batch.vertices do
		local p,n,mapped
		if ring then
			p,n=turn*v.p,turn:VectorToWorldSpace(v.n)
		else
			p,n,mapped=posed(v,pose)
		end
		local q=p-from
		local z=q:Dot(axis)
		if not ring and (q:Dot(n)>0 or z< -10) then
			colors[i]=black
			continue
		end
		local eye=if q:Dot(q)>1e-10 then -q.Unit else -axis
		local h=clamp(.5+q:Dot(up)*slope/max(.01,z),0,1)
		local pass=if z<300 and bit32.band(read(mask,start+v.byte),v.mask)~=0 then 0 else 1
		local rgb
		if ring then
			rgb=Light.decor(light,m,n,eye,sun,h,pass)
		else
			local coat=(n+mapped*.1).Unit
			rgb=Light.mapped(light,m,n,mapped,coat,eye,sun,h,pass,v.pigment)
		end
		rgb*=gain
		colors[i]=color(clamp(rgb.X,0,1),clamp(rgb.Y,0,1),clamp(rgb.Z,0,1))
	end
	s.mesh:BatchSetValues(batch.ids,colors)
end

function Figure.shade(lights,dancer,cam,sun,force,pipeOnly)
	local range=(dancer.pose[17].Position-cam.CFrame.Position).Magnitude
	for _,s in lights do
		if pipeOnly and not s.ring then continue end
		if not force and s.last==dancer and s.tick==dancer.tick then continue end
		if force or s.last~=dancer then
			for _,batch in s.batches do paint(s,batch,dancer,cam,sun) end
			s.batch=0
			s.painted=dancer.tick
		else
			local step=if range<175 then 1 elseif range<400 then 2 else 4
			if dancer.tick-s.painted>=step or dancer.tick<s.painted then
				s.batch=s.batch%#s.batches+1
				s.painted=dancer.tick
				paint(s,s.batches[s.batch],dancer,cam,sun)
			end
		end
		s.tick=dancer.tick
		s.last=dancer
	end
end
return Figure
