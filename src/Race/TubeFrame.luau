-- postVHSPro runs after ScreenLord combines the cameras. Share the
-- original 240-row tracking calculation and the edge mask across rooms.
local Tape=require(script.Parent.Tape)
local Frame={}
Frame.__index=Frame
local S=UDim2.fromScale

-- These shots use a plain ViewportFrame instead of the racing SurfaceGui.
-- Keep the moving scan field above the whole frame and trim its edges last.
function Frame.story(parent,bank,ui,profile)
	local art=require(script.Parent.TapeArt)
	local function fetch(loader)
		local ok,content=pcall(loader,bank)
		if ok then return content end
	end
	local frame=Frame.tracking(parent,fetch(art.tracking),1,ui,8,profile)
	frame.aperture=parent
	frame:mask(parent,fetch(art.matte),ui,9)
	return frame
end

function Frame.title(parent,ui)
	local ok,texture=pcall(require(script.Parent.TapeArt).tracking)
	return Frame.tracking(parent,ok and texture,1,ui,8,"title")
end

-- On impact, Tape moves the picture by up to 10.48 output pixels.
-- Both output modes use Sibling ordering. Keep the aperture between
-- the moving picture and the lives counter (including its two echoes).
function Frame.ride(display,tracking,matte,transparency,ui)
	local frame=Frame.tracking(display.scene,tracking,transparency,ui)
	frame.lane=display.root
	display.scene.ZIndex=-1
	frame:mask(display.root,matte,ui,0)
	return frame
end

function Frame.tracking(parent,texture,transparency,ui,z,profile)
	local self=setmetatable({},Frame)
	if not texture then return self end
	local surface=ui("Frame",parent,{Name="Tape",Visible=false,BackgroundColor3=Color3.fromRGB(255,176,251),
		BackgroundTransparency=transparency,Size=S(1,1),BorderSizePixel=0,ZIndex=z or 1})
	self.tape=surface
	surface.ClipsDescendants=true
	local ok,art
	if profile~="title" then ok,art=pcall(require(script.Parent.TapeArt).raster) end
	if ok then
		self.field=ui("ImageLabel",surface,{Name="Interleave",BackgroundTransparency=1,
			ImageContent=art,ImageRectSize=Vector2.new(96,361),ResampleMode=Enum.ResamplerMode.Pixelated,
			Size=S(1,361/360),ZIndex=z or 1})
		self.bounds={}
		for i=1,2 do
			self.bounds[i]=ui("ImageLabel",surface,{Name="Bleed",BackgroundTransparency=1,
				ImageContent=art,ImageRectSize=Vector2.new(24,400),ImageRectOffset=Vector2.new(72+24*i,0),
				AnchorPoint=Vector2.new(1/3,0),Position=S(i-1,0),ZIndex=z or 1})
		end
	end
	self.lines,self.bands,self.visibleLines={},{},0
	self.profile=profile
	for i=1,12 do
		-- A nonzero ImageRectSize makes Studio stretch the selected row
		-- once across the whole screen, ignoring the horizontal tile size.
		self.lines[i]=ui("ImageLabel",surface,{Name="Dropout",ImageContent=texture,BackgroundTransparency=1,
			ResampleMode=Enum.ResamplerMode.Pixelated,ZIndex=z or 1,
			Visible=false,ScaleType=Enum.ScaleType.Tile})
	end
	return self
end
function Frame:mask(parent,matte,ui,z)
	if not matte then return end
	local border=ui("Frame",parent,{Name="TubeEdge",Visible=false,BackgroundTransparency=1,Size=S(1,1),ZIndex=z or 1})
	self.matte=border
	self.edges={}
	for i,cut in {{16,0,480,16},{16,112,480,16},{0,16,16,96},{496,16,16,96}} do
		self.edges[i]=ui("ImageLabel",border,{ImageContent=matte,BackgroundTransparency=1,ZIndex=z or 1,
			ImageRectOffset=Vector2.new(cut[1],cut[2]),ImageRectSize=Vector2.new(cut[3],cut[4]),
			Position=S(i==4 and 1 or 0,i==2 and 1 or 0),AnchorPoint=Vector2.new(i==4 and 1 or 0,i==2 and 1 or 0)})
	end
end
function Frame:set(enabled)
	if self.matte then self.matte.Visible=enabled end
	if self.tape then self.tape.Visible=enabled end
end
-- The tube belongs to the combined frame. For a horizontal split,
-- show each lane its crop of the same matte and leave the seam straight.
-- Approximate additive highlights with white alpha. For a background b,
-- mixing white by a/(1-b) adds a. Bound the correction on white and use
-- the known cyan ramp on the two flat cards, before the gold 3D title.
local function contrast(profile,card,y)
	if profile=="intro" then
		-- Dark lettering sits in the middle of each pale card. Limit
		-- alpha there so a burst cannot bleach the faces of the letters.
		local center=math.clamp((.19-math.abs(.5-y))/.13,0,1)
		local background=if card and card<3 then math.max(32,70*(1-y)) else 37
		return 255/(background+center*57)
	end
	if profile=="finale" then return 255/math.max(48,24+204*y) end
	return 1.45
end
function Frame:draw(enabled,size,bend,bleed,clock,card)
	local lane=self.lane
	if enabled and lane and (lane.Size.X.Scale~=self.span or lane.Position.X.Scale~=self.origin) then
		local span=math.max(.001,lane.Size.X.Scale)
		local origin=lane.Position.X.Scale
		self.span,self.origin=span,origin
		local x,width=-origin/span,1/span
		if self.matte then self.matte.Position,self.matte.Size=S(x,Tape.top),S(width,Tape.height) end
		if self.tape then self.tape.Position,self.tape.Size=S(x,0),S(width,1) end
	end
	if self.matte then
		self.matte.Visible=enabled
		if enabled and (bend~=self.curve or self.tubeSize~=size or self.bleed~=bleed) then
			self.curve,self.tubeSize,self.bleed=bend,size,bleed
			local x,y=Tape.corner(bend)
			local h=UDim2.new(1,0,y/Tape.height,1)
			local v=UDim2.new(x,1,1,0)
			self.edges[1].Size,self.edges[2].Size=h,h
			self.edges[3].Size,self.edges[4].Size=v,v
			self.edges[3].ImageTransparency=math.min(1,bleed*.16667)
		end
	end
	if self.tape then
		self.tape.Visible=enabled
		if enabled then
			-- A mounted output owns one noise field across the split. Avoid a
			-- duplicate static tint and duplicate 240-row scans per player.
			if not self.projected then
				local film=self.tape:FindFirstAncestorOfClass("SurfaceGui")
				if film and film:FindFirstChild("TapeNoise") then
					self.projected=true
					self.tape.BackgroundTransparency=1
					if self.field then self.field.Visible=false end
					for i=1,self.visibleLines do self.lines[i].Visible=false end
				end
			end
			if self.field then
				-- 360 rows in the 90% active picture. The weak colour phase
				-- advances one row a second, independent of frame rate.
				local tick=math.floor(clock)
				local gain=math.clamp(bleed,1,6)
				local strength=math.clamp((size.Y-175)/225,0,1)
				-- Skip subpixel changes. Invalidating the full UI tree sixty
				-- times per second does not add detail to a one-row drift.
				local offset=math.floor((clock-tick)*self.tape.AbsoluteSize.Y/360)
				if not self.projected and (self.row~=tick or self.phase~=offset) then
					self.row,self.phase=tick,offset
					self.field.ImageRectOffset=Vector2.new(0,tick%40)
					self.field.Position=UDim2.fromOffset(0,-offset)
				end
				if self.gain~=gain or self.height~=size.Y then
					self.gain,self.height=gain,size.Y
					self.field.ImageTransparency=1-strength*(.56+.055*gain)
					for i,edge in self.bounds do
						edge.Size=UDim2.new(0,math.clamp(size.Y/640,.65,2)*(22+2*gain),1,0)
						edge.ImageTransparency=1-strength*(if i==1 then .63 else .36)
					end
				end
			end
			if self.projected then return end
			local finale=self.profile=="finale"
			local n=Tape.scan(clock,size.Y,self.bands,#self.lines,finale)
			local origin,span=0,1
			if self.aperture then
				origin,span=self.aperture.Position.Y.Scale,math.max(.001,self.aperture.Size.Y.Scale)
			elseif lane then
				origin,span=Tape.top,Tape.height
			end
			local width=math.max(1,size.X/(self.span or 1))
			local tile=128*size.Y/(if finale then 200 else 240)/width
			local tick=math.floor(clock*60)
			for i=1,n do
				local line,band=self.lines[i],self.bands[i]
				local seed=band.seed+tick
				local left=(seed*53%128)/128*tile
				line.Visible=true
				line.TileSize=UDim2.fromOffset(math.max(1,math.round(tile*width)),math.max(2,math.ceil(2*size.Y*band[3])))
				line.Size=S(1+left,band[3]/span)
				line.ImageTransparency=math.max(0,1-band[2]*contrast(self.profile,card,band[1]))
				line.Position=S(-left,(band[1]-origin)/span)
			end
			for i=n+1,self.visibleLines do self.lines[i].Visible=false end
			self.visibleLines=n
		end
	end
end
return Frame
