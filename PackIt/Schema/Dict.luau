--!strict
--!native

local list = require("./List")
local patch = require("./Patch")
local e = require("../Engine")
local u = require("./")

local this, methods = {}, {}
local f = table.freeze

local BUDDY_TABLE = f({})

local function pushField(self: u.DictVariant, value: u.Variant|e.EntryType, key: string|number?, options: u.UnifiedEntryOptions?)
	local l = self._logical
	
	if not key then
		key = (options and options.Index) or
			(self._lastKey and self._lastKey +1)
			or #l.entries +1
		
		if type(key) ~= "number" then error(`Key must be a number, got {key}`) end
		self._lastKey = key
	end
	
	local taken = l.keys[key :: any]
	if taken then -- Only a removed field gives its name away, once
		local gone = taken.options and taken.options.Removed
		if not gone or options and (options :: any).Removed then error(`{key} field already exists in dictionary`) end
	end
	
	local schema
	if type(value) == "table" then
		schema = u.getBase(value)

		if schema and u.hasCycle(u.getBase(self), schema) then
			error(`Cyclic reference detected: Cannot insert field '{key}' because it creates an infinite loop.`)
		end

	elseif value == "schema" and options and type(options.Schema) == "table" then
		local incomingBase = u.getBase(options.Schema)
		if incomingBase and u.hasCycle(u.getBase(self), incomingBase) then
			error(`Cyclic reference detected: Cannot insert schema at '{key}' because it creates an infinite loop.`)
		end
	end
	
	if type(value) == "string" then options = e.entryOptions(value, options) end

	local entry = {
		options = options,
		schema = schema,
		type = value,
		key = key
	} :: u.DictEntry
	
	l.keys[key :: any] = entry
	table.insert(l.entries, entry)
	
	return self
end

local function builLogicalSchema(self: u.DictVariant, variant: number): u.SchematizedDict
	local base = u.getBase(self) :: u.DictSchema
	
	if base._cache[variant] then return base._cache[variant] end
	local logical, map = {}, {}
	
	for i=1, variant, 1 do
		u.schematizeDict(logical, map, u.getVariant(self, i) :: u.DictVariant)
	end
	
	if (u.getBase(self) :: u.DictSchema)._indexed then
		for i, v: any in logical do			
			if i ~= v.key then
				error(`Index {i} is missing in tuple`)
			end
		end
	end
	
	base._cache[variant] = logical
	return logical
end

local function pushStruct(self: u.DictVariant, struct: u.Variant, callback: (any) -> (), key: string?, opts: {[string]: any}?)
	if (u.getBase(self) :: u.DictSchema)._indexed then
		(key :: any)(struct)
		return pushField(self, struct :: any, nil, callback :: any)
	end

	callback(struct)
	return pushField(self, struct :: any, key, opts)
end

-- Load all the types methods
for _, v in pairs(e.types) do
	methods[v.name] = function(self: u.DictVariant, arg: any?, options: e.UnifiedEntryOptions?): u.DictVariant
		if (u.getBase(self) :: u.DictSchema)._indexed then
			return pushField(self, v.name, nil, arg)
		end
		
		return pushField(self, v.name :: e.EntryType, arg, options :: any)
	end
end

-- Creates a dictionary subs-schema at the given key
function methods.tuple(self: u.DictVariant, key: string, func: (tuple: u.TupleVariant) -> (), opts: {[string]: any}?): u.DictVariant
	return pushStruct(self, this.new(true), func, key, opts)
end

function methods.dict(self: u.DictVariant, key: string, func: (dict: u.DictVariant) -> (), opts: {[string]: any}?): u.DictVariant
	return pushStruct(self, this.new(), func, key, opts)
end

-- Creates a list subs-schema at the given key
function methods.list(self: u.DictVariant, key: string, func: (list: u.ListVariant) -> (), opts: {[string]: any}?): u.DictVariant
	return pushStruct(self, list.new(), func, key, opts)
end

-- Adds an existing schema to the current one
function methods.schema(self: u.DictVariant, key: string, schema: u.Variant|u.Schema, options: u.SerOptions?): u.DictVariant
	if (u.getBase(self) :: u.DictSchema)._indexed then -- Tuples have no key
		key, schema, options = nil :: any, key :: any, schema :: any
	end

	if (self :: any) == schema then error("Schema cannot be a cyclic reference") end
	local opts = {
		SerOptions = options,
		Schema = schema

	} :: u.UnifiedEntryOptions
	
	-- Bloat, allows custom options to pass.
	if options then
		for k, v in pairs(options) do
			if k == "Schema" or k == "SerOptions" then continue end
			opts[k] = v
		end
	end
	
	return pushField(self, "schema", key, opts)
end

-- Parses the data to the schema or variant
-- - No matter if serialized or not
-- - No matter input versionings
function methods.Load(self: u.DictVariant, data: buffer|u.DictData, options: u.SerOptions?): u.DictData
	local ser = u.serialization(self, options)
	local old = ser.Variant
	local logi

	local mode = options and (options :: any)._mode or "Copy" -- Set by the engine only
	local readOnly = options and options.ReadOnly
	local ctx = if readOnly then { Lenient = true, Partial = false } else options and (options :: any)._ctx
	if type(data) == "buffer" then
		local header = u.header(self, data)
		old, mode = header.Variant, u.readMode(header)
		logi = builLogicalSchema(self, old)
		data = e.deserialize(logi, data, old ~= ser.Variant or not ser.SkipSanitize, ctx) :: u.DictData
	end
	
	logi = builLogicalSchema(self, ser.Variant)
	local diff = old ~= ser.Variant
	
	if diff or not ser.SkipSanitize then
		if diff then
			options = if options then table.clone(options) else {};
			(options :: any).Template = diff
		end
		
		data = u.sanitize(logi, data, options :: any, mode)
	end
	
	return if readOnly then u.readOnly(data, ctx.Partial) else data :: u.DictData
end

-- Serializes the data to the versionings:
-- - Schema variant (highest by default)
-- - Engine (highest by default)
function methods.Serialize(self: u.DictVariant, data: u.DictData, options: u.SerOptions?): buffer
	u.writable(data)
	local ser = u.serialization(self, options)
	
	local logi = builLogicalSchema(self, ser.Variant)
	data = ser.SkipSanitize and data
		or u.sanitize(logi, data, options :: any, "Lazy")
	
	return e.serialize(logi, data, ser)
end

-- Deserializes the data, without migrating it
-- - options: true is the same as { SkipSanitize = true }
function methods.Deserialize(self: u.DictVariant, data: buffer, options: (u.SerOptions|boolean)?): (u.DictData, number)
	local header = u.header(self, data)
	local var = header.Variant
	local logi = builLogicalSchema(self, var)
	
	if type(options) == "boolean" then options = { SkipSanitize = options } end
	local skip = options and (options :: any).SkipSanitize
	local readOnly = options and (options :: any).ReadOnly
	local ctx = if readOnly then { Lenient = true, Partial = false } else nil

	local des = e.deserialize(logi, data, not skip, ctx) :: u.DictData
	if not skip then des = u.sanitize(logi, des, options :: any, u.readMode(header)) end
	return if readOnly then u.readOnly(des, (ctx :: any).Partial) else des, var
end

-- Writes the data into b at offset (0 by default) without the header, for buffers you put together yourself.
-- - Read it with the same schema, Variant and Mode: nothing in the bytes tells them. Never save it, use Serialize
-- - b nil: a new buffer, just big enough
-- - Returns the offset after the data and the buffer, a bigger copy when b had no room
function methods.Write(self: u.DictVariant, b: buffer?, offset: number?, data: u.DictData, options: u.SerOptions?): (number, buffer)
	return u.write(u.built(self, options) or builLogicalSchema(self, options and options.Variant or #u.getBase(self)._variants), b, offset, data, options)
end

-- Reads what Write wrote, and returns the offset after it. stop: where the data must end at most (end of b by default)
function methods.Read(self: u.DictVariant, b: buffer, offset: number?, options: u.SerOptions?, stop: number?): (u.DictData, number)
	return u.read(u.built(self, options) or builLogicalSchema(self, options and options.Variant or #u.getBase(self)._variants), b, offset, options, stop)
end

-- Whether this schema can read the payload (its Engine and Variant): Load still refuses fields it doesn't know
function methods.CanRead(self: u.DictVariant, data: buffer): (boolean, string?)
	return u.readable(self, data)
end

-- Returns the logical schema for the variant
function methods.Logic(self: u.DictVariant, options: u.Versioning): u.SchematizedDict
	local options = u.versioning(self, options)
	return builLogicalSchema(self, options.Variant)
end

-- Returns the number of bytes it takes to serialize the data
function methods.Bytes(self: u.DictVariant, data: u.DictData, options: u.SerOptions?): number
	u.writable(data)
	local ser = u.serialization(self, options)

	local logi = builLogicalSchema(self, ser.Variant)
	data = ser.SkipSanitize and data
		or u.sanitize(logi, data, options :: any, "Lazy")

	return e.bytes(logi, data, ser)
end

-- Returns a data template of the variant
-- - lists: one placeholder in every list, the same as options.Lists
function methods.Template(self: u.DictVariant, options: (u.Versioning & u.SanitizeOptions)?, lists: boolean?): u.DictData
	local options = u.templating(self, options, lists)
	return u.sanitize(builLogicalSchema(self, (options :: any).Variant), BUDDY_TABLE, options, "Copy")
end

-- Pre-generates the schema for each variant
function methods.Build(self: u.DictVariant): u.DictVariant
	local base = u.getBase(self)
	table.clear(base._cache)
	
	for i=1, #base._variants, 1 do
		builLogicalSchema(self, i)
	end
	u.warm(self)
	return self
end

function methods.Type(self: u.DictVariant)
	return (u.getBase(self) :: any)._type
end

function methods.SubSchema(self: u.DictVariant, ik: number|string, options: u.Versioning?): u.DictVariant|u.TupleVariant|u.ListVariant
	local logic = self:Logic(options)
	
	local entry = (logic :: any)[ik] :: u.DictEntry
	if not entry then
		for _, e: any in ipairs(logic) do
			if e.key == ik and not (e.options and e.options.Removed) then
				entry = e
				break
			end
		end
	end
	
	if not entry then error(`Could not find an entry for '{ik}' in schema.`) end
	if entry.type == "schema" then return (entry.options :: any).Schema end
	if not entry.schema then
		return list.fromLogic(entry :: any)
	end
	
	if entry.schema._type == "List" then
		return list.fromLogic(entry.type :: any)
	end
	
	return this.fromLogic(entry.type :: any, entry.schema._type == "Tuple")
end

-- A schema with the same fields where each one can be left out, to send only what changed
-- - It follows this schema: fields added later are in it after the next Build
function methods.Patch(self: u.DictVariant, tag: string?, ...: string): u.PatchSchema
	return u.register(patch.new(self), tag, ...)
end

-- Puts the fields of a patch into state, in place, and returns it
-- - Inline dictionaries are merged, everything else is replaced
function methods.Apply(self: u.DictVariant, state: u.DictData, changes: u.DictData): u.DictData
	if (u.getBase(self) :: any)._type ~= "Dict" then error("Only dictionary schemas can be patched, got a Tuple") end
	return u.apply(u.built(self) or builLogicalSchema(self, #u.getBase(self)._variants), state, changes)
end

-- Makes another version of the schema
-- - Allows to migrate from older versions
-- - Version is sequential by default
function methods.Variant(self: u.DictVariant, version: number?): u.DictVariant
	return u.variant(self :: u.DictVariant, this, version) :: u.DictVariant
end

local metatable = { __index = methods }

function this.new(indexed: boolean?): u.DictVariant|u.TupleVariant
	local idxd = not not indexed
	local s = setmetatable({
		_type = if idxd then "Tuple" else "Dict",
		_indexed = idxd,
		_variants = {},
		_cache = {},

	}, metatable)
	
	return u.variant(s :: any, this, 1) :: any
end

function this.variant(base: u.DictSchema): u.DictVariant
	return setmetatable({
		_base = base,
		_logical = {
			entries = {},
			keys = {}
		}
		
	} :: any, metatable)
end

function this.fromLogic(logic: u.SchematizedDict, indexed: boolean?): u.DictVariant|u.TupleVariant
	local s = this.new(indexed) :: u.DictVariant
	
	for _, entry: any in ipairs(logic) do
		local value = entry.type
		
		if entry.schema then
			if entry.schema._type == "List" then
				value = list.fromLogic(entry.type)
			else
				value = this.fromLogic(entry.type, entry.schema._type == "Tuple")
			end
		end

		pushField(s, value, entry.key, if entry.options
			then  table.clone(entry.options) else nil)
	end
	
	return s
end

return this
