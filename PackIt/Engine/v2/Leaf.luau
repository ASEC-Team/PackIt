--!strict
--!native

-- Compiles a field type into read / write closures

local a = require("../Types/Buffer")
local t = require("../Types")
local e = require("../Enums")

local this = {}
local BUDDY_TABLE = table.freeze({})

export type Writer = {
	clean: boolean, -- Data already sanitized, embedded schemas included
	cap: number,
	b: buffer
}

-- Either fixed (size + write / read) or dynamic (put / get), per direction.
-- Fixed writes expect the capacity to be there, dynamic ones ensure their own
export type Op = {
	write: ((b: buffer, offset: number, value: any) -> ...any)?,
	put: ((w: Writer, offset: number, value: any) -> number)?,
	wsize: number?,

	get: ((b: buffer, offset: number, stop: number, clean: boolean, ctx: any?) -> (any, number))?,
	read: ((b: buffer, offset: number) -> any)?,
	rsize: number?
}

type Prim = { write: (b: buffer, offset: number, value: number) -> (), read: (b: buffer, offset: number) -> number }

local uint: {[number]: Prim} = {
	{ write = buffer.writeu8, read = buffer.readu8 },
	{ write = buffer.writeu16, read = buffer.readu16 },
	{ write = a.writeu24, read = a.readu24 },
	{ write = buffer.writeu32, read = buffer.readu32 }
}

local int: {[number]: Prim} = {
	{ write = buffer.writei8, read = buffer.readi8 },
	{ write = buffer.writei16, read = buffer.readi16 },
	{ write = a.writei24, read = a.readi24 },
	{ write = buffer.writei32, read = buffer.readi32 }
}

local float: {[number]: Prim} = {
	[2] = { write = a.writef16, read = a.readf16 },
	[4] = { write = buffer.writef32, read = buffer.readf32 },
	[8] = { write = buffer.writef64, read = buffer.readf64 }
}

local prims: {[string]: {[number]: Prim}} = {
	number = float, float = float, uint = uint, int = int,
	numberVec3 = float, floatVec3 = float, uintVec3 = uint, intVec3 = int,
	numberVec2 = float, floatVec2 = float, uintVec2 = uint, intVec2 = int
}

-- Makes room for size more bytes at offset
function this.grow(w: Writer, offset: number, size: number): buffer
	local need = offset +size
	if need <= w.cap then return w.b end

	local cap = math.max(w.cap *2, need)
	local b = buffer.create(cap)
	buffer.copy(b, 0, w.b, 0, offset)

	w.b, w.cap = b, cap
	return b
end

local grow = this.grow

local function readBool(b: buffer, offset: number): any
	return buffer.readu8(b, offset) == 1
end

local function writeBool(b: buffer, offset: number, value: any)
	buffer.writeu8(b, offset, if value then 1 else 0)
end

local function readVec3(b: buffer, offset: number): any
	return Vector3.new(buffer.readf32(b, offset), buffer.readf32(b, offset +4), buffer.readf32(b, offset +8))
end

local function writeVec3(b: buffer, offset: number, v: Vector3)
	buffer.writef32(b, offset, v.X)
	buffer.writef32(b, offset +4, v.Y)
	buffer.writef32(b, offset +8, v.Z)
end

-- [[ Runs ]]
-- Dicts read and write their fixed fields in a row. The commonest ones are done here, by code: calling a function
-- for each field takes longer than the field itself. Code 0: the function is called.
-- codes nil: too few of them, looking for them would cost more than it saves
export type Run = { keys: {any}, codes: {number}?, sizes: {any}, calls: {any} }

function this.codes(list: {number}): {number}?
	local known = 0
	for _, code in list do
		if code ~= 0 then known += 1 end
	end
	return if known *2 > #list then list else nil
end

this.READS = {
	[buffer.readu8 :: any] = 1, [buffer.readu16 :: any] = 2, [buffer.readu32 :: any] = 3, [buffer.readf32 :: any] = 4,
	[buffer.readf64 :: any] = 5, [readBool :: any] = 6, [readVec3 :: any] = 7
} :: {[any]: number}

this.WRITES = {
	[buffer.writeu8 :: any] = 1, [buffer.writeu16 :: any] = 2, [buffer.writeu32 :: any] = 3, [buffer.writef32 :: any] = 4,
	[buffer.writef64 :: any] = 5, [writeBool :: any] = 6, [writeVec3 :: any] = 7
} :: {[any]: number}

-- Fields first to last, the capacity must be there. Returns the offset after them
function this.writeRun(run: Run, first: number, last: number, b: buffer, offset: number, data: {[any]: any}): number
	local keys, codes, calls, sizes = run.keys, run.codes, run.calls, run.sizes
	if not codes then
		for i = first, last do
			calls[i](b, offset, data[keys[i]])
			offset += sizes[i]
		end
		return offset
	end

	for i = first, last do
		local code, value = codes[i], data[keys[i]]
		if code == 0 then
			calls[i](b, offset, value)
			offset += sizes[i]
		elseif code == 1 then
			buffer.writeu8(b, offset, value)
			offset += 1
		elseif code == 2 then
			buffer.writeu16(b, offset, value)
			offset += 2
		elseif code == 3 then
			buffer.writeu32(b, offset, value)
			offset += 4
		elseif code == 4 then
			buffer.writef32(b, offset, value)
			offset += 4
		elseif code == 5 then
			buffer.writef64(b, offset, value)
			offset += 8
		elseif code == 6 then
			buffer.writeu8(b, offset, if value then 1 else 0)
			offset += 1
		else
			writeVec3(b, offset, value)
			offset += 12
		end
	end
	return offset
end

function this.readRun(run: Run, first: number, last: number, b: buffer, offset: number, data: {[any]: any}): number
	local keys, codes, calls, sizes = run.keys, run.codes, run.calls, run.sizes
	if not codes then
		for i = first, last do
			data[keys[i]] = calls[i](b, offset)
			offset += sizes[i]
		end
		return offset
	end

	for i = first, last do
		local code, key = codes[i], keys[i]
		if code == 0 then
			data[key] = calls[i](b, offset)
			offset += sizes[i]
		elseif code == 1 then
			data[key] = buffer.readu8(b, offset)
			offset += 1
		elseif code == 2 then
			data[key] = buffer.readu16(b, offset)
			offset += 2
		elseif code == 3 then
			data[key] = buffer.readu32(b, offset)
			offset += 4
		elseif code == 4 then
			data[key] = buffer.readf32(b, offset)
			offset += 4
		elseif code == 5 then
			data[key] = buffer.readf64(b, offset)
			offset += 8
		elseif code == 6 then
			data[key] = buffer.readu8(b, offset) == 1
			offset += 1
		else
			data[key] = readVec3(b, offset)
			offset += 12
		end
	end
	return offset
end

local function fixed(size: number, write: (b: buffer, offset: number, value: any) -> ...any, read: (b: buffer, offset: number) -> any): Op
	return { wsize = size, write = write, rsize = size, read = read }
end

local function numeric(p: Prim, size: number, round: number?): Op
	if not round then return fixed(size, p.write, p.read) end
	local write, read, step = p.write, p.read, round :: number

	return fixed(size, function(b, offset, value: number)
		write(b, offset, math.round(value /step))
	end, function(b, offset)
		return read(b, offset) *step
	end)
end

local function vector(p: Prim, size: number, round: number?, count: number): Op
	local write, read, step = p.write, p.read, round or 1
	local size2 = size *2

	if count == 3 and not round and read == buffer.readf32 then return fixed(12, writeVec3, readVec3) end
	if count == 2 then
		return fixed(size2, function(b, offset, v: Vector2)
			local x, y = v.X, v.Y
			if round then x, y = math.round(x /step), math.round(y /step) end
			write(b, offset, x)
			write(b, offset +size, y)
		end, function(b, offset)
			return Vector2.new(read(b, offset) *step, read(b, offset +size) *step)
		end)
	end

	return fixed(size *3, function(b, offset, v: Vector3)
		local x, y, z: number = v.X, v.Y, v.Z
		if round then x, y, z = math.round(x /step), math.round(y /step), math.round(z /step) end
		write(b, offset, x)
		write(b, offset +size, y)
		write(b, offset +size2, z)
	end, function(b, offset)
		return Vector3.new(read(b, offset) *step, read(b, offset +size) *step, read(b, offset +size2) *step)
	end)
end

local function color3(): Op
	return fixed(3, function(b, offset, v: Color3)
		-- Rounded: the engine stores f32 channels, so 255ths can land just under the integer
		buffer.writeu8(b, offset, math.round(math.clamp(v.R, 0, 1) *255))
		buffer.writeu8(b, offset +1, math.round(math.clamp(v.G, 0, 1) *255))
		buffer.writeu8(b, offset +2, math.round(math.clamp(v.B, 0, 1) *255))
	end, function(b, offset)
		return Color3.fromRGB(buffer.readu8(b, offset),
			buffer.readu8(b, offset +1), buffer.readu8(b, offset +2))
	end)
end

-- Roblox enums travel as their Value, custom lists as the index
local function enum(p: Prim, size: number, values: any): Op
	local ids: {[any]: number}, items: {[number]: any} = {}, {}
	local custom = type(values) == "table"

	if custom then
		for i, v in values :: {any} do
			items[i] = v
			if typeof(v) == "EnumItem" then
				ids[v] = ids[v] or i
				ids[v.Name] = ids[v.Name] or i
			else
				ids[v] = ids[v] or i
			end
		end
		for _, v in values :: {any} do -- After, so names win over values
			if typeof(v) == "EnumItem" and not ids[v.Value] then ids[v.Value] = ids[v] end
		end
		for i in items do
			if not ids[i] then ids[i] = i end
		end
	else
		for _, v: EnumItem in (values :: Enum):GetEnumItems() do
			ids[v], ids[v.Name], ids[v.Value] = v.Value, v.Value, v.Value
			items[v.Value] = v
		end
	end

	local write, read = p.write, p.read
	return fixed(size, function(b, offset, value: any)
		local id = ids[value]
		if not id and type(value) == "string" and not custom then -- Legacy names
			local item = (values :: any):FromName(value)
			id = item and item.Value
		end
		if not id then error(`{value} is not a valid enum value for {values}`) end
		write(b, offset, id)
	end, function(b, offset)
		local id = read(b, offset)
		local item = items[id]
		if item == nil then error(`{id} is not a valid enum value for {values}`) end
		return item
	end)
end

local function text(p: Prim, size: number, isBuffer: boolean): Op
	local write, read = p.write, p.read
	local max = 2 ^(size *8) -1

	local function check(len: number)
		if len > max then error(`Length {len} does not fit {size} bytes`) end
	end

	if isBuffer then
		return { put = function(w, offset, value: buffer)
			local len = buffer.len(value)
			check(len)

			local b = grow(w, offset, size +len)
			write(b, offset, len)
			buffer.copy(b, offset +size, value)
			return offset +size +len
		end, get = function(b, offset)
			local len = read(b, offset)
			offset += size
			if offset +len > buffer.len(b) then error("Corrupted payload: length out of bounds") end

			local value = buffer.create(len)
			buffer.copy(value, 0, b, offset, len)
			return value, offset +len
		end }
	end

	return { put = function(w, offset, value: string)
		local len = string.len(value)
		check(len)

		local b = grow(w, offset, size +len)
		write(b, offset, len)
		buffer.writestring(b, offset +size, value)
		return offset +size +len
	end, get = function(b, offset)
		local len = read(b, offset)
		offset += size
		return buffer.readstring(b, offset, len), offset +len
	end }
end

-- Anything without a fast path goes through the type's own parser
local function generic(parser: t.Parser, options: any): Op
	local write, read, lenght = parser.write, parser.read, parser.lenght
	local size = parser.size or 0
	local prepare = (parser :: any).prepare

	if prepare then -- auto: its type is worked out once per value, not for the size and again to write
		return { put = function(w, offset, value)
			local v, id, entry, o, len = prepare(value, options)
			local b = grow(w, offset, len)
			buffer.writeu8(b, offset, id)
			return entry:Write(b, offset +1, v, o)
		end, get = function(b, offset)
			local value, off = read(b, offset, options)
			return value, off or offset +size
		end }
	end

	if not lenght then
		return fixed(size, function(b, offset, value)
			write(b, offset, value, options)
		end, function(b, offset)
			return (read(b, offset, options))
		end)
	end

	return { put = function(w, offset, value)
		local len = lenght(value, options)
		local b = grow(w, offset, len)
		return write(b, offset, value, options) or offset +len
	end, get = function(b, offset)
		local value, off = read(b, offset, options)
		return value, off or offset +size
	end }
end

function this.compile(type: string, options: any?): Op
	local entry = t[type]
	if not entry then error(`{type} is not a valid entry type`) end

	local o: any = options or BUDDY_TABLE
	local parserOptions = {
		size = (e.Sizes :: any)[o.Size] :: number?,
		value = o.Values or o.Length,
		options = o,
		tag = "v2"
	}

	local parser = entry:Parser(parserOptions) -- Errors on invalid sizes
	local size: number = parserOptions.size or (entry :: any)._def
	local round = o.Round
	e.checkRound(type, o)

	if type == "id" then
		return fixed(8, buffer.writef64, buffer.readf64)

	elseif type == "bool" then
		return fixed(1, writeBool, readBool)

	elseif type == "color3" and not round then
		return color3()

	elseif type == "angle" or type == "qcframe" then -- Nothing to resolve per value
		return fixed(parser.size :: number, parser.write :: any, parser.read :: any)

	elseif type == "enum" then
		return enum(uint[size], size, o.Values)

	elseif type == "varchar" or type == "buffer" then
		return text(uint[size], size, type == "buffer")
	end

	local prim = prims[type]
	if not prim then return generic(parser, parserOptions) end

	local count = if string.sub(type, -4) == "Vec3" then 3 elseif string.sub(type, -4) == "Vec2" then 2 else 1
	if count > 1 then return vector(prim[size], size, round, count) end
	return numeric(prim[size], size, round)
end

return this
