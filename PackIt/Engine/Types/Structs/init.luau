--!strict
--!native

local a = require("@self/Auto")
local e = require("../Enums")
local t = require("./Type")
local this = {}

local function new(size: number, count: number): (t.Parser, number)
	return { size = size *count } :: t.Parser, count
end

local function mapList(list: {any}): {[string]: any}
	local map = {}
	for i, v in list do map[v] = i end
	return map
end

local function round(value: number, options: t.ParserOptions?, unround: boolean?)
	local round = options and options.options and options.options.Round
	if round then
		if type(value) ~= "number" then error("Value to round must be a number") end
		if not (round > 0) or round == math.huge then
			error(`Round must be a positive step, got {round}`)
		end

		value = unround and value *round or math.round(value /round)
	end

	return value
end

local function newlCFrame(ax: number, ay: number, az: number, angle: number, x: number, y: number, z: number)
	return CFrame.fromAxisAngle(
		Vector3.new(ax, ay, az), angle 

	) +Vector3.new(x, y, z)
end

local function conformAutoValue(value: any, options: t.ParserOptions, read: boolean?): any
	if not options.options or not options.options.Round then
		return value end

	local t = typeof(value)
	if t == "number" then
		return round(value, options, read)

	elseif t == "Vector2" then
		return Vector2.new(
			round(value.X, options, read),
			round(value.Y, options, read))

	elseif t == "Vector3" then
		return Vector3.new(
			round(value.X, options, read),
			round(value.Y, options, read),
			round(value.Z, options, read))
	end
	
	-- CFrame not required atm
	return value
end

function this.numbers(parsers: {[number]: t.Parser})
	for _, v in pairs(parsers) do
		local w, r = v.write, v.read
		
		function v.raw(v, opt)
			return round(v, opt)
		end
		
		function v.write(b, o, v, opt, ...)
			return w(b, o, round(v, opt), opt, ...)
		end
		
		function v.read(b, o, opt, ...)
			return round(r(b, o, opt, ...), opt, true)
		end
	end
	
	return parsers
end

function this.list(write: t.Write, read: t.Read, size: number, listLen: number, constructor: (...any) -> any)
	local wrapper, count = new(size, listLen)
	
	function wrapper.raw(values: {any}, options: t.ParserOptions)
		local list = table.create(count or 0)
		for i = 0, count -1 do
			list[i +1] = round(values[i +1], options)
		end
		
		return constructor(table.unpack(list))
	end

	function wrapper.write(b: buffer, offset: number, values: {any}, options: t.ParserOptions?)
		for i = 0, count -1 do
			write(b, offset +i *size, round(
				values[i +1], options), options)
		end

		return nil
	end
	
	function wrapper.read(b: buffer, offset: number, options: t.ParserOptions?)
		local list = table.create(count or 0)
		for i = 0, count -1 do
			local res = read(b, offset +i *size, options)
			list[i +1] = round(res, options, true)
		end

		return constructor(table.unpack(list))
	end

	return wrapper
end

function this.object(write: t.Write, read: t.Read, size: number, properties: {string}, constructor: (...any) -> any)
	local wrapper, count = new(size, #properties)
	
	function wrapper.raw(value: any, options: t.ParserOptions?)
		local list = table.create(count or 0)
		for i = 0, count -1 do
			list[i +1] = round(value[
				properties[i +1]], options)
		end
		
		return constructor(table.unpack(list))
	end

	function wrapper.write(b: buffer, offset: number, value: {[string]: any}, options: t.ParserOptions?)
		for i = 0, count -1 do
			write(b, offset +i *size, round(
				value[properties[i +1]], options))
		end
		
		return nil
	end

	function wrapper.read(b: buffer, offset: number, options: t.ParserOptions?)
		local list = table.create(count or 0)
		for i = 0, count -1 do
			local res = read(b, offset +i *size)
			list[i +1] = round(res, options, true)
		end

		return constructor(table.unpack(list))
	end

	return wrapper
end

function this.string(write: t.Write, read: t.Read, size: number)
	local wrapper = {} :: t.Parser

	function wrapper.lenght(value: string)
		return size +string.len(value)
	end

	function wrapper.write(b: buffer, offset: number, value: string, options: t.ParserOptions?)
		local l = string.len(value)
		write(b, offset, l)
		offset = offset +size

		buffer.writestring(b, offset, value)
		return offset +l
	end

	function wrapper.read(b: buffer, offset: number): string
		local l = read(b, offset)
		return buffer.readstring(b, offset +size, l), offset +size +l
	end

	return wrapper
end

function this.char()
	local wrapper = {} :: t.Parser
	
	function wrapper.lenght(value: string, options: t.ParserOptions): number
		return options.value :: number
	end
	
	function wrapper.write(b: buffer, offset: number, value: string, options: t.ParserOptions)
		local len = options.value :: number
		if string.len(value) > len then
			error(`String exceedes max charsize of {len}`)
		end
				
		buffer.fill(b, offset, 0, len)
		buffer.writestring(b, offset, value)
		
		return offset +len
	end
	
	function wrapper.read(b: buffer, offset: number, options: t.ParserOptions)
		local len = options.value :: number
		local result = buffer.readstring(b, offset, len)
		local nullPos = string.find(result, "\0")
		
		if nullPos then
			result = string.sub(result, 1, nullPos - 1)
		end
		return result, offset +len
	end
	
	return wrapper
end

function this.buffer(write: t.Write, read: t.Read, size: number)
	local wrapper = {} :: t.Parser
	wrapper.lenght = function(value: buffer)
		return buffer.len(value) +size
	end

	function wrapper.write(b: buffer, offset: number, value: buffer)
		local l = buffer.len(value)
		write(b, offset, l)
		
		offset += size
		buffer.copy(b, offset, value)
		return offset +l
	end

	function wrapper.read(b: buffer, offset: number)
		local l = read(b, offset)
		offset += size
		
		local new = buffer.create(l)
		buffer.copy(new, 0, b, offset, l)
		
		return new, offset +l
	end

	return wrapper
end

function this.schema()
	local size = e.Sizes.DWORD
	local wrapper = this.buffer(
		buffer.writeu32, buffer.readu32, size) :: t.Parser
	
	local write = wrapper.write
	local read = wrapper.read
	
	function wrapper.lenght(value: any, options: t.ParserOptions)
		local opt: any = options.options
		if opt and opt.SerOptions and (opt.SerOptions :: any).Compress then
			error("Schema compression in sub-schema, highly unreliable.")
		end
		
		local s = options.value
		local ser = s.schema:Serialize(value, s.options)
		return buffer.len(ser) +size
	end

	function wrapper.write(b: buffer, offset: number, value: any, options: t.ParserOptions)
		local s = options.value
		local ser = s.schema:Serialize(value, s.options)
		return write(b, offset, ser, options)
	end

	function wrapper.read(b: buffer, offset: number, options: t.ParserOptions)
		local val, off = read(b, offset, options)
		local s = options.value
		
		-- They may not want to load that to the latest
		local val = s.schema:Load(val, options)
		return val, off
	end

	return wrapper
end

function this.boolean()
	local wrapper = {} :: t.Parser
	
	function wrapper.write(b: buffer, offset: number, value: boolean)
		buffer.writeu8(b, offset, if value then 1 else 0)
		return offset +e.Sizes.BYTE
	end
	
	function wrapper.read(b: buffer, offset: number)
		return buffer.readu8(b, offset) == 1, offset +e.Sizes.BYTE
	end
	
	return wrapper
end

function this.bits(write: t.Write, read: t.Read, size: number)
	local wrapper = new(size, 1)
	local bits = size *8
	
	function wrapper.write(b: buffer, offset: number, value: {number|boolean})
		local packed = 0
		for i, v in value do
			if i > bits then error(`Index {i} is out of range for {bits} bits`) end
			if not v or v == 0 then continue end
			
			packed = bit32.replace(packed, 1, i -1, 1)
		end
		
		return write(b, offset, packed)
	end
	
	function wrapper.read(b: buffer, offset: number): {boolean}
		local packed = read(b, offset)
		local result = table.create(bits or 0)

		for i = 1, bits do
			result[i] = bit32.extract(
				packed, i -1, 1) == 1
		end
		
		return result :: any
	end
	
	return wrapper
end

function this.enum(write: t.Write, read: t.Read, size: number)
	local wrapper = new(size, 1)
	--local map = typeof(enums) == "table" and mapList(enums)

	function wrapper.write(b: buffer, offset: number, value: EnumItem|string|number, options: t.ParserOptions)
		local v: number
		local et = typeof(value)
		
		if et == "EnumItem" then
			v = (value :: EnumItem).Value
			
		elseif typeof(options.value) == "table" then
			for i, enum in options.value do
				local name = typeof(enum) == "EnumItem"
					and enum.Name or enum
				
				if typeof(enum) == "EnumItem" then
					if enum.Name == value or enum.Value == value then
						v = i break
					end
				else	
					if name == value then
						v = i break
					end
				end
			end
			
			if not v and et == "number" and options.value[value] then
				v = value :: number
			end
			
			if not v then
				error(`{value} is not a valid enum value for custom enums`)
			end
		else
			local en = (options.value :: any):FromName(value)
			if not en then error(`{value} is not a valid enum value for {options.value}`) end
			v = en.Value
		end
		
		return write(b, offset, v)
	end

	function wrapper.read(b: buffer, offset: number, options: t.ParserOptions): (any, number?)
		local value: number = read(b, offset)
		
		local enum
		if typeof(options.value) == "table" then
			enum = (options.value :: {string|EnumItem})[value]
			if not enum then
				for _, e in options.value do
					if typeof(e) == "EnumItem" and e.Value == value then
						enum = e
					end
				end
			end
		else
			enum = (options.value :: any):FromValue(value)
		end

		if not enum then error(`{value} is not a valid enum value for {options.value}`) end
		return enum
	end

	return wrapper
end

function this.uintHeader(write: t.Write, read: t.Read, size: number, properties: {string}, constructor: (...any) -> any)
	local wrapper = this.object(write, read, size, properties, constructor)
	local count = wrapper.size :: number
	wrapper.size = count +size
	
	local oldW = wrapper.write
	function wrapper.write(b: buffer, offset: number, values: any)
		write(b, offset, count)
		return oldW(b, offset +size, values)
	end
	
	function wrapper.read(b: buffer, offset: number)
		local count = read(b, offset)
		local list = table.create(count or 0)
		
		for i = 1, count do
			list[i] = read(b, offset +i *size)
		end
		
		return constructor(table.unpack(list)), count +size
	end
	
	return wrapper
end

-- The inner type of auto stores the steps as they are: Round is applied once, here
local stripped = setmetatable({}, { __mode = "k" })
local function noRound(o: any): any
	if not o or not o.Round then return o end
	local s = stripped[o]
	if not s then
		s = table.clone(o)
		s.Round = nil
		stripped[o] = s
	end
	return s
end

-- The options of the inner type, per field and type id: made once, not for every value
local inners = setmetatable({}, { __mode = "k" })
local function inner(options: any, id: number): (t.Entry, any)
	local byId = inners[options]
	if not byId then
		byId = {}
		inners[options] = byId
	end

	local found = byId[id]
	if not found then
		local entry, size, value = a.info(id)
		local o = table.clone(options)
		o.options, o.size, o.value = noRound(options.options), size, value
		found = { entry, o }
		byId[id] = found
	end
	return found[1], found[2]
end

function this.auto()
	local wrapper = {} :: t.Parser
	
	function wrapper.type(value: any, options: t.ParserOptions)
		return (a.info(a.classify(conformAutoValue(value, options))))
	end

	-- Everything a write needs, worked out once: the value (rounded), its id, type, options and bytes (id included)
	local function prepare(value: any, options: t.ParserOptions): (any, number, t.Entry, any, number)
		local v = conformAutoValue(value, options)
		local id = a.classify(v)
		local entry, o = inner(options, id)
		return v, id, entry, o, entry:Bytes(v, o) +1
	end
	wrapper.prepare = prepare
	
	function wrapper.lenght(value: any, options: t.ParserOptions)
		local _, _, _, _, len = prepare(value, options)
		return len
	end
	
	function wrapper.write(b: buffer, offset: number, value: any, options: t.ParserOptions)
		local v, id, entry, o = prepare(value, options)
		buffer.writeu8(b, offset, id)
		return entry:Write(b, offset +1, v, o)
	end
	
	function wrapper.read(b: buffer, offset: number, options: t.ParserOptions)
		local entry, o = inner(options, buffer.readu8(b, offset))
		local v, off = entry:Read(b, offset +1, o)
		return conformAutoValue(v, options, true), off
	end
	
	return wrapper
end

-- Round applies to the position only: a rounded rotation isn't a rotation anymore
local function positioned(write: t.Write, read: t.Read, size: number, count: number, first: number,
	components: (value: CFrame) -> {number}, constructor: (...number) -> CFrame): t.Parser
	local wrapper = new(size, count)
	local last = first +2

	function wrapper.write(b: buffer, offset: number, value: CFrame, options: t.ParserOptions?)
		local c = components(value)
		for i = 1, count do
			local v = c[i]
			write(b, offset +(i -1) *size, if i >= first and i <= last then round(v, options) else v)
		end
		return nil
	end

	function wrapper.read(b: buffer, offset: number, options: t.ParserOptions?)
		local c = table.create(count)
		for i = 1, count do
			local v = read(b, offset +(i -1) *size)
			c[i] = if i >= first and i <= last then round(v, options, true) else v
		end
		return constructor(table.unpack(c))
	end

	return wrapper
end

function this.cframe(write: t.Write, read: t.Read, size: number)
	return positioned(write, read, size, 12, 1, function(value)
		return { value:GetComponents() }
	end, CFrame.new)
end

function this.lossyCFrame(write: t.Write, read: t.Read, size: number)
	return positioned(write, read, size, 7, 5, function(value)
		local axis, angle = value:ToAxisAngle()
		return { axis.X, axis.Y, axis.Z, angle, value.X, value.Y, value.Z }
	end, newlCFrame)
end

-- An angle in radians, as a part of the turn. Read back from -pi to pi
function this.angle(write: t.Write, read: t.Read, size: number)
	local wrapper = new(size, 1)
	local steps = 2 ^(size *8)
	local step, half = 2 *math.pi /steps, steps /2
	
	function wrapper.write(b: buffer, offset: number, value: number)
		write(b, offset, math.round(value /step) %steps)
		return nil
	end
	
	function wrapper.read(b: buffer, offset: number)
		local n = read(b, offset) :: number
		return (if n < half then n else n -steps) *step
	end
	
	return wrapper
end

-- Position as 3 f32, rotation as a quaternion in 6 bytes: its biggest part is left out, being known from the other 3
-- (they square-sum to 1), which then are under .7072 and take 15 bits each. 2 bits tell which one is missing
local PART, MAX = 32767, math.sqrt(.5)
function this.quatCFrame(): t.Parser
	local wrapper = {} :: t.Parser
	wrapper.size = 18
	
	local function pack(value: number): number
		return math.clamp(math.round((value /MAX +1) *.5 *(PART -1)), 0, PART -1) -- An even count of steps: 0 stays 0
	end
	
	local function unpack(value: number): number
		return (value /(PART -1) *2 -1) *MAX
	end
	
	function wrapper.write(b: buffer, offset: number, value: CFrame)
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = value:GetComponents()
		buffer.writef32(b, offset, x)
		buffer.writef32(b, offset +4, y)
		buffer.writef32(b, offset +8, z)
		
		-- From the biggest part, so nothing is divided by something close to 0
		local qx, qy, qz, qw: number
		local missing
		if r00 +r11 +r22 > 0 then
			missing, qw = 3, 1 +r00 +r11 +r22
			qx, qy, qz = r21 -r12, r02 -r20, r10 -r01
		elseif r00 >= r11 and r00 >= r22 then
			missing, qx = 0, 1 +r00 -r11 -r22
			qw, qy, qz = r21 -r12, r01 +r10, r02 +r20
		elseif r11 >= r22 then
			missing, qy = 1, 1 +r11 -r00 -r22
			qw, qx, qz = r02 -r20, r01 +r10, r12 +r21
		else
			missing, qz = 2, 1 +r22 -r00 -r11
			qw, qx, qy = r10 -r01, r02 +r20, r12 +r21
		end
		
		-- With a positive trace w is over .5, not always the biggest
		local ax, ay, az, aw = math.abs(qx), math.abs(qy), math.abs(qz), math.abs(qw)
		if missing == 3 and (ax > aw or ay > aw or az > aw) then
			missing = if ax >= ay and ax >= az then 0 elseif ay >= az then 1 else 2
		end
		
		local p, q, r, big: number
		if missing == 0 then p, q, r, big = qy, qz, qw, qx
			elseif missing == 1 then p, q, r, big = qx, qz, qw, qy
			elseif missing == 2 then p, q, r, big = qx, qy, qw, qz
			else p, q, r, big = qx, qy, qz, qw end
		
		-- q and -q are the same rotation: the missing part is always the positive one
		local scale = math.sqrt(qx *qx +qy *qy +qz *qz +qw *qw)
		scale = if scale > 0 then (if big < 0 then -1 else 1) /scale else 0
		
		buffer.writeu16(b, offset +12, pack(p *scale) +(missing %2) *0x8000)
		buffer.writeu16(b, offset +14, pack(q *scale) +(missing // 2) *0x8000)
		buffer.writeu16(b, offset +16, pack(r *scale))
		return nil
	end
	
	function wrapper.read(b: buffer, offset: number)
		local a, c = buffer.readu16(b, offset +12), buffer.readu16(b, offset +14)
		local missing = a // 0x8000 +(c // 0x8000) *2
		local p, q, r = unpack(a %0x8000), unpack(c %0x8000), unpack(buffer.readu16(b, offset +16) %0x8000)
		
		local sum = p *p +q *q +r *r
		local big = 0
		if sum <= 1 then
			big = math.sqrt(1 -sum)
		else -- Not something write makes
			local s = 1 /math.sqrt(sum)
			p, q, r = p *s, q *s, r *s
		end
		
		local x, y, z = buffer.readf32(b, offset), buffer.readf32(b, offset +4), buffer.readf32(b, offset +8)
		if missing == 0 then return CFrame.new(x, y, z, big, p, q, r)
			elseif missing == 1 then return CFrame.new(x, y, z, p, big, q, r)
			elseif missing == 2 then return CFrame.new(x, y, z, p, q, big, r) end
		return CFrame.new(x, y, z, p, q, r, big)
	end
	
	return wrapper
end

return this
