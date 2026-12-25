--!strict
--!native

local l = require("./Leaf")
local t = require("../Types")
local e = require("../Enums")
local rm = require("../Blank")

type Writer = l.Writer
type Op = l.Op

local this = {}
local BUDDY_TABLE = table.freeze({})
local REMOVED = newproxy() -- Where removed fields are read to, then cleared

local ENGINE = 2
local HEADER = 5 -- Field count + Variant, Engine, Mode, Compress
-- Lengths and counts: 1 byte under 255, else 255 + 2 bytes under 65535, else 255 + 65535 + 4 bytes
local SHORT, MID = 255, 0xFFFF

local SCRATCH = 4096
local MAX_KEPT = 2 ^20 -- Bigger scratch buffers are left to the gc

local grow = l.grow
local writeRun, readRun = l.writeRun, l.readRun
local pool: {Writer}, kept = {}, 0
local caches: {[string]: {[any]: Op}} = {
	Nested = setmetatable({}, { __mode = "k" }) :: any,
	Flat = setmetatable({}, { __mode = "k" }) :: any
}

-- [[ Scratch ]]
-- Pooled rather than shared: custom sanitizers may serialize, or yield, halfway
function this.acquire(clean: boolean): Writer
	local w = pool[kept]
	if not w then return { b = buffer.create(SCRATCH), cap = SCRATCH, clean = clean } end
	pool[kept] = nil
	kept -= 1
	w.clean = clean
	return w
end

function this.release(w: Writer)
	if w.cap > MAX_KEPT or kept >= 8 then return end
	kept += 1
	pool[kept] = w
end

this.HEADER = HEADER
function this.writeHeader(b: buffer, offset: number, variant: number, mode: t.Mode)
	buffer.writeu8(b, offset, HEADER -1)
	buffer.writeu8(b, offset +1, variant)
	buffer.writeu8(b, offset +2, ENGINE)
	buffer.writeu8(b, offset +3, e.Mode[mode :: any] :: any)
	buffer.writeu8(b, offset +4, 255)
end

function this.header(w: Writer, offset: number, variant: number, mode: t.Mode): number
	this.writeHeader(grow(w, offset, HEADER), offset, variant, mode)
	return offset +HEADER
end

-- [[ Lengths ]]
local function writeNumber(b: buffer, offset: number, value: number): number
	if value < SHORT then
		buffer.writeu8(b, offset, value)
		return offset +1
	end

	buffer.writeu8(b, offset, SHORT)
	if value < MID then
		buffer.writeu16(b, offset +1, value)
		return offset +3
	end
	buffer.writeu16(b, offset +1, MID)
	buffer.writeu32(b, offset +3, value)
	return offset +7
end

local function putNumber(w: Writer, offset: number, value: number): number
	return writeNumber(grow(w, offset, 7), offset, value)
end

local function getNumber(b: buffer, offset: number): (number, number)
	local value = buffer.readu8(b, offset)
	if value < SHORT then return value, offset +1 end
	value = buffer.readu16(b, offset +1)
	if value < MID then return value, offset +3 end
	return buffer.readu32(b, offset +3), offset +7
end

-- Writes the length of at +1 .. offset into the byte left at `at`, moving the content when it needs more
local function seal(w: Writer, at: number, offset: number): number
	local len = offset -at -1
	if len < SHORT then
		buffer.writeu8(w.b, at, len)
		return offset
	end

	local extra = if len < MID then 2 else 6
	local b = grow(w, offset, extra)
	buffer.copy(b, at +1 +extra, b, at +1, len)
	writeNumber(b, at, len)
	return offset +extra
end

-- [[ Ops ]]
function this.put(op: Op, w: Writer, offset: number, value: any): number
	if op.put then return op.put(w, offset, value) end

	local size = op.wsize :: number;
	(op.write :: any)(grow(w, offset, size), offset, value)
	return offset +size
end

-- ctx: { Lenient = true } skips fields this schema doesn't know, and sets ctx.Partial
function this.get(op: Op, b: buffer, offset: number, stop: number, clean: boolean, ctx: any?): (any, number)
	if op.get then return op.get(b, offset, stop, clean, ctx) end
	return (op.read :: any)(b, offset), offset +op.rsize :: number
end

-- An embedded schema: byte length, then a whole payload with its own header
local function schemaOp(options: any, mode: t.Mode): Op
	local schema = options.Schema
	local base = schema._base or schema
	local ser: any = if options.SerOptions then table.clone(options.SerOptions) else {}
	ser.Mode = mode

	-- SkipSanitize nil follows the parent: w.clean / clean are false only when nothing above sanitizes
	local own, engine = ser.SkipSanitize, ser.Engine or ENGINE
	local loaded = table.clone(ser)
	loaded.SkipSanitize = true

	-- Nobody else holds these values, see the modes of Schema/Sanitizer
	local writing, reading = table.clone(ser), table.clone(ser)
	writing._mode, reading._mode = "Lazy", "Own"

	local function logicOf(variant: number): t.Schematized
		return base._cache[variant] or schema:Logic({ Variant = variant })
	end

	return { put = function(w, offset, value)
		if ser.Compress then error("Schema compression in sub-schema, highly unreliable.") end
		local at = offset
		offset += 1

		if engine ~= ENGINE then
			local b = schema:Serialize(value, if w.clean or own ~= false then loaded else ser)
			local len = buffer.len(b)
			buffer.copy(grow(w, at, 1 +len), offset, b)
			return seal(w, at, offset +len)
		end

		local clean = w.clean
		if not clean and own == false then
			value = schema:Load(value, writing)
			w.clean = true -- It went through its own embedded schemas as well
		end

		grow(w, at, 1)
		local variant = ser.Variant or #base._variants
		offset = this.header(w, offset, variant, mode)
		offset = this.put(this.compile(logicOf(variant), mode), w, offset, value)

		w.clean = clean
		return seal(w, at, offset)

	end, get = function(b, offset, stop, clean, ctx)
		local len, start = getNumber(b, offset)
		local finish = start +len
		if finish > stop then error("Corrupted payload: schema out of bounds") end

		local variant = buffer.readu8(b, start +1)
		local sameEngine = buffer.readu8(b, start) == HEADER -1
			and buffer.readu8(b, start +2) == ENGINE
			and buffer.readu8(b, start +4) == 255

		-- Other engines and older variants take the long way, which migrates
		if not sameEngine or variant ~= (ser.Variant or #base._variants) then
			local sub = buffer.create(len)
			buffer.copy(sub, 0, b, start, len)
			local opts = if clean or own ~= false then loaded else ser
			if not ctx then return schema:Load(sub, opts), finish end

			local lenient = table.clone(opts)
			lenient._ctx = ctx -- Read only: skip what this server doesn't know, the caller freezes the root
			return schema:Load(sub, lenient), finish
		end

		local written = e.Mode[buffer.readu8(b, start +3) :: any] :: any
		if not written then error("Corrupted payload: unknown mode") end

		local value, at = this.get(this.compile(logicOf(variant), written),
			b, start +HEADER, finish, clean or own == false, ctx)

		if at > finish then error("Corrupted payload: schema overrun") end
		if at < finish then e.newer(`{finish -at} bytes of an embedded schema this server doesn't know`) end
		if not clean and own == false then value = schema:Load(value, reading) end
		return value, finish
	end }
end

local function entryOp(type_: any, options: any?, mode: t.Mode): Op
	if type(type_) ~= "string" then return this.compile(type_, mode) end
	if type_ == "schema" then return schemaOp(options, mode) end
	return l.compile(type_, options)
end

local function listOp(logic: t.SchematizedList, mode: t.Mode): Op
	local op = entryOp(logic.type, logic.options, mode)
	local wsize, write, put = op.wsize, op.write :: any, op.put :: any
	local rsize, read, get = op.rsize, op.read :: any, op.get :: any

	-- A count, then the items: no byte length, even Nested. Items that can gain fields (dicts, tuples, schemas)
	-- carry their own, so an older schema still skips what it doesn't know
	return { put = function(w, offset, list: {any})
		local count = #list
		offset = putNumber(w, offset, count)

		if wsize then
			local b = grow(w, offset, count *wsize)
			for i = 1, count do
				write(b, offset, list[i])
				offset += wsize
			end
			return offset
		end

		for i = 1, count do
			offset = put(w, offset, list[i])
		end
		return offset

	end, get = function(b, offset, stop, clean, ctx)
		local count
		count, offset = getNumber(b, offset)

		-- A forged count must not allocate or loop more than the payload can hold
		if count > MID and count > stop -offset or rsize and offset +count *rsize > stop then
			error("Corrupted payload: list out of bounds")
		end

		local list = table.create(math.min(count, stop -offset))
		if rsize then
			for i = 1, count do
				list[i] = read(b, offset)
				offset += rsize
			end
			return list, offset
		end

		for i = 1, count do
			list[i], offset = get(b, offset, stop, clean, ctx)
		end
		if offset > stop then error("Corrupted payload: list overrun") end
		return list, offset
	end }
end

local function dictOp(logic: t.SchematizedDict, mode: t.Mode): Op
	local nested = mode == "Nested"
	local tot = #logic
	local last = tot -- Nested leaves out the removed fields that end the dict
	if nested then
		while last > 0 and rm.removed(logic[last]) do last -= 1 end
	end

	-- false marks the direction a field doesn't use: arrays without holes stay arrays
	local keys, shape, removes = table.create(tot), {}, false
	local wsizes: {any}, writes: {any}, puts: {any} = table.create(tot), table.create(tot), table.create(tot)
	local rsizes: {any}, reads: {any}, gets: {any} = table.create(tot), table.create(tot), table.create(tot)
	-- From each field: the last one and the bytes of the fixed ones in a row, 0 for a dynamic one
	local wends, wruns, rends, rruns = table.create(tot, 0), table.create(tot, 0), table.create(tot, 0), table.create(tot, 0)
	local wcodes, rcodes = table.create(tot, 0), table.create(tot, 0)
	local wsize: number?, rsize: number? = 0, 0

	for i = 1, tot do
		local entry = logic[i]
		local op = entryOp(entry.type, entry.options, mode)
		local write: any, put: any = op.write or false, op.put or false

		if rm.removed(entry) then
			local value = if i <= last then rm.value(entry) else nil
			if write then write = function(b, offset) (op.write :: any)(b, offset, value) end end
			if put then put = function(w, offset) return (op.put :: any)(w, offset, value) end end
			keys[i], removes = REMOVED, true
		else
			keys[i], shape[entry.key] = entry.key, true
		end

		wsizes[i], writes[i], puts[i] = op.wsize or false, write, put
		rsizes[i], reads[i], gets[i] = op.rsize or false, op.read or false, op.get or false
		wcodes[i], rcodes[i] = l.WRITES[write] or 0, l.READS[op.read or false] or 0
		if i <= last then wsize = wsize and op.wsize and wsize +op.wsize end
		rsize = rsize and op.rsize and rsize +op.rsize
	end
	for i = tot, 1, -1 do
		if i <= last and wsizes[i] then
			local more = i < last and wsizes[i +1]
			wends[i], wruns[i] = if more then wends[i +1] else i, wsizes[i] +(if more then wruns[i +1] else 0)
		end
		if rsizes[i] then
			local more = i < tot and rsizes[i +1]
			rends[i], rruns[i] = if more then rends[i +1] else i, rsizes[i] +(if more then rruns[i +1] else 0)
		end
	end
	local writing: l.Run = { keys = keys, codes = l.codes(wcodes), sizes = wsizes, calls = writes }
	local reading: l.Run = { keys = keys, codes = l.codes(rcodes), sizes = rsizes, calls = reads }

	local this: Op = {}
	if wsize and (not nested or wsize < SHORT) then
		local body = wsize :: number
		this.wsize = if nested then body +1 else body

		this.write = function(b, offset, data: {[any]: any})
			if nested then
				buffer.writeu8(b, offset, body)
				offset += 1
			end
			writeRun(writing, 1, last, b, offset, data)
		end
	else
		this.put = function(w, offset, data: {[any]: any})
			local at = offset
			if nested then
				grow(w, offset, 1)
				offset += 1
			end

			local i = 1
			while i <= last do
				local stop = wends[i]
				if stop > 0 then
					offset = writeRun(writing, i, stop, grow(w, offset, wruns[i]), offset, data)
					i = stop +1
				else
					offset = puts[i](w, offset, data[keys[i]])
					i += 1
				end
			end
			return if nested then seal(w, at, offset) else offset
		end
	end

	if nested then
		this.get = function(b, offset, stop, clean, ctx)
			local len
			len, offset = getNumber(b, offset)
			local finish = offset +len
			if finish > stop then error("Corrupted payload: dict out of bounds") end

			local data: {[any]: any} = table.clone(shape) -- Right size from the start
			local i = 1
			while i <= tot do
				if offset >= finish then -- Written before these fields existed
					for j = i, tot do data[keys[j]] = nil end
					break
				end

				local last = rends[i]
				if last > 0 then
					if offset +rruns[i] > finish then last = i end -- Some of the row may be missing: one at a time
					offset = readRun(reading, i, last, b, offset, data)
					i = last +1
				else
					data[keys[i]], offset = gets[i](b, offset, finish, clean, ctx)
					i += 1
				end
			end

			if offset > finish then error("Corrupted payload: dict overrun") end
			if offset < finish then -- Fields this schema doesn't know
				if not ctx or not ctx.Lenient then e.newer(`{finish -offset} bytes of fields this schema doesn't know`) end
				(ctx :: any).Partial = true
			end
			if removes then data[REMOVED] = nil end
			return data, finish
		end

	elseif rsize then
		this.rsize = rsize
		this.read = function(b, offset)
			local data: {[any]: any} = table.clone(shape)
			readRun(reading, 1, tot, b, offset, data)
			if removes then data[REMOVED] = nil end
			return data
		end
	else
		this.get = function(b, offset, stop, clean, ctx)
			local data: {[any]: any} = table.clone(shape)
			local i = 1
			while i <= tot do
				local last = rends[i]
				if last > 0 then
					offset = readRun(reading, i, last, b, offset, data)
					i = last +1
				else
					data[keys[i]], offset = gets[i](b, offset, stop, clean, ctx)
					i += 1
				end
			end
			if removes then data[REMOVED] = nil end
			return data, offset
		end
	end
	return this
end

-- [[ Patches ]]
-- One bit for each field that is not removed, in order, then the fields whose bit is set. Always the same layout:
-- the mode is only for the fields that are whole
local BITS = { 1, 2, 4, 8, 16, 32, 64, 128 }
local patches: {[string]: {[any]: Op}} = {
	Nested = setmetatable({}, { __mode = "k" }) :: any,
	Flat = setmetatable({}, { __mode = "k" }) :: any
}

local function patchOp(logic: t.SchematizedDict, mode: t.Mode): Op
	local keys: {any}, writes: {any}, wsizes: {any}, puts: {any} = {}, {}, {}, {}
	local reads: {any}, rsizes: {any}, gets: {any} = {}, {}, {}

	for _, entry: any in ipairs(logic :: any) do
		if rm.removed(entry) then continue end
		local op = if e.patchable(entry) then this.compilePatch(entry.type, mode) else entryOp(entry.type, entry.options, mode)
		table.insert(keys, entry.key)
		table.insert(writes, op.write or false)
		table.insert(wsizes, op.wsize or false)
		table.insert(puts, op.put or false)
		table.insert(reads, op.read or false)
		table.insert(rsizes, op.rsize or false)
		table.insert(gets, op.get or false)
	end

	local tot = #keys
	local bytes = math.ceil(tot /8)
	local unused = 2 ^((tot -1) %8 +1) -- The last byte is always under this

	return { put = function(w, offset, data: {[any]: any})
		local at = offset
		offset += bytes
		grow(w, at, bytes)

		local mask, bit = 0, 1
		for i = 1, tot do
			local value = data[keys[i]]
			if value ~= nil then
				mask += BITS[bit]
				local size = wsizes[i]
				if size then
					writes[i](grow(w, offset, size), offset, value)
					offset += size
				else
					offset = puts[i](w, offset, value)
				end
			end

			if bit == 8 or i == tot then
				buffer.writeu8(w.b, at, mask)
				at += 1
				mask, bit = 0, 1
			else
				bit += 1
			end
		end
		return offset

	end, get = function(b, offset, stop, clean, ctx)
		local at = offset
		offset += bytes
		if offset > stop then error("Corrupted payload: patch out of bounds") end
		if tot > 0 and buffer.readu8(b, offset -1) >= unused then error("Corrupted payload: unknown field in a patch") end

		local data: {[any]: any} = {}
		for first = 1, tot, 8 do
			local mask = buffer.readu8(b, at)
			at += 1

			local i = first
			while mask > 0 do
				if mask %2 == 1 then
					local size = rsizes[i]
					if size then
						if offset +size > stop then error("Corrupted payload: patch out of bounds") end
						data[keys[i]] = reads[i](b, offset)
						offset += size
					else
						data[keys[i]], offset = gets[i](b, offset, stop, clean, ctx)
					end
				end
				mask //= 2
				i += 1
			end
		end
		return data, offset
	end }
end

function this.compilePatch(logic: t.SchematizedDict, mode: t.Mode): Op
	local cache = patches[mode]
	local found = cache[logic]
	if found then return found end

	local op = patchOp(logic, mode)
	cache[logic] = op
	return op
end

function this.compile(logic: t.Schematized, mode: t.Mode): Op
	local cache = caches[mode]
	local found = cache[logic]
	if found then return found end

	local op = if (logic :: any).type then
		listOp(logic :: t.SchematizedList, mode) else
		dictOp(logic :: t.SchematizedDict, mode)

	cache[logic] = op
	return op
end

return this
