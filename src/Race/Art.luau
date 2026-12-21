local Road=if game then require(script.Parent.Road) else require("./Road")
local lib=if not game then require("@lune/roblox") else nil
local Vector3,CFrame,Color3=Vector3 or lib.Vector3,CFrame or lib.CFrame,Color3 or lib.Color3
local Instance,Enum=Instance or lib.Instance,Enum or lib.Enum
local Art={}
local PartRoad=if game then require(script.Parent.PartRoad) else require('./PartRoad')
local Local=if game then require(script.Parent:WaitForChild("LocalMeshes")) else nil
local Splinters=if game then require(script.Parent.Splinters) else nil
function Art.prepare(road,count)
	road.views=count or 1
	-- The night cities and the last boss use the most editable memory.
	-- Keep the full geometry for both riders and light each from their
	-- own chase camera on both halves of the split screen.
	road.sharedFinish=road.views==2 and (road.level or 0)>=6
	road.finishes={}
	road.native=road.authored and Local and Local.prepare(road)
end
function Art.unload(returningToMenu)
	if Local then Local.unload(returningToMenu) end
end
function Art.refresh(road)
	if road.native then Local.refresh() end
end
local V,C,A=Vector3.new,CFrame.new,CFrame.Angles
local rgb=Color3.fromRGB
local ink,plum,rose,mint,ivory,gold=rgb(23,15,48),rgb(70,32,109),rgb(255,59,146),rgb(57,255,220),rgb(255,247,219),rgb(255,190,72)
local function model(parent,name)
	local m=Instance.new("Model")
	m.Name=name
	m.Parent=parent
	return m
end
local function block(m,cf,size,col,shape)
	local p=Instance.new("Part")
	p.Anchored=true
	p.CanCollide=false
	p.CanQuery=false
	p.CanTouch=false
	p.CastShadow=false
	p.Size=size
	p.CFrame=cf
	p.Material=Enum.Material.SmoothPlastic
	p.Color=col
	if shape then p.Shape=shape end
	p.Parent=m
	return p
end
local ball=Enum.PartType.Ball
local function bar(m,a,b,w,c,h)
	local back=(a-b).Unit
	local x=(if math.abs(back.Y)>.9999 then V(1,0,0) else V(0,1,0)):Cross(back).Unit
	return block(m,CFrame.fromMatrix((a+b)*.5,x,back:Cross(x),back),V(w,h or w,(a-b).Magnitude+.02),c)
end
local function triangle(m,a,b,c,col)
	local ab,ac,bc=b-a,c-a,c-b
	if ab:Dot(ab)>math.max(ac:Dot(ac),bc:Dot(bc)) then c,a=a,c
	elseif ac:Dot(ac)>bc:Dot(bc) then a,b=b,a end
	ab,ac,bc=b-a,c-a,c-b
	local r=ac:Cross(ab).Unit
	local u=bc:Cross(r).Unit
	local back=bc.Unit
	local h=math.abs(ab:Dot(u))
	local w=Enum.PartType.Wedge
	block(m,CFrame.fromMatrix((a+b)*.5,r,u,back),V(.065,h+.015,math.abs(ab:Dot(back))+.015),col,w)
	block(m,CFrame.fromMatrix((a+c)*.5,-r,u,-back),V(.065,h+.015,math.abs(ac:Dot(back))+.015),col,w)
end
local function ring(m,cf,r,width,color,n)
	for i=1,n do
		local a=i*2*math.pi/n
		block(m,cf*A(0,0,a)*C(0,r,0),V(2*r*math.tan(math.pi/n)+.02,width,width),color)
	end
end
local function heart(m,cf,k,col)
	block(m,cf*A(0,0,math.pi/4),V(.55,.55,.2)*k,col)
	for _,v in {-1,1} do block(m,cf*C(v*.185*k,.19*k,0),V(.54,.54,.245)*k,col,ball) end
end
local function roadBand(m,a,b,j,last)
	local profile=a.chunk.profile
	local n=math.min(4,#profile-1)
	local function point(f,i)
		local x=profile[1+math.round(math.abs(i)*(#profile-1)/n)][1]*f.scale*math.sign(i)
		return (Road.surface(f,x))
	end
	local colors={rgb(59,39,98),rgb(71,46,121),rgb(82,51,139),rgb(100,61,162)}
	local stripe=if a.chunk.id%2==0 then rose else mint
	for i=-n,n-1 do
		local p,q,r,s=point(a,i),point(a,i+1),point(b,i),point(b,i+1)
		local col=colors[math.floor(math.abs(i+.5))+1]
		if j%2==0 then col=col:Lerp(ink,.06) end
		triangle(m,p,r,q,col)
		triangle(m,q,r,s,col)
		if j%3==0 or last then bar(m,p,q,.032,if last then gold else rgb(141,99,193)) end
		if i~=0 and i~=-n then bar(m,p,r,.031,rgb(130,87,186)) end
	end
	for _,sign in {-1,1} do
		local p,q=point(a,n*sign),point(b,n*sign)
		bar(m,p-a.u*.3,q-b.u*.3,.36,ink,.65)
		bar(m,p,q,.21,stripe,.15)
		bar(m,p-a.u*.45,q-b.u*.45,.38,j%2==0 and rose or ivory,.12)
		if j%6==0 then
			bar(m,p,p+a.u*1.15,.12,ink)
			bar(m,p+a.u*.7,p+a.u*1.23,.15,stripe)
		end
	end
	if last or j==1 then
		local f=if last then b else a
		for i=-n,n-1 do bar(m,point(f,i),point(f,i+1),.14,if last then gold else mint) end
	end
	if last or (j%9==1) then
		local cf=Road.lookAt(a.p,a.p+a.f,a.u)
		local y=profile[1][2]*a.scale+.07
		for _,s in {-1,1} do
			bar(m,cf:PointToWorldSpace(V(s*.56,y+.05,.35)),cf:PointToWorldSpace(V(0,y,-.1)),.09,if last then gold else ivory)
		end
	end
end
local function column(m,p,r,color)
	local cf=C(p)
	block(m,cf*C(0,-125,0)*A(0,0,math.pi/2),V(250,r*1.6,r*1.6),color,Enum.PartType.Cylinder)
	for j=0,7 do
		local t=cf*A(0,j*math.pi/4,0)
		block(m,t*C(0,-46,r*.79),V(r*.12,91,r*.08),color:Lerp(ink,.25))
	end
	for i=0,2 do block(m,cf*C(0,-i*.45*r,0),V(2.6-i*.37,.38,2.6-i*.37)*r,color:Lerp(ivory,.35-i*.12)) end
end
local function scenery(m,f,rand,j)
	local side=(j%2==1 and -1 or 1)
	local center=f.p+f.r*(side*rand:NextNumber(30,72))
	local loc=V(center.X,f.p.Y+rand:NextNumber(-27,10),center.Z)
	local r=rand:NextNumber(1.3,3.8)
	local color=rgb(122,78,181):Lerp(rgb(249,137,178),rand:NextNumber(0,.8))
	column(m,loc,r,color)
	if j%3==1 then
		local cf=C(loc)*A(0,math.atan2(-f.f.X,-f.f.Z),.18*side)
		block(m,cf*C(0,3*r,0),V(.54,6,.54)*r,ink)
		block(m,cf*C(0,4*r,0),V(3,.6,.6)*r,ink)
		ring(m,cf*C(0,4*r,0),2.2*r,.14*r,gold,20)
	else
		local cf=C(loc)*A(.3,0,.5*side)
		for k=1,9 do
			local link=cf*C(0,k*3.4,0)*A(0,1.57*k,0)
			ring(m,link,2,.52,if k%2==1 then plum else ink,10)
		end
	end
end
local function gate(m,data)
	local cf,k=data.cf,data.size.X
	local col=rgb(42,19,75)
	-- A round opening in the face of each arch.
	for i=0,27 do
		local at=cf*C(0,3.9*k,0)*A(0,0,i*math.pi/14)
		local rad=math.min(14,9.2/math.max(.001,-math.cos(i*math.pi/14)))
		local a,b=2.93*k,rad*k
		local p,q=at*C(-.33*k,a,0),at*C(.33*k,a,0)
		local s,t=at*C(-.114*b,b,0),at*C(.114*b,b,0)
		triangle(m,p.Position,q.Position,s.Position,col)
		triangle(m,q.Position,t.Position,s.Position,col)
		block(m,at*C(0,3.15*k,0),V(.74,.4,4.4)*k,if i%2==0 then rose else gold)
	end
	ring(m,cf*C(0,3.9*k,0),13.95*k,.46*k,rose,36)
end
local function phone(m,cf)
	block(m,cf,V(5.67,11.79,.4),plum)
	block(m,cf*C(0,0,.21),V(5.5,11.6,.1),ivory)
	block(m,cf*C(0,0,.29),V(4.8,8.64,.08),rgb(168,235,255))
	block(m,cf*C(0,5.03,.35),V(1,.12,.08),ink)
	block(m,cf*C(0,-5.08,.36),V(.49,.49,.1),plum,ball)
	heart(m,cf*C(0,0,.41),3,rose)
end
-- Keep narrow passages usable without mesh creation. Slice only the
-- two reusable static silhouettes, from their actual collision vertices.
local profiles={}
local function profile(key)
	if profiles[key] then return profiles[key] end
	local data=if game then require(script.Parent.Geometry[key.."1"]) else require("./Geometry/"..key.."1")
	local faces,v=data.faces,data.vertices
	local cuts=if key=="Column" then {-147.5,-29,-27,-8,-6,-4,-2,0,41,43,44.6,45.73}
		else {-212.1,-3,-2,-1,0,1,2,3,4,5,6,7,8,9,10,11,12,14,15.7,16.4,19,22,24,26.8}
	local out={}
	for k=2,#cuts do
		local y=(cuts[k-1]+cuts[k])*.5
		local spans={}
		for i=1,#faces,3 do
			local lo,hi=math.huge,-math.huge
			for j=0,2 do
				local a,b=v[faces[i+j]],v[faces[i+(j+1)%3]]
				if (a[2]<=y)~=(b[2]<=y) then
					local x=a[1]+(b[1]-a[1])*(y-a[2])/(b[2]-a[2])
					lo,hi=math.min(lo,x),math.max(hi,x)
				end
			end
			if lo<hi then table.insert(spans,{lo,hi}) end
		end
		table.sort(spans,function(a,b) return a[1]<b[1] end)
		local x
		for _,s in spans do
			if not x or s[1]>x[2]+.02 then
				x={s[1],s[2],y,cuts[k]-cuts[k-1]}
				table.insert(out,x)
			else x[2]=math.max(x[2],s[2]) end
		end
	end
	profiles[key]=out
	return out
end
local function simpleStructure(m,h)
	local b=h.basis
	local function vec(i) return V(b[i],b[i+1],-b[i+2]) end
	local origin,x,y,z=vec(1),vec(4),vec(7),vec(10)
	local u,v=x.Unit,y.Unit
	local normal=u:Cross(v)
	local column=h.key=="Column"
	local tint=if column then rgb(80,67,144) else rgb(171,42,141)
	for _,row in profile(h.key) do
		local p=origin+x*((row[1]+row[2])*.5)+y*row[3]
		local size=V((row[2]-row[1])*x.Magnitude,row[4]*y.Magnitude+.01,z.Magnitude*(if column then 5.2 else 1.73))
		block(m,CFrame.fromMatrix(p,u,v,normal),size,tint)
	end
end

local function simpleMoving(group,road)
	if road.mill then
		local m=group(road:nearest(road.mill.cf.Position).s)
		m.Name="Windmill"
		for i,c in road.capsules do
			local width=c.radius*2
			if c.half.Magnitude>.01 then
				bar(m,c.center-c.half,c.center+c.half,width,if i%2==1 then gold else rose)
			else block(m,C(c.center),V(width,width,width),ink,ball) end
		end
	end
	if not road.heart then return end
	local data=if game then require(script.Parent.DancerData) else require("./DancerData")
	local function xyz(i) local a=data.aperture return V(a[i],a[i+1],-a[i+2]) end
	local centre,x,n=xyz(1),xyz(4).Unit,xyz(7).Unit
	local chest=group(0)
	chest.Name="Opening"
	local at=CFrame.fromMatrix(centre,x,n:Cross(x),n)
	ring(chest,at,6.14,1.52,gold,27)
	ring(chest,at*C(0,0,.84),6.13,.34,mint,27)
	local m=group(0)
	m.Name="Figure"
	for i,b in road.boxes do
		local col=if b.name:find("Head") then rgb(209,180,227) elseif i%4==0 then gold else plum
		block(m,b.cf,b.size,col).Name="Box"..i
	end
	local beyond=group(road.length)
	beyond.Name="Hearts"
	heart(beyond,C(road.heart.pos),road.heart.radius*1.65,rose)
end

-- Build once, page nearby groups into each player's independent ViewportFrame.
function Art.course(road)
	local groups={}
	local random=if game then Random.new(5480) else {NextNumber=function(_,a,b) return (a+b)*.5 end}
	local function group(s)
		local m=model(nil,"Road")
		table.insert(groups,{m=m,s=s})
		return m
	end
	if road.authored then
		local colors={rgb(192,138,123),rgb(192,138,123),rgb(97,210,225),rgb(117,198,136),rgb(192,138,123)}
		if road.native then
			for i,chunk in road.chunks do
				if not chunk.visible then continue end
				local m=group((chunk.entry.s+chunk.exit.s)/2)
				if road.level==8 and i==3 then m.Name="Beyond" end
				Local.place(m,"Road"..i,C())
			end
		else
			road.partRoad=PartRoad.layout(road)
		end
		if road.native and road.sky then
			for _,name in {"Architecture","Windmill","Hearts","BaronessBody","Prisms","MistRings"} do
				if Local.available(name) then
					local m=group(0)
					m.Name=name
					Local.place(m,name,C())
				end
			end
			if not road.heart then Local.place(group(road.length),"Goal_Iphone",road.goal) end
			return groups
		end
		if not road.native then
			simpleMoving(group,road)
			for _,h in road.hazards do
				if h.key=="Column" or h.key=="Wall" then simpleStructure(group(road:nearest(h.center).s),h) end
			end
			if road.heart then return groups end
		end
		local wall=rgb(171,42,141)
		for i,g in road.gates do
			local m=group(road:nearest(g.cf.Position).s)
			m.Name="Gate"..i
			if road.native then
				Local.place(m,"Gate",g.cf,g.size)
				for _,v in m:GetChildren() do v.Color=wall end
			else gate(m,g) end
		end
		for i,box in road.boxes do
			local m=group(road:nearest(box.cf.Position).s)
			if i>1 then m.Name="Gate"..(i-1) end
			block(m,box.cf,box.size,if i==1 then colors[1] else wall)
		end
		local m=group(road.length)
		if road.native then Local.place(m,"Goal_Iphone",road.goal) else phone(m,road.goal) end
		return groups
	end
	local sequence=0
	for _,chunk in ipairs(road.chunks) do
		local length=chunk.exit.s-chunk.entry.s
		local steps=math.ceil(length/4.35)
		local a=chunk.entry
		local m
		for j=1,steps do
			if (j-1)%8==0 then
				sequence+=1
				m=group(a.s+15)
				scenery(m,a,random,sequence)
			end
			local b=if j==steps then chunk.exit else road:at(chunk.entry.s+length*j/steps)
			roadBand(m,a,b,j,j==steps)
			a=b
		end
	end
	for _,g in road.gates do gate(group(road:nearest(g.cf.Position).s),g) end
	for _,box in road.boxes do block(group(road:nearest(box.cf.Position).s),box.cf,box.size,plum) end
	phone(group(road.length),road.goal)
	return groups
end
function Art.scenery(parent,viewer)
	if Local.available("Scenery") then return Local.place(parent,"Scenery",C(),nil,nil,viewer) end
end
function Art.clouds(parent)
	if Local.available("Weather") then Local.place(parent,"Weather",C()) end
end
local names={[0]="Juice_Like",[2]="Orb_Checkpoint",[3]="Pad_Boost",[5]="ExtraLife_Heart",[6]="DoubleCollectible_Repost"}
-- Part-only silhouettes from the three pickup meshes. The icon is the
-- reward type, so keep it distinct even when editable assets are unavailable.
local function token(m,cf,kind,k)
	local color=if kind==5 then rgb(255,60,60) elseif kind==6 then rgb(109,154,67) else rgb(255,93,56)
	local y=if kind==5 then 1.028 elseif kind==6 then .996 else .989
	local at=cf*C(0,y*k,0)
	ring(m,at,.688*k,.124*k,color,18)
	if kind==0 then
		-- The outer and inner corners of likeMat are at radii .4714 and .195.
		block(m,at*A(0,math.pi*.5,0),V(.137,.392,.392)*k,color,Enum.PartType.Cylinder)
		for i=0,4 do
			local tip=at*A(0,0,i*math.pi*.4)
			for _,s in {-1,1} do
				local w=CFrame.fromMatrix(V(.063*s,.31015,0)*k,V(0,0,s),V(0,1,0),V(-s,0,0))
				block(m,tip*w,V(.137,.3225,.126)*k,color,Enum.PartType.Wedge)
			end
		end
	elseif kind==5 then
		heart(m,at*C(0,-.058*k,0),k,color)
		local cross=at*C(-.52*k,.448*k,0)
		block(m,cross,V(.39,.075,.23)*k,color)
		block(m,cross,V(.075,.39,.23)*k,color)
	else
		for _,turn in {0,math.pi} do
			local half=at*A(0,0,turn)
			block(m,half*C(.228*k,0,0),V(.137,.424,.266)*k,color)
			for j=1,4 do
				local bend=half*C(0,-.212*k,0)*A(0,0,-(j-.5)*math.pi/8)
				block(m,bend*C(.228*k,0,0),V(.137,.131,.266)*k,color)
			end
			for _,s in {-1,1} do
				block(m,half*C((.228+.078*s)*k,.259*k,0)*A(0,0,.76*s),V(.105,.295,.265)*k,color)
			end
		end
	end
end
function Art.item(item,native,index,viewer)
	local m=model(nil,names[item.kind])
	local cf=item.cf
	if native then
		Local.place(m,if item.kind==3 then Local.padKey(index,viewer) else m.Name,cf,item.size,index,viewer)
		return m
	end
	local k=item.size.X
	if item.kind==2 then
		local metal=rgb(184,184,184)
		ring(m,cf,.5*k,.032*k,metal,32)
		block(m,cf*A(0,math.pi*.5,0),V(.02,.98*k,.98*k),rgb(26,24,25),Enum.PartType.Cylinder).Transparency=.56
		block(m,cf*C(0,.462*k,0),V(.26,.15,.15)*k,metal,Enum.PartType.Cylinder)
		block(m,cf*C(0,.461*k,0),V(.204,.154,.154)*k,rgb(255,11,11),Enum.PartType.Cylinder)
	elseif item.kind==3 then
		-- Pad_Boost has a stone bed and a brass headboard.
		local brass=rgb(196,154,89)
		block(m,cf*C(0,0,-.08*k),V(1.08,.15,1.52)*k,rgb(117,111,101))
		for _,s in {-1,1} do
			block(m,cf*C(.477*s*k,.29*k,-.75*k),V(.046,.58,.055)*k,brass)
			block(m,cf*C(.486*s*k,.11*k,0),V(.035,.045,1.35)*k,brass)
		end
		for j=1,10 do
			local arch=cf*C(0,.52*k,-.75*k)*A(0,0,(j-.5)*math.pi/10)
			block(m,arch*C(.48*k,0,0),V(.046,.162,.055)*k,brass)
		end
	else
		token(m,cf,item.kind,k)
	end
	return m
end
local function rig(name)
	local m=model(nil,name)
	local root=block(m,C(),V(.02,.02,.02),ink)
	root.Transparency=1
	m.PrimaryPart=root
	return m
end
function Art.coffin(id,native)
	local m=rig("Coffin")
	if native then
		Local.place(m,"Coffin_PLAYER",C())
		for _,p in m:GetChildren() do
			if string.match(p.Name,"^boostBar") then
				p.Name="Gauge"
				if id==0 then p.Transparency=1 end
			end
		end
		return m
	end
	-- Editor and devices without editable meshes. Sections measured from
	-- Coffin_PLAYER/coffinBasic. The rear trails belong to Wake, not the hull.
	local wood,brass=rgb(80,47,32),rgb(212,154,37)
	local function band(y,height,tip,shoulder,depth,knee)
		block(m,C(0,y,0),V(2*tip,height,2*depth),wood)
		for _,side in {-1,1} do
			for _,endZ in {-depth,depth} do
				local z=math.sign(knee-endZ)
				local cf=CFrame.fromMatrix(V(side*(tip+shoulder)*.5,y,(endZ+knee)*.5),
					V(0,-side*z,0),V(side,0,0),V(0,0,z))
				block(m,cf,V(height,shoulder-tip,math.abs(knee-endZ)),wood,Enum.PartType.Wedge)
			end
		end
	end
	band(-.129,.037,.2445,.4875,.9672,-.4318)
	band(.016,.254,.226,.465,.945,-.427)
	band(.1565,.027,.2453,.4891,.9872,-.4407)
	band(.1825,.025,.199,.4243,.9247,-.4326)
	local cylinder=Enum.PartType.Cylinder
	local along=A(0,math.pi*.5,0)
	for _,s in {-1,1} do
		block(m,C(.178*s,.197,-.4255),V(.012,.006,.124),brass)
		block(m,C(0,.197,-.4255+.056*s),V(.344,.006,.012),brass)
		local socket=C(s*.1158,.018,.961)*along
		block(m,socket,V(.076,.145,.145),brass,cylinder).Name="TrailRim"
		block(m,socket*C(-.037,0,0),V(.006,.093,.093),rgb(36,22,18),cylinder)
		local rear=C(s*.2607,.02324,.74334)*A(0,-s*.16401,0)*along
		for _,x in {0,.95686} do
			block(m,rear*C(x,0,0),V(.075,.159,.159),brass,cylinder)
		end
		local tube=rear*C(.95686*.5,0,0)
		block(m,tube,V(.95686,.146,.146),rgb(255,255,255),cylinder).Transparency=.734
		if id>0 then
			block(m,tube,V(.95686,.132,.132),rgb(136,224,49),cylinder).Name="Gauge"
		end
	end
	return m
end
function Art.skeleton(native,id,viewer)
	local m=rig("Skeleton")
	local key=native and Local.skinKey(id,viewer)
	if native and Local.available(key) then
		Local.place(m,key,C())
		if Local.metal and Local.metal.materials.skeletonBody then
			for _,part in m:GetChildren() do
				if part:IsA("MeshPart") then
					part.TextureContent=Content.none
					part.Material=Enum.Material.Neon
				end
			end
		end
		return m
	end
	block(m,C(0,.64,0),V(.46,.43,.38),ivory,ball)
	block(m,C(0,.45,0),V(.27,.14,.24),ivory)
	block(m,C(),V(.074,.81,.074),ivory)
	block(m,C(0,-.26,0),V(.35,.13,.18),ivory)
	for j=0,3 do block(m,C(0,.29-j*.105,0),V(.42-.034*j,.055,.22),ivory) end
	for _,k in {-1,1} do
		block(m,C(.09*k,.63,-.17),V(.12,.13,.065),ink,ball)
		bar(m,V(.16*k,.25,0),V(.47*k,.06,.13),.076,ivory)
		bar(m,V(.47*k,.06,.13),V(.62*k,.36,.28),.067,ivory)
		bar(m,V(.11*k,-.24,0),V(.22*k,-.57,-.15),.095,ivory)
		bar(m,V(.22*k,-.57,-.15),V(.29*k,-.88,.13),.078,ivory)
	end
	return m
end
function Art.pose(m,p,id,native,view,camera,road,viewer)
	if native and Local.available(if id==2 then "Skeleton2" else "Skeleton_PLAYER") then
		Local.pose(id,p.rig,view,camera,p.pos,road,viewer)
		m:PivotTo(C(p.pos))
	else
		m:PivotTo(C(p.pos)*p.rig.rotation)
	end
end
function Art.polish(m,crash,view,camera,road,viewer,fragments)
	Splinters.draw(m,crash,view,camera,road,Local.metal,viewer,fragments)
end
function Art.shards(view,crash,native,viewer,road)
	local m=model(view,"Splinters")
	if native and crash.dynamic and Splinters.place(m,crash,viewer,road and Local.metal~=nil) then
		return m
	end
	local key=crash.model or "Debris"
	if native and Local.available(key) then
		Local.place(m,key,C())
		if crash.dynamic then
			local byName={}
			for _,piece in crash.pieces do byName[piece.name]=piece.size end
			for _,part in m:GetChildren() do
				if byName[part.Name] then part.Size=byName[part.Name] else part:Destroy() end
			end
		end
		if Local.image("Ride_coffinBasic") then
			for _,piece in m:GetChildren() do
				if piece.Name:match("^Base") then
					Local.rideTexture(piece,true,"coffinBasic")
					piece.Color=Color3.new(1,1,1)
				end
			end
		end
		return m
	end
	for _,piece in crash.pieces do
		block(m,C(),piece.size,rgb(129,73,54)).Name=piece.name
	end
	return m
end
return Art
