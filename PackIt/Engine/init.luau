--!strict
--!native

local EncodingService = game:GetService("EncodingService")
local DEFAULT_THRESHOLD = 128

local c = require("@self/Types/Check")
local rm = require("@self/Blank")
local e = require("@self/Enums")
local t = require("@self/Types")

local f = table.freeze
local this, versions = {}, f({
	require("@self/v1") :: any,
	require("@self/v2") :: any
})

export type UnifiedEntryOptions = t.UnifiedEntryOptions
export type LengthOptions = t.LengthOptions
export type LenghtOptions = t.LengthOptions -- Old spelling
export type Serialization = t.Serialization
export type EntryOptions = t.EntryOptions
export type EnumOptions = t.EnumOptions
export type Sanitizers = t.Sanitizers
export type EntryType = t.EntryType
export type Entry = t.Entry

export type DictData = t.DictData
export type ListData = t.ListData

export type FloatSizes = t.FloatSizes
export type IntSizes = t.IntSizes
export type ByteSize = t.ByteSize
export type Sizes = t.Sizes
export type Data = t.Data

export type SchematizedDict = t.SchematizedDict
export type SchematizedList = t.SchematizedList
export type Schematized = t.Schematized
export type _Versioning = t._Versioning
export type _SerOptions = t._SerOptions
export type SerOptions = t.SerOptions
export type Versioning = t.Versioning
export type SchemaTypes = t.SchemaTypes

export type Header = {
	Compress: number,
	Variant: number,
	Engine: number,
	Mode: number
}

local function decompress(b: buffer, algoId: number)
	return EncodingService:DecompressBuffer(b, Enum.CompressionAlgorithm
		:FromValue(algoId) :: Enum.CompressionAlgorithm)
end

local function compress(b: buffer, opts: t.Compression?): (buffer, number)
	if not opts then return b, 255 end
	local type = opts.Type or Enum.CompressionAlgorithm.Zstd
	
	local threshold = opts.Threshold or DEFAULT_THRESHOLD
	if buffer.len(b) < threshold then return b, 255 end
	
	local succ, c = pcall(EncodingService.CompressBuffer,
		EncodingService, b, type, opts.Level)

	if not succ then
		warn(`Compression failed: {c}, returning uncompressed buffer.`)
		return b, 255
	end return c, type.Value
end

-- Field count, then Variant, Engine, Mode, Compress (255 = none, missing in the oldest payloads)
local HEADER_FIELDS = 4
local HEADER_SIZE = HEADER_FIELDS +1

local function writeHeader(b: buffer, variant: number, engine: number, mode: number, comp: number)
	buffer.writeu8(b, 0, HEADER_FIELDS)
	buffer.writeu8(b, 1, variant)
	buffer.writeu8(b, 2, engine)
	buffer.writeu8(b, 3, mode)
	buffer.writeu8(b, 4, comp)
end

-- [[ Removed fields on Engine 1 ]]
-- It writes and reads by key: removed fields get their blank value before writing, and are dropped after reading
local function fill(logi: any, data: any): any
	if type(data) ~= "table" or not rm.has(logi) then return data end
	if logi.type then
		if type(logi.type) ~= "table" then return data end
		local out = table.create(#data)
		for i, v in data do out[i] = fill(logi.type, v) end
		return out
	end

	local out, live = table.clone(data), {}
	for _, entry in logi do
		if not rm.removed(entry) then live[entry.key] = true end
	end
	for _, entry in logi do
		if rm.removed(entry) then
			if live[entry.key] then error(`Engine 1 can't write {entry.key}: a removed field shares its name`) end
			out[entry.key] = rm.value(entry)
		elseif type(entry.type) == "table" then
			out[entry.key] = fill(entry.type, data[entry.key])
		end
	end
	return out
end

local function strip(logi: any, data: any): any
	if type(data) ~= "table" or not rm.has(logi) then return data end
	if logi.type then
		if type(logi.type) == "table" then
			for _, v in data do strip(logi.type, v) end
		end
		return data
	end

	for _, key in rm.dead(logi) do data[key] = nil end
	for _, entry in logi do
		if type(entry.type) == "table" and not rm.removed(entry) then strip(entry.type, data[entry.key]) end
	end
	return data
end

function this.bytes(logi: Schematized, data: Data, options: _SerOptions): number
	local ver = versions[options.Engine]
	if not ver then error(`Engine v{options.Engine} is not supported`) end

	local mode = e.Mode[options.Mode :: any]
	if typeof(mode) ~= "number" then error(`Mode {options.Mode} is not supported`) end
	
	if ver.bytes then return ver.bytes(logi, data, options) end
	return ver.new(logi, fill(logi, data), options):Bytes(HEADER_SIZE)
end

function this.serialize(logi: Schematized, data: Data, options: _SerOptions): buffer
	local ver = versions[options.Engine]
	if not ver then error(`Engine v{options.Engine} is not supported`) end
	
	local mode = e.Mode[options.Mode :: any]
	if typeof(mode) ~= "number" then error(`Mode {options.Mode} is not supported`) end
	
	local b: buffer
	if ver.encode then
		b = ver.encode(logi, data, options)
	else
		local ser = ver.new(logi, fill(logi, data), options)
		b = ser:Alloc(HEADER_SIZE)
		writeHeader(b, options.Variant, options.Engine, mode, 255)
		ser:Serialize(b, HEADER_SIZE)
	end
	
	local res, comp = compress(b, options.Compress)
	if comp >= 255 then return res end
	
	-- Little overhead, duplicated header (one is compressed).
	local b = buffer.create(buffer.len(res) +HEADER_SIZE)
	writeHeader(b, options.Variant, options.Engine, mode, comp)
	buffer.copy(b, HEADER_SIZE, res)
	return b
end

-- Headerless, always the newest engine: whoever reads must know the variant and mode
local latest = versions[#versions]
local function checkMode(mode: any)
	if type(mode) ~= "string" or typeof((e.Mode :: any)[mode]) ~= "number" then error(`Mode {mode} is not supported`) end
end

function this.compile(logi: Schematized, mode: any): any
	checkMode(mode)
	return latest.compile(logi, mode)
end

function this.compilePatch(logi: SchematizedDict, mode: any): any
	checkMode(mode)
	return latest.compilePatch(logi, mode)
end

this.write = latest.write :: (op: any, data: Data, clean: boolean, b: buffer?, offset: number) -> (number, buffer)
this.read = latest.read :: (op: any, b: buffer, offset: number, stop: number, clean: boolean) -> (Data, number)

-- clean: the caller sanitizes the result
-- ctx: { Lenient = true } skips the fields this schema doesn't know (Engine 2 Nested), and sets ctx.Partial
function this.deserialize(logi: Schematized, b: buffer, clean: boolean?, ctx: any?): Data
	local h = this.getHeader(b)
	local off = buffer.readu8(b, 0) +1
	
	local ver = versions[h.Engine]
	if not ver then e.newer(`Engine v{h.Engine} is not supported`) end
	
	local mode = e.Mode[h.Mode]
	if not mode then e.newer(`Mode {h.Mode} is not supported`) end
	
	local comp = h.Compress
	if comp < 255 then
		local t = buffer.create(
			buffer.len(b) -off)
		
		buffer.copy(t, 0, b, off)
		b = decompress(t, comp)
	end
	
	(h :: any).Mode = mode -- Engine 1 reads the mode by name
	-- Bytes left after the known fields: Flat has no other way to tell newer data
	if ver.decode then
		local data, at = ver.decode(logi, b, off, mode, not not clean, ctx)
		if at < buffer.len(b) then e.newer(`{buffer.len(b) -at} bytes this schema doesn't know`) end
		return data
	end

	local data, at = ver.new(logi, b, h):Deserialize(off)
	if mode == "Flat" and at < buffer.len(b) then e.newer(`{buffer.len(b) -at} bytes this schema doesn't know`) end
	return strip(logi, data)
end

function this.getHeader(b: buffer): Header
	return {
		Compress = if buffer.readu8(b, 0) >= HEADER_FIELDS then buffer.readu8(b, 4) else 255,
		Variant = buffer.readu8(b, 1),
		Engine = buffer.readu8(b, 2),
		Mode = buffer.readu8(b, 3)
	}
end

function this.getType(type: EntryType)
	if not t[type] then error(`{type} is not a valid entry type`) end
	return t[type]
end

-- Compiles what each engine needs for this logic ahead of its first use, engines without a compiler skip it
function this.prepare(logi: Schematized)
	for _, ver in versions do
		if ver.prepare then ver.prepare(logi) end
	end
end

-- Compiled Entry:Sanitize, nil when the type takes any value
function this.check(type: Entry, options: any): ((value: any) -> any)?
	return c.compile(type, options)
end

this.range, this.sure = c.range, c.sure
this.FLAT = e.Mode.Flat
this.versions = versions
this.newer = e.newer
this.patchable = e.patchable
this.checkRound = e.checkRound
this.entryOptions = e.entryOptions
this.NEWER = e.NEWER
this.types = t
return this
