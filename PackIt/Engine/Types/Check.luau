--!strict
--!native

-- Compiles a field into check(value) -> value, with the options already resolved.
-- It only answers right away when the value is surely fine: anything else goes through
-- Entry:Sanitize, which stays the only place that converts values and writes errors

local e = require("../Enums")
local t = require("./Type")

type Check = (value: any) -> any
type Maker = (options: any, size: string, slow: Check, name: string) -> Check?

local this, makers = {}, {} :: {[string]: Maker}

local F32_MAX = 3.4e38 -- Just under the biggest f32
local F16_MAX = 65504
local F32_MIN = 2 ^-126 -- Below it f32 loses precision

local function limits(size: string, signed: boolean): (number, number)
	local int = e.Limits.Int[size]
	if signed then return int.min, int.max end
	return 0, e.Limits.Uint[size]
end

-- Types told apart by typeof alone
local function typed(name: string): Maker
	return function(options, size, slow)
		return function(value)
			if typeof(value) == name then return value end
			return slow(value)
		end
	end
end

local function sized(name: string, len: (value: any) -> number): Maker
	return function(options, size, slow)
		local max = e.Limits.Uint[size]
		return function(value)
			if type(value) == name and len(value) <= max then return value end
			return slow(value)
		end
	end
end

local function integer(signed: boolean): Maker
	return function(options, size, slow)
		local min, max = limits(size, signed)
		local round = options.Round

		if not round then
			return function(value)
				if type(value) == "number" and value >= min
					and value <= max and value %1 == 0 then return value end
				return slow(value)
			end
		end

		return function(value)
			if type(value) == "number" then
				local steps = math.round(value /round)
				if steps >= min and steps <= max then return value end
			end
			return slow(value)
		end
	end
end

local function decimal(options: any, size: string, slow: Check): Check?
	if size ~= "WORD" and size ~= "DWORD" and size ~= "QWORD" then return nil end
	local max = if size == "WORD" then F16_MAX elseif size == "DWORD" then F32_MAX else math.huge
	local min = if size == "DWORD" then F32_MIN else 0
	local round = options.Round

	return function(value)
		if type(value) == "number" then
			local abs = math.abs(if round then math.round(value /round) else value)
			if abs < max and (abs >= min or abs == 0) then return value end
		end
		return slow(value)
	end
end

local function integerVector(name: string, signed: boolean): Maker
	return function(options, size, slow)
		local min, max = limits(size, signed)
		local round = options.Round
		local is3 = name == "Vector3"

		return function(value)
			if typeof(value) ~= name then return slow(value) end
			local x, y, z = value.X, value.Y, if is3 then value.Z else 0

			if round then
				x, y, z = math.round(x /round), math.round(y /round), math.round(z /round)
			elseif x %1 ~= 0 or y %1 ~= 0 or z %1 ~= 0 then
				return slow(value)
			end

			if x >= min and x <= max and y >= min and y <= max
				and z >= min and z <= max then return value end
			return slow(value)
		end
	end
end

local function decimalVector(name: string): Maker
	return function(options, size, slow)
		if options.Round or size ~= "WORD" and size ~= "DWORD" and size ~= "QWORD" then return nil end
		local is3 = name == "Vector3"
		
		if size == "WORD" then
			return function(value)
				if typeof(value) ~= name then return slow(value) end
				local x, y, z = value.X, value.Y, if is3 then value.Z else 0
				if math.abs(x) < F16_MAX and math.abs(y) < F16_MAX and math.abs(z) < F16_MAX then return value end
				return slow(value)
			end
		end

		return function(value) -- Components already are f32, only inf and nan are left
			if typeof(value) ~= name then return slow(value) end
			local x, y, z = value.X, value.Y, if is3 then value.Z else 0
			if x -x == 0 and y -y == 0 and z -z == 0 then return value end
			return slow(value)
		end
	end
end

makers.int, makers.uint = integer(true), integer(false)
makers.float, makers.number = decimal, decimal
makers.buffer = sized("buffer", buffer.len)
makers.brickcolor, makers.bool = typed("BrickColor"), typed("boolean")

makers.intVec3, makers.uintVec3 = integerVector("Vector3", true), integerVector("Vector3", false)
makers.intVec2, makers.uintVec2 = integerVector("Vector2", true), integerVector("Vector2", false)
makers.floatVec3, makers.numberVec3 = decimalVector("Vector3"), decimalVector("Vector3")
makers.floatVec2, makers.numberVec2 = decimalVector("Vector2"), decimalVector("Vector2")

function makers.varchar(options, size, slow)
	local max = e.Limits.Uint[size]
	return function(value)
		if type(value) == "string" and #value <= max then return value end
		return slow(value)
	end
end

function makers.angle(options, size, slow)
	return function(value)
		if type(value) == "number" and value -value == 0 then return value end
		return slow(value)
	end
end

local function finiteCFrame(options, size, slow)
	return function(value)
		if typeof(value) ~= "CFrame" then return slow(value) end
		local x, y, z, a, b, c, d, e, f, g, h, i = value:GetComponents()
		if (x +y +z +a +b +c +d +e +f +g +h +i) *0 == 0 then return value end -- nan if any is nan or inf
		return slow(value)
	end
end

makers.cframe, makers.lcframe, makers.qcframe = finiteCFrame, finiteCFrame, finiteCFrame

function makers.color3(options, size, slow)
	if options.Round then return nil end
	return typed("Color3")(options, size, slow, "color3")
end

function makers.id(options, size, slow)
	if size ~= "QWORD" or options.Round then return nil end
	return function(value)
		if type(value) == "number" and value >= 0 and value < math.huge
			and value %1 == 0 then return value end
		return slow(value)
	end
end

function makers.char(options, size, slow)
	local max = options.Length
	if type(max) ~= "number" then return nil end
	return function(value)
		if type(value) == "string" and string.len(value) <= max then return value end
		return slow(value)
	end
end

function makers.enum(options, size, slow)
	local values: any, max = options.Values, e.Limits.Uint[size]
	local valid: {[any]: boolean} = {}

	if typeof(values) == "Enum" then
		for _, v: any in values:GetEnumItems() do
			if v.Value > max then return nil end
			valid[v], valid[v.Name], valid[v.Value] = true, true, true
		end

	elseif type(values) == "table" then
		for i, v: any in values do
			if type(i) ~= "number" or i > max then return nil end
			valid[i], valid[v] = true, true
			if typeof(v) == "EnumItem" then valid[v.Name], valid[v.Value] = true, true end
		end
	else
		return nil
	end

	return function(value)
		if value ~= nil and valid[value] then return value end
		return slow(value)
	end
end

local BIGGEST = 2 ^1023 *(2 -2 ^-52) -- The last number before inf

-- Integers without Round: the range, when nothing else is checked
function this.range(entry: t.Entry, options: any): (number?, number?)
	local size = options.Size or e.Sizes[(entry :: any)._def]
	if entry.name == "id" and size == "QWORD" and not options.Round then return 0, BIGGEST end
	if entry.name ~= "uint" and entry.name ~= "int" or options.Round or not e.Limits.Uint[size] then return nil, nil end
	return limits(size, entry.name == "int")
end

-- Whether Engine 2 can't read a value that the check refuses: any byte is good
function this.sure(entry: t.Entry, options: any): boolean
	if entry.name == "bool" then return true end
	if entry.name == "varchar" or entry.name == "buffer" then return e.Limits.Uint[options.Size or e.Sizes[(entry :: any)._def]] ~= nil end
	return entry.name ~= "id" and (this.range(entry, options)) ~= nil -- 8 bytes can hold decimals, nan and inf
end

-- Returns nil for types that take any value (auto)
function this.compile(entry: t.Entry, options: any): Check?
	if not (entry :: any)._san then return nil end
	local slow = entry:Sanitizer(options)

	local maker = makers[entry.name]
	local size = options.Size or e.Sizes[(entry :: any)._def]
	local round = options.Round

	if not maker or not e.Limits.Uint[size]
		or round and (type(round) ~= "number" or not (round > 0) or round == math.huge) then
		return slow
	end
	return maker(options, size, slow, entry.name) or slow
end

return this
