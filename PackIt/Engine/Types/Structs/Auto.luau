--!strict

local e = require("../../Enums")
local t = require("../Type")
local en: {[string]: any}

local this, parsers = {}, {}
local DWORD_BUFFER = buffer.create(4)

local types, itypes = {
	-- "id" (float),
	-- "enum" (unknown enum),
	
	"bool",
	"bits",
	"char",
	"color3",
	"brickcolor",
	
	"cframe:32", "cframe:64",
	"lcframe:32", "lcframe:64",
	
	"float:32", "float:64",
	"number:32", "number:64",
	"int:8", "int:16", "int:24", "int:32",
	"uint:8", "uint:16", "uint:24", "uint:32",
	
	"buffer:8", "buffer:16", "buffer:24", "buffer:32",
	"varchar:8", "varchar:16", "varchar:24", "varchar:32",
	
	"floatVec2:32", "floatVec2:64",
	"numberVec2:32", "numberVec2:64",
	"intVec2:8", "intVec2:16", "intVec2:24", "intVec2:32",
	"uintVec2:8", "uintVec2:16", "uintVec2:24", "uintVec2:32",
	
	"floatVec3:32", "floatVec3:64",
	"numberVec3:32", "numberVec3:64",
	"intVec3:8", "intVec3:16", "intVec3:24", "intVec3:32",
	"uintVec3:8", "uintVec3:16", "uintVec3:24", "uintVec3:32",
	
}, {}

local uint, int = {
	{ min = 0, max = 2^8 -1, size = 8 },
	{ min = 0, max = 2^16 -1, size = 16 },
	{ min = 0, max = 2^24 -1, size = 24 },
	{ min = 0, max = 2^32 -1, size = 32 }
}, {
	{ min = -2^7, max = 2^7 -1, size = 8 },
	{ min = -2^15, max = 2^15 -1, size = 16 },
	{ min = -2^23, max = 2^23 -1, size = 24 },
	{ min = -2^31, max = 2^31 -1, size = 32 }
}

for i, t in ipairs(types) do itypes[t] = i end
local function parseValues(t: string, parser: (any) -> (string, number), ...: any)
	local type, size = "", -1
	for _, v in ipairs({...}) do
		local t, s = parser(v)
		
		if size <= s then -- From basic to complex data types
			type, size = t, s
		end
	end
	
	return type ..t, size
end

local function minLenght(len: number)
	for _, i in ipairs(uint) do
		if i.min <= len and i.max >= len then
			return i.size
		end
	end
	
	error("Cannot fit value in size ranges, in auto datatype.")
end

local function float(v: number)
	local t = "float"
	if math.isnan(v) or math.isinf(v) then
		t = "number"
	end
	
	buffer.writef32(DWORD_BUFFER, 0, v)
	local f32_val = buffer.readf32(DWORD_BUFFER, 0)
	return t, v == f32_val and 32 or 64
end

function parsers.BrickColor() return "brickcolor" end
function parsers.boolean() return "bool" end
function parsers.Color3() return "color3" end

function parsers.number(v: number)
	if v %1 == 0 then
		if v < 0 then
			for _, i in ipairs(int) do
				if i.min <= v and i.max >= v then
					return `int`, i.size end
			end
		end

		for _, i in ipairs(uint) do
			if i.min <= v and i.max >= v then
				return `uint`, i.size end
		end
	end

	return float(v)
end

function parsers.string(v: string): (string, number?)
	local l = string.len(v)
	-- Cannot map other sizes of char
	-- A char ends at its first \0
	if l == 1 and v ~= "\0" then return "char", nil end
	return "varchar", minLenght(l)
end

function parsers.buffer(v: buffer)
	local l = buffer.len(v)
	return "buffer", minLenght(l)
end

function parsers.table(v: {boolean}): any?
	local c = #v
	
	if c < 1 or c > 8 then return end
	for _, b in v do
		if type(b) ~= "boolean" then return end
	end
	
	return "bits"
end

function parsers.CFrame(v: CFrame)
	local _, size = parseValues("", float, v:GetComponents())
	
	local axis, angle = v:ToAxisAngle()
	local pos = v.Position

	local testCF = CFrame.fromAxisAngle(axis, angle) +v.Position
	local accuracy = v.LookVector:Dot(testCF.LookVector)
	
	if accuracy > 0.99999 then return "lcframe", size end
	return "cframe", size
end

-- One type for every component: picking the last biggest one turned (1, -2) into uints
local function vector(suffix: string, ...: number): (string, number)
	local min, max = math.min(...), math.max(...)
	local whole = true
	for _, v in {...} do
		if v %1 ~= 0 then whole = false break end -- NaN and inf too
	end

	if whole then
		local signed = min < 0
		for _, i in ipairs(if signed then int else uint) do
			if i.min <= min and i.max >= max then
				return (if signed then "int" else "uint") ..suffix, i.size
			end
		end
	end
	return parseValues(suffix, float, ...)
end

function parsers.Vector2(v: Vector2)
	return vector("Vec2", v.X, v.Y)
end

function parsers.Vector3(v: Vector3)
	return vector("Vec3", v.X, v.Y, v.Z)
end

local function getType(t)
	en = en or require("../../../Engine") :: any
	return en.getType(t)
end

local function getValue(t): any?
	if t == "char" then return 1 end
	if t == "enum" then return {} end
	return
end

-- Ids by type, then by size in bits (0 without one): no string to build for every value
local byType: {[string]: {[number]: number}} = {}
for i, name in types do
	local split = string.split(name, ":")
	local sizes = byType[split[1]] or {}
	sizes[tonumber(split[2]) or 0] = i
	byType[split[1]] = sizes
end

local function getId(type: string, size: number?): number
	local sizes = byType[type]
	local id = sizes and sizes[size or 0]
	if not id then error(`Auto does not map this id: {type}:{size or ""}`) end
	return id
end

-- The id of the type a value is written as
function this.classify(value: any): number
	local t = typeof(value)
	local parser = parsers[t]
	
	if not parser then
		error(`Auto does not currently support this type {t}`) end
	
	local type, size = parser(value)
	if not type then
		error(`This value of type: {t} cannot be automatically parsed`) end
	return getId(type, size)
end

-- The type of an id, its size in bytes and its Values / Length
local infos: {[number]: {any}} = {}
function this.info(id: number): (t.Entry, number?, any?)
	local info = infos[id]
	if not info then
		local name = types[id] :: string?
		if not name then error(`Auto doesnt support type id: {id}`) end

		local split = string.split(name, ":")
		local size = tonumber(split[2])
		info = { getType(split[1]), size and size /8, split[1] }
		infos[id] = info
	end
	return info[1], info[2], getValue(info[3])
end

function this.getId(value: any, options: t.ParserOptions): (t.Entry, number)
	local id = this.classify(value)
	local entry, size, v = this.info(id)
	options.size, options.value = size, v
	return entry, id
end

function this.fromId(id: number, options: t.ParserOptions): t.Entry
	local entry, size, v = this.info(id)
	options.size, options.value = size, v
	return entry
end

return this
