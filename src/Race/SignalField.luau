-- The first pass runs once per output, even with two moving cameras.
-- The row positions, thresholds and line holds come from VideoSignal.
-- Store the horizontal noise distribution in one small, shared texture.
-- This leaves the editable image upload slot free for live course art.
local Signal=require(script.Parent.VideoSignal)
local Media=require(script.Parent.Media)
local Field={}
Field.__index=Field
local V,S=Vector2.new,UDim2.fromScale
-- A 16:9 picture covers 427 noise samples. A full, offsettable strip
-- also covers ultrawide phones. A tile with a sub-rectangle stretches
-- its first 256 samples across the viewport on the Studio renderer.
local width,variants,steps=768,4,16
local image
local function atlas()
	if image then return image end
	local h=(steps+1)*variants
	local data=buffer.create(4*width*h)
	for k=0,h-1 do
		local bin=math.floor(k/variants)
		local threshold=(bin+.5)/steps
		for x=0,width-1 do
			local value
			if bin==steps then
				value=Signal.speckle(2.15,x*2.5,2.5*k)
			else
				local grain=Signal.grain(2.15,x*2.5,2.5*k)
				value=if grain>=threshold then .55+.45*grain else 0
			end
			local offset=4*(k*width+x)
			buffer.writeu32(data,offset,0xffffffff)
			buffer.writeu8(data,offset+3,math.round(255*value))
		end
	end
	image=Media.image(width,h,data)
	return image
end
function Field.new(parent)
	local ok,grain=pcall(atlas)
	if not ok then return nil end
	local content=Content.fromObject(grain)
	local frame=Instance.new("Frame")
	frame.Name="TapeNoise"
	frame.Size=S(1,1)
	frame.BackgroundTransparency=1
	frame.ZIndex=9
	frame.ClipsDescendants=true
	frame.Parent=parent
	local pool={}
	for i=1,36 do
		local line=Instance.new("ImageLabel")
		line.Name="Dropout"
		line.BackgroundTransparency=1
		line.ImageContent=content
		line.ResampleMode=Enum.ResamplerMode.Pixelated
		line.Visible=false
		line.Parent=frame
		pool[i]=line
	end
	return setmetatable({screen=parent,pool=pool,rows={},count=0,holds={},held=0},Field)
end
function Field:draw(clock,height,threshold)
	local size=self.screen.CanvasSize
	if clock==self.clock and self.threshold==threshold and self.height==height and self.size==size then return end
	self.clock,self.threshold,self.height,self.size=clock,threshold,height,size
	local samples=math.clamp(math.round(Signal.noiseLines*(size.X+2)/math.max(1,size.Y)),1,width)
	local count,held=Signal.bands(clock,height,threshold,self.rows,#self.pool,self.holds)
	self.held=held
	local tick=math.floor(clock*60)
	for i=1,count do
		local line,row=self.pool[i],self.rows[i]
		local seed=row.seed+tick
		line.ImageRectSize=V(samples,1)
		line.ImageRectOffset=V((seed*101)%(width+1-samples),row.sample*variants+seed%variants)
		line.ImageTransparency=1-row.gain*(if row.sample==steps then 1.45 else 1)
		line.Position=UDim2.new(0,-1+row.shift,row.bottom/Signal.lines,0)
		line.Size=UDim2.new(1,2,(row.top-row.bottom)/Signal.lines,0)
		if i>self.count then line.Visible=true end
	end
	for i=count+1,self.count do self.pool[i].Visible=false end
	self.count=count
end
return Field
