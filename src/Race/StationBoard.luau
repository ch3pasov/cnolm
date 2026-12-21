-- dumpsterTrim uses Standard/Cool. The emissive text does not receive
-- shadows but the two boxes behind it do. Reproject their colour ramp
-- into the active camera, keeping the housing silhouettes in room space.
local R=if not game then require("@lune/roblox") else nil
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local V,U=(Vector3 or R.Vector3),(Vector2 or R.Vector2)
local Board={}
Board.__index=Board
local clamp,max,round=math.clamp,math.max,math.round

function Board.uv(spec,p)
	return U.new((p.X-spec.origin[1])/spec.extent[1],(-p.Y-spec.origin[2])/spec.extent[2])
end

local function rgba(c)
	return 0xff000000+round(clamp(c.X,0,255))+256*round(clamp(c.Y,0,255))+65536*round(clamp(c.Z,0,255))
end
function Board.new(paint,spec,mask,image)
	local material=paint.materials.dumpsterTrim
	local sun=paint.localSun
	local nl=max(0,sun.Z)
	local gain=paint.ambient+paint.lamp*nl
	local scale=V.new(255/math.sqrt(gain.X),255/math.sqrt(gain.Y),255/math.sqrt(gain.Z))
	local w,h=spec.size[1],spec.size[2]
	local mapped=V.new(unpack(spec.mapped))
	local normal=paint.basis:VectorToWorldSpace(V.zAxis)
	local n=paint.basis:VectorToWorldSpace(mapped)
	local coat=(normal+.1*n).Unit
	Light.warm(paint.light,material.layer)
	-- When an unoccluded pixel reaches the white end of _Ramp, the
	-- Standard term vanishes. Cache the 512 possible gradient intervals.
	local ramp={}
	for j=0,512 do ramp[j]=rgba(scale*(material.lo+material.slope*(j/512))) end
	return setmetatable({paint=paint,spec=spec,image=image,mask=mask,raw=buffer.create(w*h*4),
		w=w,h=h,ramp=ramp,scale=scale,n=n,normal=normal,coat=coat,mat=material,
		incidence=max(0,coat:Dot(paint.sun))},Board)
end

function Board.camera(bank,viewer)
	local paint,spec=bank.paint,bank.meta.roomBoard
	if not paint or not spec then return end
	local ok,image=pcall(bank.media.load,bank.media,"RoomBoardEye"..viewer,unpack(spec.size))
	if not ok then return end
	if not paint.shadeMask then paint.shadeMask=bank.media:buffer("FrameShade"..paint.level) end
	local board=Board.new(paint,spec,paint.shadeMask,image)
	board.texture=Content.fromObject(image)
	return board
end

function Board:draw(eye,fov)
	local paint,spec=self.paint,self.spec
	local count=math.min(paint.level,paint.bulbs or 0)
	if self.eye==eye and self.fov==fov and self.count==count then return end
	self.eye,self.fov,self.count=eye,fov,count
	local dir,up,pos=eye.LookVector,eye.UpVector,eye.Position
	if pos.Z<spec.depth[2] then return end
	local w,h,mask,data=self.w,self.h,self.mask,self.raw
	local focal=256/math.tan(math.rad(fov*.5))
	local dx,dy=spec.extent[1]/w,spec.extent[2]/h
	local dh,dz=focal*dx*up.X,dx*dir.X
	local n,normal,coat,mat,sun=self.n,self.normal,self.coat,self.mat,paint.sun
	local read,write=buffer.readu8,buffer.writeu32
	local ramp,scale=self.ramp,self.scale
	local start=count*w*h
	local at,changed=0,false
	for j=0,h-1 do
		local plane=spec.depth[if j<spec.split then 2 else 1]
		local first=V.new(spec.origin[1]+dx*.5,-spec.origin[2]-(j+.5)*dy,plane)-pos
		local py,pz=focal*up:Dot(first),dir:Dot(first)
		-- Only indirect light and rim vary slowly within a cell. The
		-- actual occlusion and clip-space height are sampled per texel.
		for x=0,w-1,8 do
			local to=-first-V.new((x+3.5)*dx,0,0)
			local view=paint.basis:VectorToWorldSpace(to.Unit)
			local nv=max(0,n:Dot(view))
			local edge=coat:Dot(view)
			local weight=Light.diffuse(self.incidence,nv,clamp(sun:Dot(view),-1,1),mat.rough)
			local full=edge>=.3 and weight>=.6
			local flat,dark,direct,rim
			for _=1,8 do
				local pass=read(mask,start+at)
				local y=clamp(round(256+py/max(.001,pz)),0,512)
				local code
				if full and pass==255 then
					code=ramp[y]
				elseif pass==255 and self.incidence<.21 then
					if not flat then
						flat=rgba(scale*Light.mapped(paint.light,mat,normal,n,coat,view,sun,y/512,1))
					end
					code=flat
				else
					-- Standard is affine in shadow attenuation. Factor its
					-- costly probe lookup out of the individual texels.
					if not dark then
						dark=Light.standard(paint.light,mat,n,view,sun,0,nil,normal)
						direct=Light.standard(paint.light,mat,n,view,sun,1,nil,normal)-dark
						rim=V.one*(mat.rim*Light.rim(edge))
					end
					local shadow=pass/255
					local amount=Light.linear(weight*shadow)
					local rgb=(dark+direct*shadow)*(1-mat.effect*amount)+rim
					if amount>0 then rgb+=(mat.lo+mat.slope*(y/512))*amount end
					code=rgba(scale*rgb)
				end
				if buffer.readu32(data,at*4)~=code then
					write(data,at*4,code)
					changed=true
				end
				py+=dh
				pz+=dz
				at+=1
			end
		end
	end
	if changed and self.image then self.image:WritePixelsBuffer(U.zero,U.new(w,h),data) end
	return changed
end
return Board
