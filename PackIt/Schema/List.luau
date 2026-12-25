--!strict
--!native

local e = require("../Engine")
local u = require("./")

local BUDDY_TABLE = table.freeze({})

local this, methods = {}, {}

local function setList(self: u.ListVariant, value: u.Variant|e.EntryType, options: u.UnifiedEntryOptions?)
	assert(not self._logical.type, `List type already set`)
	if type(value) == "string" then options = e.entryOptions(value, options) end
	
	local schema
	if type(value) == "table" then
		schema = u.getBase(value)

		if schema and u.hasCycle(u.getBase(self), schema) then
			error(`Cyclic reference detected: Cannot insert field because it creates an infinite loop.`)
		end

	elseif value == "schema" and options and type(options.Schema) == "table" then
		local incomingBase = u.getBase(options.Schema)
		if incomingBase and u.hasCycle(u.getBase(self), incomingBase) then
			error(`Cyclic reference detected: Cannot insert schema because it creates an infinite loop.`)
		end
	end
	
	self._logical = {
		options = options,
		schema = schema,
		type = value
	}
end

local function builLogicalSchema(self: u.ListVariant, variant: number): u.SchematizedList
	local base = u.getBase(self) :: u.ListSchema
	
	if base._cache[variant] then return base._cache[variant] end
	local logical: u.SchematizedList = { type = nil } :: any
	local map = {}

	for i = 1, variant, 1 do
		local var = u.getVariant(self, i) :: u.ListVariant
		logical = u.schematizeList(logical, map, var)
	end

	base._cache[variant] = logical
	return logical
end

-- Load all the types methods
for _, v in pairs(e.types) do
	methods[v.name] = function(self: u.ListVariant, options: e.UnifiedEntryOptions?)
		setList(self, v.name :: e.EntryType, options :: any)
	end
end

function methods.tuple(self: u.ListVariant, func: (dict: u.TupleVariant) -> (), opts: {[string]: any}?)
	local dict = require("./Dict") :: any
	local s = dict.new(true)
	
	func(s)
	setList(self, s, opts)
end

-- Creates a dictionary subs-schema at the given key
function methods.dict(self: u.ListVariant, func: (dict: u.DictVariant) -> (), opts: {[string]: any}?)
	local dict = require("./Dict") :: any -- Cyclic require
	local s = dict.new()

	func(s)
	setList(self, s, opts)
end

-- Creates a list subs-schema at the given key
function methods.list(self: u.ListVariant, func: (list: u.ListVariant) -> (), opts: {[string]: any}?)
	local s = this.new()

	func(s)
	setList(self, s, opts)
end

-- Adds an existing schema to the current one
function methods.schema(self: u.ListVariant, schema: u.Variant|u.Schema, options: u.SerOptions?)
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
	
	setList(self, "schema", opts)
end

-- Parses the data to the schema or variant
-- - No matter if serialized or not
-- - No matter input versionings
function methods.Load(self: u.ListVariant, data: buffer|string|u.ListData, options: u.SerOptions?)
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
		data = e.deserialize(logi, data, old ~= ser.Variant or not ser.SkipSanitize, ctx) :: u.ListData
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
	if readOnly then return u.readOnly(data, ctx.Partial) end
	
	return data :: u.ListData
end

-- Serializes the data to the versionings:
-- - Schema variant (highest by default)
-- - Engine (highest by default)
function methods.Serialize(self: u.ListVariant, data: u.ListData, options: u.SerOptions?): buffer
	u.writable(data)
	local ser = u.serialization(self, options)

	local logi = builLogicalSchema(self, ser.Variant)
	data = ser.SkipSanitize and data
		or u.sanitize(logi, data, options :: any, "Lazy")

	return e.serialize(logi, data, ser)
end

-- Deserializes the data, without migrating it
-- - options: true is the same as { SkipSanitize = true }
function methods.Deserialize(self: u.ListVariant, data: buffer, options: (u.SerOptions|boolean)?): (u.ListData, number)
	local header = u.header(self, data)
	local var = header.Variant
	local logi = builLogicalSchema(self, var)
	
	if type(options) == "boolean" then options = { SkipSanitize = options } end
	local skip = options and (options :: any).SkipSanitize
	local readOnly = options and (options :: any).ReadOnly
	local ctx = if readOnly then { Lenient = true, Partial = false } else nil

	local des = e.deserialize(logi, data, not skip, ctx) :: u.ListData
	if not skip then des = u.sanitize(logi, des, options :: any, u.readMode(header)) end
	return if readOnly then u.readOnly(des, (ctx :: any).Partial) else des, var
end

-- Writes the data into b at offset (0 by default) without the header, for buffers you put together yourself.
-- - Read it with the same schema, Variant and Mode: nothing in the bytes tells them. Never save it, use Serialize
-- - b nil: a new buffer, just big enough
-- - Returns the offset after the data and the buffer, a bigger copy when b had no room
function methods.Write(self: u.ListVariant, b: buffer?, offset: number?, data: u.ListData, options: u.SerOptions?): (number, buffer)
	return u.write(u.built(self, options) or builLogicalSchema(self, options and options.Variant or #u.getBase(self)._variants), b, offset, data, options)
end

-- Reads what Write wrote, and returns the offset after it. stop: where the data must end at most (end of b by default)
function methods.Read(self: u.ListVariant, b: buffer, offset: number?, options: u.SerOptions?, stop: number?): (u.ListData, number)
	return u.read(u.built(self, options) or builLogicalSchema(self, options and options.Variant or #u.getBase(self)._variants), b, offset, options, stop)
end

-- Whether this schema can read the payload (its Engine and Variant): Load still refuses fields it doesn't know
function methods.CanRead(self: u.ListVariant, data: buffer): (boolean, string?)
	return u.readable(self, data)
end

-- Returns the logical schema for the variant
function methods.Logic(self: u.ListVariant, options: u.Versioning): u.SchematizedList
	local options = u.versioning(self, options)
	return builLogicalSchema(self, options.Variant)
end

-- Returns the number of bytes it takes to serialize the data
function methods.Bytes(self: u.ListVariant, data: u.ListData, options: u.SerOptions?): number
	u.writable(data)
	local ser = u.serialization(self, options)

	local logi = builLogicalSchema(self, ser.Variant)
	data = ser.SkipSanitize and data
		or u.sanitize(logi, data, options :: any, "Lazy")

	return e.bytes(logi, data, ser)
end

-- Returns a data template of the variant
-- - lists: one placeholder in every list, the same as options.Lists
function methods.Template(self: u.ListVariant, options: (u.Versioning & u.SanitizeOptions)?, lists: boolean?): u.ListData
	local options = u.templating(self, options, lists)
	return u.sanitize(builLogicalSchema(self, (options :: any).Variant), BUDDY_TABLE, options, "Copy")
end

-- Pre-generates the schema for each variant
function methods.Build(self: u.ListVariant): u.ListVariant
	local base = u.getBase(self)
	table.clear(base._cache)

	for i=1, #base._variants, 1 do
		builLogicalSchema(self, i)
	end
	u.warm(self)
	return self
end

function methods.Type(self: u.ListVariant)
	return u.getBase(self)._type
end

function methods.SubSchema(self: u.ListVariant, options: u.Versioning?): u.DictVariant|u.TupleVariant|u.ListVariant
	local logic = self:Logic(options)

	if logic.type == "schema" then return (logic.options :: any).Schema end
	if not logic.schema then
		return this.fromLogic(logic :: u.SchematizedList)
	end

	if logic.schema._type == "List" then
		return this.fromLogic(logic.type :: u.SchematizedList)
	end

	local dict = require("./Dict") :: any
	return dict.fromLogic(logic.type :: any, logic.schema._type == "Tuple")
end

-- Makes another version of the schema
-- - Allows to migrate from older versions
-- - Version is sequential by default
function methods.Variant(self: u.ListVariant, version: number?): u.ListVariant
	return u.variant(self :: u.ListVariant, this, version) :: u.ListVariant
end

local metatable = { __index = methods }

function this.new(): u.ListVariant
	local s = setmetatable({
		_variants = {},
		_type = "List",
		_cache = {}

	}, metatable)

	return u.variant(s :: any, this, 1) :: u.ListVariant
end

function this.variant(base: u.ListSchema): u.ListVariant
	return setmetatable({
		_logical = {} :: any,
		_base = base

	}, metatable) :: any
end

function this.fromLogic(logic: u.SchematizedList): u.ListVariant
	local s = this.new() :: u.ListVariant
	local value: any = logic.type

	if logic.schema then
		local t = logic.schema._type
		
		if t == "List" then
			value = this.fromLogic(logic.type :: u.SchematizedList)
		else
			local dict = require("./Dict") :: any
			value = dict.fromLogic(logic.type, t == "Tuple")
		end
	end

	setList(s, value, if logic.options then 
		table.clone(logic.options) :: any else nil)
	return s
end

return this
