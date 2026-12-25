--!strict
--!native

local this = {}

-- Sizes
export type ByteSize = "BYTE"
export type WordSize = "WORD"
export type NoneSize = "NONE"
export type DWordSize = "DWORD"
export type QWordSize = "QWORD"
export type TriByteSize = "TRIBYTE"

local sizes = {}
local str_to_size: {[string]: number} = {}

str_to_size.NONE = 0
str_to_size.BYTE = 1
str_to_size.WORD = str_to_size.BYTE *2
str_to_size.DWORD = str_to_size.WORD *2
str_to_size.QWORD = str_to_size.DWORD *2
str_to_size.TRIBYTE = str_to_size.BYTE *3

sizes[str_to_size.NONE] = "NONE"
sizes[str_to_size.BYTE] = "BYTE"
sizes[str_to_size.WORD] = "WORD"
sizes[str_to_size.DWORD] = "DWORD"
sizes[str_to_size.QWORD] = "QWORD"
sizes[str_to_size.TRIBYTE] = "TRIBYTE"

-- Type checker skill issues
sizes.NONE = str_to_size.NONE
sizes.BYTE = str_to_size.BYTE
sizes.WORD = str_to_size.WORD
sizes.DWORD = str_to_size.DWORD
sizes.QWORD = str_to_size.QWORD
sizes.TRIBYTE = str_to_size.TRIBYTE
this.Sizes = sizes

-- Mode
export type Mode = "Flat" | "Nested"
local mode = { "Flat", "Nested" }
local str_to_mode: {[string]: number} = {}

str_to_mode.Flat = 1
str_to_mode.Nested = 2

mode.Flat = str_to_mode.Flat
mode.Nested = str_to_mode.Nested
this.Mode = mode

-- Sanitizers: (value, type name, options, tag) -> a replacement value, or nothing to keep it
export type Sanitizer = (any, any, any, any?) -> ...any
local sanitizers: {[string]: Sanitizer} = {}
local DWORD_BUFFER = buffer.create(sizes.DWORD)

local function uint_limit(size: number)
	return 2 ^(size *8) -1
end

local function int_limit(size: number)
	local limit: number = 2 ^((size *8) - 1)
	return { min = -limit, max = limit -1 }
end

local UINT_LIMITS = {
	NONE = uint_limit(sizes.NONE),
	BYTE = uint_limit(sizes.BYTE),
	WORD = uint_limit(sizes.WORD),
	DWORD = uint_limit(sizes.DWORD),
	QWORD = uint_limit(sizes.QWORD),
	TRIBYTE = uint_limit(sizes.TRIBYTE)
}

local INT_LIMITS = {
	NONE = int_limit(sizes.NONE),
	BYTE = int_limit(sizes.BYTE),
	WORD = int_limit(sizes.WORD),
	DWORD = int_limit(sizes.DWORD),
	QWORD = int_limit(sizes.QWORD),
	TRIBYTE = int_limit(sizes.TRIBYTE)
}

this.Limits = { Uint = UINT_LIMITS, Int = INT_LIMITS }

sanitizers.BOOL = function(v)
	if type(v) == "number" then
		return v > 0
	end
	
	return not not v
end

sanitizers.IS_INT = function(v: number)
	if v %1 == 0 then return end
	error(`Value {v} is not an integer`)
end

sanitizers.IS_SCHEMA = function(v)
	if type(v) ~= "table" or (not v._variants and not v._base) then
		error(`Value {v} is not a schema`) end
end

sanitizers.IS_NUMBER = function(v)
	if type(v) ~= "number" then error(`Value {v} is not a number`) end
end

sanitizers.IS_FINITE = function(v)
	if not math.isfinite(v) then error(`Value {v} is not finite`) end
end

sanitizers.IS_STRING = function(v)
	if type(v) ~= "string" then error(`Value {v} is not a string`) end
end

sanitizers.IS_POSITIVE = function(v)
	if v < 0 then error(`Value {v} is not positive`) end
end

sanitizers.IS_BUFFER = function(v)
	if type(v) ~= "buffer" then error(`Value {v} is not a buffer`) end
end

sanitizers.IS_CFRAME = function(v)
	if typeof(v) ~= "CFrame" then error(`Value {v} is not a CFrame`) end
end

sanitizers.IS_FINITE_CFRAME = function(v: CFrame)
	for _, n in { v:GetComponents() } do
		if not math.isfinite(n) then error(`Value {v} is not finite`) end
	end
end

sanitizers.IS_COLOR3 = function(v)
	if typeof(v) ~= "Color3" then error(`Value {v} is not a Color3`) end
end

sanitizers.IS_BRICKCOLOR = function(v)
	if typeof(v) ~= "BrickColor" then error(`Value {v} is not a BrickColor`) end
end

sanitizers.IS_BITS = function(v: {any})
	if typeof(v) ~= "table" then error(`Value {v} is not a number`) end
	for i, b in v do
		if type(b) == "number" then
			v[i] = if b > 0 then true else b
		else
			v[i] = not not b
		end
	end
end

local function invalidEnum(v, opt: {[string]: any})
	if v == "Enum" then
		error(`Missing default value to generate template at enum {opt.Values}`)
	end
	
	error(`Value {v} is not a valid enum for {opt.Values}`)
end

-- Walking GetEnumItems for every value was most of the sanitize time
local enumInfo: {[Enum]: { max: number, values: {[any]: boolean} }} = {}
local function getEnumInfo(enum: Enum)
	local found = enumInfo[enum]
	if found then return found end

	local info = { max = 0, values = {} :: {[any]: boolean} }
	for _, v: any in enum:GetEnumItems() do
		info.max = math.max(info.max, v.Value)
		info.values[v.Value], info.values[v.Name] = true, true
	end
	enumInfo[enum] = info
	return info
end

sanitizers.IS_ENUM = function(v: EnumItem|string|number, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	local et = typeof(v)
	
	if et ~= "EnumItem" and et ~= "string" and et ~= "number" then
		error(`Value {v} is not an valid enum type`) end
	
	local name = v
	if et == "EnumItem" then
		name = (v :: EnumItem).Name
	end
	
	local max = UINT_LIMITS[size]
	local t = typeof(opt.Values)
	
	if t == "Enum" then
		local info = getEnumInfo(opt.Values)
		if not info.values[name] and (et == "number"
			or not (opt.Values :: any):FromName(name)) then -- Legacy names
			invalidEnum(v, opt)
		end
		
		if info.max > max then
			error(`Enum {opt.Values} count size out of range for {size} ENUM`)
		end
		
	elseif t == "table" then	
		for i, v in opt.Values do
			if i > max then
				error(`Enum {opt.Values} count size out of range for {size} ENUM`)	
			end
			
			if typeof(v) == "EnumItem" then
				if v.Name == name or v.Value == name then return end
			else
				if v == name then return end
			end
		end
		
		if et == "number" then
			if opt.Values[v] then return end
			invalidEnum(v, opt)
		end
		
		invalidEnum(v, opt)
	else
		error("This type has an invalid enum")
	end
end

sanitizers.HAS_SIZE = function(v, t, opt: {[string]: any})
	if not opt.Size then error("This type has no specified size") end
	if not str_to_size[opt.Size] then error("This type has an invalid size") end
end

sanitizers.HAS_UINT_SIZE = function(v, t, opt: {[string]: any}, tag)
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	if type(v) ~= "number" then error(`Value {v} is not a number`) end
	if v % 1 ~= 0 then error(`Value {v} is not an integer`) end
	if v < 0 then error(`Value {v} is not positive`) end
	if not math.isfinite(v) then error(`Value {v} is not finite`) end

	if v > UINT_LIMITS[size] then 
		error(`Value {v} out of range for {opt.Size} {tag or "UINT"}`) end
end

sanitizers.HAS_INT_SIZE = function(v, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	if type(v) ~= "number" then error(`Value {v} is not a number`) end
	if v % 1 ~= 0 then error(`Value {v} is not an integer`) end
	if not math.isfinite(v) then error(`Value {v} is not finite`) end

	local limit = INT_LIMITS[size]
	if v < limit.min or v > limit.max then 
		error(`Value {v} out of range for {opt.Size} INT`) end
end

-- Whether v fits a DWORD float: rounding to the nearest f32 is fine (any double that isn't a binary fraction
-- rounds, e.g. .7), only overflow (inf) and precision lost past rounding (subnormals, underflow to 0) are refused
local F32_EPS = 2^-23 -- Twice the max relative rounding error of a normal f32
local function f32(v: number): boolean
	buffer.writef32(DWORD_BUFFER, 0, v)
	local r = buffer.readf32(DWORD_BUFFER, 0)
	if not math.isfinite(r) then return false end
	return math.abs(r -v) <= math.abs(v) *F32_EPS
end

-- Whether v fits a float of this size. A WORD only has a limit: it rounds what is smaller
local F16_LIMIT = 65520
local function fits(v: number, size: string): boolean
	if size == "DWORD" then return f32(v) end
	return math.abs(v) < F16_LIMIT
end

sanitizers.HAS_NUMBER_SIZE = function(v, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	if type(v) ~= "number" then error(`Value {v} is not a number`) end
	
	if not math.isfinite(v) then return end
	
	if size == "DWORD" or size == "WORD" then
		if not fits(v, size) then
			error(`Value {v} out of range for {size} FLOAT`)
		end
		
	elseif size ~= "QWORD" then
		error(`Size {size} is not supported for FLOAT`)
	end
end

sanitizers.HAS_FLOAT_SIZE = function(v, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	if type(v) ~= "number" then error(`Value {v} is not a number`) end
	if not math.isfinite(v) then error(`Value {v} is not finite`) end

	if size == "DWORD" or size == "WORD" then
		if not fits(v, size) then
			error(`Value {v} out of range for {size} FLOAT`)
		end
	elseif size ~= "QWORD" then
		error(`Size {size} is not supported for FLOAT`)
	end
end

sanitizers.HAS_CHAR_SIZE = function(v: string, t, opt: {[string]: any})
	if not opt.Length then error("This type has no specified Length") end
	if type(v) ~= "string" then error(`Value {v} is not a string`) end

	if string.len(v) > opt.Length then
		error(`String {v} is too long for {opt.Length} CHAR`) end
end

sanitizers.HAS_STRING_SIZE = function(v: string, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	if type(v) ~= "string" then error(`Value {v} is not a string`) end

	local length = string.len(v)
	if length > UINT_LIMITS[size] then
		error(`Value {length} out of range for {size} VARCHAR`)
	end
end

sanitizers.HAS_BUFFER_SIZE = function(v: buffer, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	if type(v) ~= "buffer" then error(`Value {v} is not a buffer`) end

	local length = buffer.len(v)
	if length > UINT_LIMITS[size] then
		error(`Value {length} out of range for {size} BUFFER`)
	end
end

sanitizers.HAS_UINT_VEC_SIZE = function(v: Vector2|Vector3, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	local max = UINT_LIMITS[size]
	local x, y = v.X, v.Y
	if type(x) ~= "number" then error(`Value {x} is not a number`) end
	if x % 1 ~= 0 then error(`Value {x} is not an integer`) end
	if x < 0 then error(`Value {x} is not positive`) end
	if not math.isfinite(x) then error(`Value {x} is not finite`) end
	if x > max then error(`Value {x} out of range for {size} UINT`) end
	if type(y) ~= "number" then error(`Value {y} is not a number`) end
	if y % 1 ~= 0 then error(`Value {y} is not an integer`) end
	if y < 0 then error(`Value {y} is not positive`) end
	if not math.isfinite(y) then error(`Value {y} is not finite`) end
	if y > max then error(`Value {y} out of range for {size} UINT`) end
	if typeof(v) == "Vector3" then
		local z = v.Z
		if type(z) ~= "number" then error(`Value {z} is not a number`) end
		if z % 1 ~= 0 then error(`Value {z} is not an integer`) end
		if z < 0 then error(`Value {z} is not positive`) end
		if not math.isfinite(z) then error(`Value {z} is not finite`) end
		if z > max then error(`Value {z} out of range for {size} UINT`) end
	end
end

sanitizers.HAS_INT_VEC_SIZE = function(v: Vector2|Vector3, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	local limit = INT_LIMITS[size]
	local x, y = v.X, v.Y
	if type(x) ~= "number" then error(`Value {x} is not a number`) end
	if x % 1 ~= 0 then error(`Value {x} is not an integer`) end
	if not math.isfinite(x) then error(`Value {x} is not finite`) end
	if x < limit.min or x > limit.max then error(`Value {x} out of range for {size} INT`) end
	if type(y) ~= "number" then error(`Value {y} is not a number`) end
	if y % 1 ~= 0 then error(`Value {y} is not an integer`) end
	if not math.isfinite(y) then error(`Value {y} is not finite`) end
	if y < limit.min or y > limit.max then error(`Value {y} out of range for {size} INT`) end
	if typeof(v) == "Vector3" then
		local z = v.Z
		if type(z) ~= "number" then error(`Value {z} is not a number`) end
		if z % 1 ~= 0 then error(`Value {z} is not an integer`) end
		if not math.isfinite(z) then error(`Value {z} is not finite`) end
		if z < limit.min or z > limit.max then error(`Value {z} out of range for {size} INT`) end
	end
end

sanitizers.HAS_NUMBER_VEC_SIZE = function(v: Vector2|Vector3, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	local x, y = v.X, v.Y
	if type(x) ~= "number" then error(`Value {x} is not a number`) end
	if math.isfinite(x) and (size == "DWORD" or size == "WORD") then
		if not fits(x, size) then error(`Value {x} out of range for {size} FLOAT`) end
	elseif size ~= "QWORD" and math.isfinite(x) then
		error(`Size {size} is not supported for FLOAT`)
	end
	if type(y) ~= "number" then error(`Value {y} is not a number`) end
	if math.isfinite(y) and (size == "DWORD" or size == "WORD") then
		if not fits(y, size) then error(`Value {y} out of range for {size} FLOAT`) end
	elseif size ~= "QWORD" and math.isfinite(y) then
		error(`Size {size} is not supported for FLOAT`)
	end
	if typeof(v) == "Vector3" then
		local z = v.Z
		if type(z) ~= "number" then error(`Value {z} is not a number`) end
		if math.isfinite(z) and (size == "DWORD" or size == "WORD") then
			if not fits(z, size) then error(`Value {z} out of range for {size} FLOAT`) end
		elseif size ~= "QWORD" and math.isfinite(z) then
			error(`Size {size} is not supported for FLOAT`)
		end
	end
end

sanitizers.HAS_FLOAT_VEC_SIZE = function(v: Vector2|Vector3, t, opt: {[string]: any})
	local size = opt.Size
	if not size then error("This type has no specified size") end
	if not str_to_size[size] then error("This type has an invalid size") end
	local x, y = v.X, v.Y
	if type(x) ~= "number" then error(`Value {x} is not a number`) end
	if not math.isfinite(x) then error(`Value {x} is not finite`) end
	if size == "DWORD" or size == "WORD" then
		if not fits(x, size) then error(`Value {x} out of range for {size} FLOAT`) end
	elseif size ~= "QWORD" then error(`Size {size} is not supported for FLOAT`) end
	if type(y) ~= "number" then error(`Value {y} is not a number`) end
	if not math.isfinite(y) then error(`Value {y} is not finite`) end
	if size == "DWORD" or size == "WORD" then
		if not fits(y, size) then error(`Value {y} out of range for {size} FLOAT`) end
	elseif size ~= "QWORD" then error(`Size {size} is not supported for FLOAT`) end
	if typeof(v) == "Vector3" then
		local z = v.Z
		if type(z) ~= "number" then error(`Value {z} is not a number`) end
		if not math.isfinite(z) then error(`Value {z} is not finite`) end
		if size == "DWORD" or size == "WORD" then
			if not fits(z, size) then error(`Value {z} out of range for {size} FLOAT`) end
		elseif size ~= "QWORD" then error(`Size {size} is not supported for FLOAT`) end
	end
end

this.Sanitizers = sanitizers

-- Round is a positive step, on the types that can store it: numbers, vectors, the position of cframes, auto
local ROUNDS = {}
for _, name in { "int", "uint", "float", "number", "intVec3", "uintVec3", "floatVec3", "numberVec3",
	"intVec2", "uintVec2", "floatVec2", "numberVec2", "cframe", "lcframe", "auto" } do ROUNDS[name] = true end

function this.checkRound(kind: any, options: any?)
	local round = options and options.Round
	if round == nil then return end
	if type(round) ~= "number" or not (round > 0) or round == math.huge then
		error(`Round must be a positive step, got {round}`)
	end
	if not ROUNDS[kind] then error(`Round doesn't work on {kind}`) end
end

-- The options of a field as it is declared: checks Round, and reads the old `Lenght` spelling as `Length`
function this.entryOptions(kind: any, options: any?): any?
	this.checkRound(kind, options)
	if kind == "char" and not (options and (options.Length or options.Lenght)) then
		error("char needs a Length: the number of characters it holds") end
	if not options or options.Lenght == nil then return options end
	local out = table.clone(options)
	if out.Length == nil then out.Length = out.Lenght end
	out.Lenght = nil
	return out
end

-- Whether a patch can hold part of this field: an inline dictionary, unless its own Sanitizers expect all of it
function this.patchable(entry: any): boolean
	return type(entry.type) == "table" and not entry.type.type and entry.schema ~= nil and entry.schema._type == "Dict"
		and not (entry.options and entry.options.Sanitizers)
end

-- Data written by a newer schema or library: refused, so an older server never saves over it.
-- PackIt.isNewer(err) tells these errors apart
this.NEWER = "PackIt newer data:"
function this.newer(msg: string): never
	error(`{this.NEWER} {msg}`, 0)
end

return this
