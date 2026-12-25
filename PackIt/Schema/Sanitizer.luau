--!strict
--!native

--[[
	Sanitizes data against a logical schema. Every schema is compiled once into
	clean(data, mode, strict) -> data, the modes tell what happens to the input:

	- Copy: returns a new table, the input is never touched (Load of a table).
	- Own: cleans the input in place, it was just deserialized (Load of a buffer).
	- Read: the same as Own, for what Engine 2 just read in Flat mode with this same schema: every field is there,
	  and the ones whose bytes can't hold a wrong value (integers, bools, strings) are not checked again.
	- Lazy: returns the input itself until something has to change, then a copy.
	  Only for data that is written right away (Serialize, Bytes). Schemas with custom
	  sanitizers fall back to Copy: those may yield, and the input could change meanwhile.
]]

local e = require("../Engine")
local this = {}

export type Mode = "Copy"|"Own"|"Read"|"Lazy"
type Clean = (data: any, mode: Mode, strict: boolean?) -> any
type Prepare = (value: any, mode: Mode, strict: boolean?) -> any

local BUDDY_TABLE = table.freeze({})
local cleans: {[any]: Clean} = setmetatable({}, { __mode = "k" }) :: any
local customs: {[any]: boolean} = setmetatable({}, { __mode = "k" }) :: any

-- [[ Custom sanitizers ]]
function this.flatten(sanitizers: e.Sanitizers?): {any}?
	if not sanitizers then return nil end

	local flattened = {}
	local function append(values: e.Sanitizers)
		for _, sanit in values do
			if type(sanit) == "table" then append(sanit)
				else table.insert(flattened, sanit) end
		end
	end

	append(sanitizers)
	return if #flattened > 0 then flattened else nil
end

-- A sanitizer returning nil keeps the value
function this.apply(sanitizers: {any}?, value: any, entry: e.Entry, options: any): any
	if not sanitizers then return value end
	local name = entry.name

	for _, sanit in sanitizers do
		local new = sanit(value, if name == "auto"
			then (entry :: any):Type(value, options) else name)
		if new ~= nil then value = new end
	end
	return value
end

-- Same, for lists, dictionaries, tuples and embedded schemas
function this.applyStruct(sanitizers: {any}?, value: any, kind: string): any
	if not sanitizers or type(value) ~= "table" then return value end
	for _, sanit in sanitizers do
		local new = sanit(value, kind)
		if new ~= nil then value = new end
	end
	return value
end

-- Tables and buffers can be edited by who gets them: each one gets its own
function this.fresh(default: any): any
	if type(default) == "buffer" then
		local b = buffer.create(buffer.len(default))
		buffer.copy(b, 0, default)
		return b
	end
	if type(default) ~= "table" then return default end

	local out = {}
	for k, v in default do out[k] = this.fresh(v) end
	return out
end

function this.kind(entry: any): string
	if type(entry.type) == "string" then return entry.type end
	if entry.type.type then return "list" end
	return if entry.schema and entry.schema._type == "Tuple" then "tuple" else "dict"
end

-- [[ Logic ]]
local function logicOf(schema: any, variant: number?): e.Schematized
	local base = schema._base or schema
	local variant = variant or #base._variants
	return base._cache[variant] or schema:Logic({ Variant = variant })
end

local function hasCustom(logic: any): boolean
	local cached = customs[logic]
	if cached ~= nil then return cached end

	local entries, found = if logic.type then { logic } else logic, false
	for _, entry: any in entries do
		local o = entry.options
		found = if o and o.Sanitizers then true
			elseif type(entry.type) == "table" then hasCustom(entry.type)
			elseif entry.type == "schema" then
				hasCustom(logicOf(o.Schema, o.SerOptions and o.SerOptions.Variant))
			else false
		if found then break end
	end

	customs[logic] = found
	return found
end

-- [[ Fields ]]
-- Returns the fast check, when the field has nothing else to do, the whole preparation, and whether Read can skip it
local function field(entry: any, name: string): (((value: any) -> any)?, Prepare, boolean)
	local options = entry.options or BUDDY_TABLE
	local sanitizers = this.flatten(options.Sanitizers)
	local kind = this.kind(entry)

	local function empty(mode: Mode)
		return if mode == "Own" or mode == "Read" or sanitizers then {} else BUDDY_TABLE
	end

	if type(entry.type) == "table" then
		local clean = this.compile(entry.type)
		return nil, function(value, mode, strict)
			if sanitizers and mode == "Read" then mode = "Own" end -- They can put anything in it
			return clean(this.applyStruct(sanitizers, value or empty(mode), kind), mode, strict)
		end, false
	end

	if entry.type == "schema" then
		local schema, ser = options.Schema, options.SerOptions or BUDDY_TABLE
		local own = ser.StrictPayload -- nil follows the parent
		local strictSer = table.clone(ser)
		strictSer.StrictPayload = true

		return nil, function(value, mode, strict)
			if mode == "Read" then mode = "Own" end -- Its payload has its own mode and engine
			if value == nil then value = this.fresh(options.Default) end
			value = this.applyStruct(sanitizers, value or empty(mode), kind)
			if own ~= nil then strict = own end

			if type(value) ~= "table" then return schema:Load(value, if strict then strictSer else options.SerOptions) end
			if ser.SkipSanitize then return value end
			return this.compile(logicOf(schema, ser.Variant))(value, mode, strict)
		end, false
	end

	local type_ = e.getType(entry.type)
	local check = e.check(type_, options)

	local function prepare(value)
		if value == nil then value = this.fresh(options.Default) end
		if value == nil then error(`Missing value for key: {name}`) end
		value = this.apply(sanitizers, value, type_, options)
		return if check then check(value) else value
	end
	return if sanitizers then nil else check, prepare, not sanitizers and e.sure(type_, options)
end

-- [[ Structures ]]
local function compileList(logic: e.SchematizedList): Clean
	local check, prepare, sure = field(logic, "list")

	return function(data, mode, strict)
		if sure and mode == "Read" then return data end
		if not this.isList(data) then error(`Data is not a list: {data}`) end
		local tot = #data
		local out = if mode == "Copy" then table.create(tot) else data

		for i = 1, tot do
			local value = data[i]
			local new = if check then check(value) else prepare(value, mode, strict)

			if out ~= data then
				out[i] = new
			elseif not rawequal(new, value) then
				if mode == "Lazy" then out = table.move(data, 1, i -1, 1, table.create(tot)) end
				out[i] = new
			end
		end
		return out
	end
end

local function compileDict(logic: e.SchematizedDict): Clean
	local tot = #logic
	local keys, shape = table.create(tot), {}
	local checks: {any}, prepares: {any} = table.create(tot), table.create(tot)
	local mins: {any}, maxs: {any} = table.create(tot), table.create(tot) -- Integers are checked here, without a call
	local unsure = {} -- The fields that Read has to check

	for _, entry: any in ipairs(logic :: any) do
		if entry.options and entry.options.Removed then continue end -- Kept by the engines only
		local check, prepare, sure = field(entry, entry.key)
		local i = #keys +1
		keys[i], shape[entry.key] = entry.key, true
		checks[i], prepares[i] = check or false, prepare
		if not sure then table.insert(unsure, i) end

		local min, max
		if check and type(entry.type) == "string" then min, max = e.range(e.getType(entry.type), entry.options or BUDDY_TABLE) end
		mins[i], maxs[i] = min or false, max or false
	end
	tot = #keys

	return function(data, mode, strict)
		if type(data) ~= "table" then error(`Data is not a dictionary: {data}`) end
		local out: any = if mode == "Copy" then table.clone(shape) else data

		if mode == "Read" then
			for _, i in unsure do
				local key = keys[i]
				local value, check = data[key], checks[i]
				local new = if check and value ~= nil then check(value)
					else prepares[i](value, mode, strict)
				if not rawequal(new, value) then data[key] = new end
			end
		end

		for i = 1, if mode == "Read" then 0 else tot do
			local key = keys[i]
			local value, check = data[key], checks[i]
			local max = maxs[i]
			if max and type(value) == "number" and value >= mins[i] and value <= max and value %1 == 0 then
				if out ~= data then out[key] = value end
				continue
			end

			local new = if check and value ~= nil then check(value)
				else prepares[i](value, mode, strict)

			if out ~= data then
				out[key] = new
			elseif not rawequal(new, value) then
				if mode == "Lazy" then
					out = table.clone(shape) -- Right size from the start
					for j = 1, i -1 do out[keys[j]] = data[keys[j]] end
				end
				out[key] = new
			end
		end

		if strict then
			for key in data do
				if not shape[key] then
					error(`Key {key} is not allowed in this section of the schema.`)
				end
			end
		end
		return out
	end
end

function this.isList(data: any): boolean
	if type(data) ~= "table" then return false end
	local l = #data
	if l == 0 then return next(data) == nil end
	return next(data, l) == nil
end

function this.compile(logic: any): Clean
	local found = cleans[logic]
	if found then return found end

	local clean = if logic.type then compileList(logic) else compileDict(logic)
	cleans[logic] = clean
	return clean
end

-- [[ Patches ]]
-- Cleans the fields that are there. Any other key is refused: a misspelled field would be lost silently
local patches: {[any]: Clean} = setmetatable({}, { __mode = "k" }) :: any

local function compilePatchDict(logic: e.SchematizedDict): Clean
	local checks: {[any]: any}, prepares: {[any]: any}, sures: {[any]: boolean} = {}, {}, {}
	for _, entry: any in ipairs(logic :: any) do
		if entry.options and entry.options.Removed then continue end
		local key = entry.key
		if e.patchable(entry) then
			checks[key], prepares[key], sures[key] = false, this.compilePatch(entry.type), false
			continue
		end
		local check, prepare, sure = field(entry, key)
		checks[key], prepares[key], sures[key] = check or false, prepare, sure
	end

	return function(data, mode, strict)
		if type(data) ~= "table" then error(`Data is not a dictionary: {data}`) end
		local reading = mode == "Read"
		if mode == "Copy" then data = table.clone(data) end
		local out: any = data

		for key, value in data do
			if reading and sures[key] then continue end
			local prepare = prepares[key]
			if not prepare then error(`Key {key} is not in the schema of this patch.`) end

			local check = checks[key]
			local new = if check then check(value) else prepare(value, mode, strict)
			if rawequal(new, value) then continue end
			if mode == "Lazy" and out == data then out = table.clone(data) end
			out[key] = new
		end
		return out
	end
end

function this.compilePatch(logic: any): Clean
	local found = patches[logic]
	if found then return found end

	local clean = compilePatchDict(logic)
	patches[logic] = clean
	return clean
end

-- The mode for data that is written right away
function this.writing(logic: e.Schematized): Mode
	return if hasCustom(logic) then "Copy" else "Lazy"
end

function this.clean(logic: e.Schematized, data: any, mode: Mode, strict: boolean?): any
	if mode == "Lazy" then mode = this.writing(logic) end
	return this.compile(logic)(data, mode, strict)
end

return this
