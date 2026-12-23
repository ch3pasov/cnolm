-- postVHSPro runs after ScreenLord combines the cameras. Share the
-- original 240-row tracking calculation and the edge mask across rooms.
local Tape=require(script.Parent.Tape)
local Frame={}
Frame.__index=Frame
local S=UDim2.fromScale

-- These shots use a plain ViewportFrame instead of the racing SurfaceGui.
-- Keep the moving scan field above the whole frame and trim its edges last.
function Frame.story(parent,bank,ui,finale)
	local art=require(script.Parent.TapeArt)
	local function fetch(loader)
		local ok,content=pcall(loader,bank)
		if ok then return content end
	end
	local frame=Frame.tracking(parent,fetch(art.tracking),1,ui,8,finale)
	frame:mask(parent,fetch(art.matte),ui,9)
	return frame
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

function Frame.tracking(parent,texture,transparency,ui,z,finale)
	local self=setmetatable({},Frame)
	if not texture then return self end
	local surface=ui("Frame",parent,{Name="Tape",Visible=false,BackgroundColor3=Color3.fromRGB(255,176,251),
		BackgroundTransparency=transparency,Size=S(1,1),BorderSizePixel=0,ZIndex=z or 1})
	self.tape=surface
	local ok,art=pcall(require(script.Parent.TapeArt).raster)
	if ok then
		surface.ClipsDescendants=true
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
	-- On the bright end shot alpha compositing almost erases the additive
	-- tape highlights. Retain just the three strongest rows and size the
	-- noise relative to the picture, independent of the device resolution.
	self.lineGain=if finale then 5 else 1
	for i=1,(if finale then 3 else 12) do
		self.lines[i]=ui("ImageLabel",surface,{ImageContent=texture,BackgroundTransparency=1,ZIndex=z or 1,
			Visible=false,Size=UDim2.new(1,0,0,2),ScaleType=Enum.ScaleType.Tile,TileSize=UDim2.fromOffset(256,2)})
		if finale then
			self.lines[i].TileSize=S(128/440,1)
			self.lines[i].ResampleMode=Enum.ResamplerMode.Pixelated
		end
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
function Frame:draw(enabled,size,bend,bleed,clock)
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
			local n=Tape.scan(clock,size.Y,self.bands,#self.lines)
			for i=1,n do
				local line,band=self.lines[i],self.bands[i]
				line.Visible=true
				line.Size=UDim2.new(1,0,1/216,0)
				line.ImageTransparency=math.max(0,1-band[2]*self.lineGain)
				line.Position=S(0,band[1])
			end
			for i=n+1,self.visibleLines do self.lines[i].Visible=false end
			self.visibleLines=n
		end
	end
end
return Frame
