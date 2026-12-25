--!strict
--!native

local s = require("@self/Sanitizer")
local e = require("./Engine")
local this = {}

local FLAT = e.FLAT

-- Options
export type Serialization = e.Serialization
export type _Versioning = e._Versioning
export type Versioning = e.Versioning
export type _SerOptions = e._SerOptions
export type SerOptions = e.SerOptions
export type SchemaTypes = e.SchemaTypes

-- Dict
export type DictData = e.DictData
export type DictEntry = {
	type: Variant|e.EntryType,
	options: UnifiedEntryOptions?,
	key: string|number,
	schema: Schema?
}

export type SchematizedDict = e.SchematizedDict
export type UnifiedEntryOptions = e.UnifiedEntryOptions & {
	Schema: Variant|Schema?
}

export type DictLogical = {
	keys: {[string|number]: DictEntry},
	entries: {DictEntry}
}

type DictSchemaProto = { 
	_cache: {[number]: SchematizedDict},
	_variants: {DictVariant},
	_type: SchemaTypes,
	_indexed: boolean?
}

type DictVariantProto = {
	_logical: DictLogical,
	_base: DictSchema,
	_lastKey: number?
}

export type TemplateOptions = {
	Lists: boolean
}

-- Options of inline lists, dictionaries and tuples
type StructOptions = { Sanitizers: e.Sanitizers?, Removed: boolean? }

-- Made by Schema:Patch(): the same fields, each one can be left out
export type PatchSchema = {
	Read: (self: PatchSchema, b: buffer, offset: number?, options: SerOptions?, stop: number?) -> (DictData, number),
	Write: (self: PatchSchema, b: buffer?, offset: number?, data: DictData, options: SerOptions?) -> (number, buffer),
	Template: (self: PatchSchema, options: (Versioning & TemplateOptions)?, lists: boolean?) -> DictData,
	Apply: (self: PatchSchema, state: DictData, patch: DictData) -> DictData,
	Build: (self: PatchSchema) -> PatchSchema,
	Type: (self: PatchSchema) -> "Patch"
}

type DictMethods = {
	Deserialize: (self: DictVariant, data: buffer, options: (SerOptions|boolean)?) -> (DictData, number),
	CanRead: (self: DictVariant, data: buffer) -> (boolean, string?),
	Load: (self: DictVariant, data: buffer|DictData, options: SerOptions?) -> DictData,
	Template: (self: DictVariant, options: (Versioning & TemplateOptions)?, lists: boolean?) -> DictData,
	Serialize: (self: DictVariant, data: DictData, options: SerOptions?) -> buffer,
	Read: (self: DictVariant, b: buffer, offset: number?, options: SerOptions?, stop: number?) -> (DictData, number),
	Write: (self: DictVariant, b: buffer?, offset: number?, data: DictData, options: SerOptions?) -> (number, buffer),
	SubSchema: (self: DictVariant, key: string, options: Versioning?) -> Variant,
	Bytes: (self: DictVariant, data: DictData, options: SerOptions?) -> number,
	Logic: (self: DictVariant, options: Versioning?) -> SchematizedDict,
	Variant: (self: DictVariant, version: number?) -> DictVariant,
	Apply: (self: DictVariant, state: DictData, patch: DictData) -> DictData,
	Patch: (self: DictVariant, tag: string?, ...string) -> PatchSchema,
	Build: (self: DictVariant) -> DictVariant,
	Type: (self: DictVariant) -> "Dict",

	schema: (self: DictVariant, key: string, schema: Variant|Schema, options: e.SerOptions?) -> DictVariant,
	tuple: (self: DictVariant, key: string, func: (tuple: TupleVariant) -> (), options: StructOptions?) -> DictVariant,
	dict: (self: DictVariant, key: string, func: (dict: DictVariant) -> (), options: StructOptions?) -> DictVariant,
	list: (self: DictVariant, key: string, func: (list: ListVariant) -> (), options: StructOptions?) -> DictVariant,

	brickcolor: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	varchar: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	color3: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	buffer: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	char: (self: DictVariant, key: string, options: e.LengthOptions) -> DictVariant,
	bool: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	bits: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	auto: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	enum: (self: DictVariant, key: string, options: e.EnumOptions) -> DictVariant,
	id: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,

	number: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	float: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	uint: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	int: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,

	numberVec3: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	floatVec3: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	uintVec3: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	intVec3: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,

	numberVec2: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	floatVec2: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	uintVec2: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	intVec2: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,

	qcframe: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	angle: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	lcframe: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant,
	cframe: (self: DictVariant, key: string, options: e.EntryOptions?) -> DictVariant
}

local dict_mt = { __index = {} :: DictMethods }

export type DictSchema = typeof(setmetatable({} :: DictSchemaProto, dict_mt))
export type DictVariant = typeof(setmetatable({} :: DictVariantProto, dict_mt))

type TupleIndex = { Index: number? }
type TupleMethods = {
	Deserialize: (self: TupleVariant, data: buffer, options: (SerOptions|boolean)?) -> (ListData, number),
	CanRead: (self: TupleVariant, data: buffer) -> (boolean, string?),
	Load: (self: TupleVariant, data: buffer|ListData, options: SerOptions?) -> ListData,
	Template: (self: TupleVariant, options: (Versioning & TemplateOptions)?, lists: boolean?) -> ListData,
	Serialize: (self: TupleVariant, data: ListData, options: SerOptions?) -> buffer,
	Read: (self: TupleVariant, b: buffer, offset: number?, options: SerOptions?, stop: number?) -> (ListData, number),
	Write: (self: TupleVariant, b: buffer?, offset: number?, data: ListData, options: SerOptions?) -> (number, buffer),
	SubSchema: (self: TupleVariant, idx: number, options: Versioning?) -> Variant,
	Bytes: (self: TupleVariant, data: ListData, options: SerOptions?) -> number,
	Logic: (self: TupleVariant, options: Versioning?) -> SchematizedDict,
	Variant: (self: TupleVariant, version: number?) -> TupleVariant,
	Build: (self: TupleVariant) -> TupleVariant,
	Type: (self: TupleVariant) -> "Tuple",

	schema: (self: TupleVariant, schema: Variant|Schema, options: (e.SerOptions & TupleIndex)?) -> TupleVariant,
	tuple: (self: TupleVariant, func: (tuple: TupleVariant) -> (), options: (StructOptions & TupleIndex)?) -> TupleVariant,
	dict: (self: TupleVariant, func: (dict: DictVariant) -> (), options: (StructOptions & TupleIndex)?) -> TupleVariant,
	list: (self: TupleVariant, func: (list: ListVariant) -> (), options: (StructOptions & TupleIndex)?) -> TupleVariant,

	brickcolor: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	varchar: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	color3: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	buffer: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	char: (self: TupleVariant, options: (e.LengthOptions & TupleIndex)) -> TupleVariant,
	bool: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	bits: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	auto: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	enum: (self: TupleVariant, options: (e.EnumOptions & TupleIndex)) -> TupleVariant,
	id: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,

	number: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	float: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	uint: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	int: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,

	numberVec3: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	floatVec3: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	uintVec3: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	intVec3: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,

	numberVec2: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	floatVec2: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	uintVec2: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	intVec2: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,

	qcframe: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	angle: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	lcframe: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant,
	cframe: (self: TupleVariant, options: (e.EntryOptions & TupleIndex)?) -> TupleVariant
}

local tuple_mt = { __index = {} :: TupleMethods }

export type TupleSchema = typeof(setmetatable({} :: DictSchemaProto, tuple_mt))
export type TupleVariant = typeof(setmetatable({} :: DictVariantProto, tuple_mt))


-- List
export type ListData = e.ListData
export type ListLogical = {
	options: UnifiedEntryOptions?,
	type: Variant|e.EntryType?,
	schema: Schema?
}

export type SchematizedList = e.SchematizedList

type ListSchemaProto = { 
	_cache: {[number]: SchematizedList},
	_variants: {ListVariant},
	_type: SchemaTypes
}

type ListVariantProto = {
	_logical: ListLogical,
	_base: ListSchema
}

type ListMethods = {
	Deserialize: (self: ListVariant, data: buffer, options: (SerOptions|boolean)?) -> (ListData, number),
	CanRead: (self: ListVariant, data: buffer) -> (boolean, string?),
	Load: (self: ListVariant, data: buffer|ListData, options: SerOptions?) -> ListData,
	Template: (self: ListVariant, options: (Versioning & TemplateOptions)?, lists: boolean?) -> ListData,
	Serialize: (self: ListVariant, data: ListData, options: SerOptions?) -> buffer,
	Read: (self: ListVariant, b: buffer, offset: number?, options: SerOptions?, stop: number?) -> (ListData, number),
	Write: (self: ListVariant, b: buffer?, offset: number?, data: ListData, options: SerOptions?) -> (number, buffer),
	Bytes: (self: ListVariant, data: ListData, options: SerOptions?) -> number,
	Logic: (self: ListVariant, options: Versioning?) -> SchematizedList,
	SubSchema: (self: ListVariant, options: Versioning?) -> Variant,
	Variant: (self: ListVariant, version: number?) -> ListVariant,
	Build: (self: ListVariant) -> ListVariant,
	Type: (self: ListVariant) -> "List",

	schema: (self: ListVariant, schema: Variant|Schema, options: e.SerOptions?) -> (),
	tuple: (self: ListVariant, func: (tuple: TupleVariant) -> (), options: StructOptions?) -> ListVariant,
	dict: (self: ListVariant, func: (dict: DictVariant) -> (), options: StructOptions?) -> (),
	list: (self: ListVariant, func: (list: ListVariant) -> (), options: StructOptions?) -> (),

	brickcolor: (self: ListVariant, options: e.EntryOptions?) -> (),
	varchar: (self: ListVariant, options: e.EntryOptions?) -> (),
	color3: (self: ListVariant, options: e.EntryOptions?) -> (),
	buffer: (self: ListVariant, options: e.EntryOptions?) -> (),
	char: (self: ListVariant, options: e.LengthOptions) -> (),
	bool: (self: ListVariant, options: e.EntryOptions?) -> (),
	bits: (self: ListVariant, options: e.EntryOptions?) -> (),
	auto: (self: ListVariant, options: e.EntryOptions?) -> (),
	enum: (self: ListVariant, options: e.EnumOptions) -> (),
	id: (self: ListVariant, options: e.EntryOptions?) -> (),

	number: (self: ListVariant, options: e.EntryOptions?) -> (),
	float: (self: ListVariant, options: e.EntryOptions?) -> (),
	uint: (self: ListVariant, options: e.EntryOptions?) -> (),
	int: (self: ListVariant, options: e.EntryOptions?) -> (),

	numberVec3: (self: ListVariant, options: e.EntryOptions?) -> (),
	floatVec3: (self: ListVariant, options: e.EntryOptions?) -> (),
	uintVec3: (self: ListVariant, options: e.EntryOptions?) -> (),
	intVec3: (self: ListVariant, options: e.EntryOptions?) -> (),

	numberVec2: (self: ListVariant, options: e.EntryOptions?) -> (),
	floatVec2: (self: ListVariant, options: e.EntryOptions?) -> (),
	uintVec2: (self: ListVariant, options: e.EntryOptions?) -> (),
	intVec2: (self: ListVariant, options: e.EntryOptions?) -> (),

	qcframe: (self: ListVariant, options: e.EntryOptions?) -> (),
	angle: (self: ListVariant, options: e.EntryOptions?) -> (),
	lcframe: (self: ListVariant, options: e.EntryOptions?) -> (),
	cframe: (self: ListVariant, options: e.EntryOptions?) -> ()
}

local list_mt = { __index = {} :: ListMethods }

export type ListSchema = typeof(setmetatable({} :: ListSchemaProto, list_mt))
export type ListVariant = typeof(setmetatable({} :: ListVariantProto, list_mt))

-- Utils
export type Schematized = e.Schematized
export type Variant = DictVariant|ListVariant|TupleVariant
export type Schema = DictSchema|ListSchema|TupleSchema

export type SanitizeOptions = SerOptions & TemplateOptions & {
	Lists: boolean?
}

type Map = {[any]: {
	_data: DictEntry,
	_idx: number
}|Map}

local BUDDY_TABLE = table.freeze({})

-- An embedded schema without its own StrictPayload follows the parent's
local stricts = setmetatable({}, { __mode = "k" })
local function strictOf(ser: any?, strict: boolean?): any?
	if not strict or ser and ser.StrictPayload ~= nil then return ser end
	local key = ser or BUDDY_TABLE
	local out = stricts[key]
	if not out then
		out = if ser then table.clone(ser) else {}
		out.StrictPayload = true
		stricts[key] = out
	end
	return out
end
local templatePlans = setmetatable({}, { __mode = "k" })

local function getError(msg: any)
	if type(msg) ~= "string" then
		return tostring(msg)
	end

	return (string.gsub(msg, "^.-:%d+:?%s*", ""))
end

local function isListVariant(self: Variant): boolean
	return not (self :: DictVariant)._logical.entries
end

local function isDictVariant(t: Variant): boolean
	return not isListVariant(t)
end

local function isListSchema(logi: any): boolean
	return type(logi) == "table" and logi.type ~= nil
end

local function isDictSchema(logi: any): boolean
	return type(logi) == "table" and not isListSchema(logi)
end

local function isDictData(data: any): boolean
	if type(data) ~= "table" then return false end
	--for k, v in ipairs(data) do return false end -- Allows numbers as keys
	return true
end

local function processEntryType(t: Variant|e.EntryType, map: Map, key: string?, existingSchema: any?): SchematizedDict|SchematizedList|e.EntryType
	if type(t) ~= "string" then
		local subMap = map
		if key then
			map[key] = map[key] or { _sub = {} }
			subMap = (map[key] :: any)._sub
		end

		local schema = (type(existingSchema) == "table" and existingSchema) or {}
		if isListVariant(t :: Variant) then
			return this.schematizeList(schema, subMap, t :: ListVariant)
		end

		return this.schematizeDict(schema, subMap, t :: DictVariant)
	end

	return t
end

local function mergeLatest(old: {[string]: any}?, new: {[string]: any}?)
	if not old then return new or BUDDY_TABLE end
	if not new then return old end

	local merged = table.clone(old)
	for k, v in new do merged[k] = v end
	return merged
end

function this.hasCycle(targetBase: any, currentBase: any, visited: {[any]: boolean}?): boolean
	if not targetBase or not currentBase or type(currentBase) ~= "table" then return false end
	if targetBase == currentBase then return true end
	if currentBase._type == "Patch" then error("A patch can't be part of another schema") end

	-- Prevent infinite recursion on branches we've already checked
	local seen: {[any]: boolean} = visited or {}
	if seen[currentBase] then return false end
	seen[currentBase] = true

	-- Check inner variants
	if not currentBase._variants then return false end
	for _, variant: any in ipairs(currentBase._variants) do
		local logi = variant._logical
		if not logi then continue end
		
		if logi.entries then
			for _, entry: any in ipairs(logi.entries) do
				if entry.type == "schema" and entry.options and entry.options.Schema then
					local childBase = this.getBase(entry.options.Schema)
					if childBase and this.hasCycle(targetBase, childBase, seen) then return true end
					
				elseif type(entry.type) == "table" then
					local childBase = this.getBase(entry.type)
					if childBase and this.hasCycle(targetBase, childBase, seen) then return true end
				end
			end
		else
			local entry = logi :: any
			if entry.type == "schema" and entry.options and entry.options.Schema then
				local childBase = this.getBase(entry.options.Schema)
				if childBase and this.hasCycle(targetBase, childBase, seen) then return true end
				
			elseif type(entry.type) == "table" then
				local childBase = this.getBase(entry.type)
				if childBase and this.hasCycle(targetBase, childBase, seen) then return true end
			end
		end
	end

	return false
end

function this.getBase(self: any): Schema
	return self._base or self
end

function this.getVariant(self: any, variant: number): Variant
	local v = this.getBase(self)._variants[variant]
	if not v then error(`Variant v{variant} does not exist`) end
	return v
end

function this.versioning(self: any, options: Versioning?): _Versioning
	local options = options or BUDDY_TABLE :: Versioning
	local base = this.getBase(self)

	return {
		Variant = options.Variant or #base._variants,
		Engine = options.Engine or #e.versions
	}
end

function this.serialization(self: any, options: SerOptions?): _SerOptions
	local options = options or BUDDY_TABLE :: SerOptions
	return {
		Variant = options.Variant or #this.getBase(self)._variants,
		SkipSanitize = not not options.SkipSanitize,
		Engine = options.Engine or #e.versions,
		Mode = (options.Mode or "Flat") :: any,
		Compress = options.Compress
	}
end

-- [[ Headerless ]]
-- Write and Read share these: the variant and mode come from the options on both sides, not from the payload
local function headerless(options: any)
	if options.Compress then error("Write and Read don't compress: compress the buffer yourself, or use Serialize") end
	if options.ReadOnly then error("ReadOnly needs the header: use Load") end
	if options.Engine and options.Engine ~= #e.versions then
		error(`Write and Read only use Engine {#e.versions}, use Serialize for Engine {options.Engine}`)
	end
end

-- What Write and Read need, worked out once for each schema and mode: they are called for every message
type Plan = { op: any, clean: (data: any, mode: s.Mode, strict: boolean?) -> any, writing: s.Mode, reading: s.Mode }
local plans: {[any]: {[any]: Plan}} = {}

local function planOf(logi: Schematized, mode: any): Plan
	local list = plans[mode]
	local plan = list and list[logi]
	if plan then return plan end

	local op = e.compile(logi, mode) -- Refuses unknown modes
	if not list then
		list = setmetatable({}, { __mode = "k" }) :: any
		plans[mode] = list
	end
	local new: Plan = { op = op, clean = s.compile(logi), writing = s.writing(logi), reading = if mode == "Flat" then "Read" else "Own" }
	list[logi] = new
	return new
end

-- The logical schema of the options' Variant, nil when it is not built yet
function this.built(self: any, options: any?): any
	local base = self._base or self
	return base._cache[options and options.Variant or #base._variants]
end

function this.write(logi: Schematized, b: buffer?, offset: number?, data: any, options: any?): (number, buffer)
	this.writable(data)
	local options = options or BUDDY_TABLE
	headerless(options)

	local plan = planOf(logi, options.Mode or "Flat")
	local skip = options.SkipSanitize
	if not skip then
		data = if options.Template then this.sanitize(logi, data, options, "Lazy")
			else plan.clean(data, plan.writing, options.StrictPayload)
	end
	return e.write(plan.op, data, not skip, b, offset or 0)
end

function this.read(logi: Schematized, b: buffer, offset: number?, options: any?, stop: number?): (any, number)
	local options = options or BUDDY_TABLE
	headerless(options)

	local plan = planOf(logi, options.Mode or "Flat")
	local skip = options.SkipSanitize
	local data, at = e.read(plan.op, b, offset or 0, stop or buffer.len(b), not skip)
	if not skip then
		data = if options.Template then this.sanitize(logi, data, options, "Own")
			else plan.clean(data, plan.reading, options.StrictPayload)
	end
	return data, at
end

-- [[ Patches ]]
local patchPlans: {[any]: {[any]: Plan}} = {}

local function patchPlanOf(logi: any, options: any): Plan
	headerless(options)
	if options.Variant then error("A patch has no variants: it follows the latest one") end

	local mode = options.Mode or "Flat"
	local list = patchPlans[mode]
	local plan = list and list[logi]
	if plan then return plan end

	local op = e.compilePatch(logi, mode)
	if not list then
		list = setmetatable({}, { __mode = "k" }) :: any
		patchPlans[mode] = list
	end
	local new: Plan = { op = op, clean = s.compilePatch(logi), writing = s.writing(logi), reading = if mode == "Flat" then "Read" else "Own" }
	list[logi] = new
	return new
end

function this.warmPatch(logi: any)
	patchPlanOf(logi, BUDDY_TABLE)
end

function this.writePatch(logi: any, b: buffer?, offset: number?, data: any, options: any?): (number, buffer)
	this.writable(data)
	local options = options or BUDDY_TABLE
	local plan = patchPlanOf(logi, options)
	local skip = options.SkipSanitize
	if not skip then data = plan.clean(data, plan.writing, options.StrictPayload) end
	return e.write(plan.op, data, not skip, b, offset or 0)
end

function this.readPatch(logi: any, b: buffer, offset: number?, options: any?, stop: number?): (any, number)
	local options = options or BUDDY_TABLE
	local plan = patchPlanOf(logi, options)
	local skip = options.SkipSanitize
	local data, at = e.read(plan.op, b, offset or 0, stop or buffer.len(b), not skip)
	if not skip then data = plan.clean(data, plan.reading, options.StrictPayload) end
	return data, at
end

-- What each key of a patch is: the same for its fields when it can be patched too, false when it is whole
local shapes: {[any]: any} = setmetatable({}, { __mode = "k" }) :: any
local function shapeOf(logi: any): any
	local shape = shapes[logi]
	if shape then return shape end

	shape = {}
	for _, entry: any in ipairs(logi) do
		if entry.options and entry.options.Removed then continue end
		shape[entry.key] = if e.patchable(entry) then shapeOf(entry.type) else false
	end
	shapes[logi] = shape
	return shape
end

local function merge(shape: any, state: any, patch: any): any
	for key, value in patch do
		local sub = shape[key]
		if sub == nil then error(`Key {key} is not in the schema of this patch.`) end
		if sub then
			local current = state[key]
			state[key] = merge(sub, if type(current) == "table" then current else {}, value)
		else
			state[key] = value
		end
	end
	return state
end

-- Changes state in place, and returns it
function this.apply(logi: any, state: any, patch: any): any
	if type(state) ~= "table" then error(`State is not a dictionary: {state}`) end
	if type(patch) ~= "table" then error(`Patch is not a dictionary: {patch}`) end
	return merge(shapeOf(logi), state, patch)
end

-- Set by PackIt: gives a schema its tags
this.register = nil :: any

-- How data read from b is cleaned: see the modes of Schema/Sanitizer
function this.readMode(h: e.Header): s.Mode
	return if h.Engine == #e.versions and h.Mode == FLAT then "Read" else "Own"
end

-- Compiles the latest variant at Build, so schema mistakes surface there and not at the first save.
-- Older variants are only read for migrations: they compile when used
function this.warm(self: any)
	local base = this.getBase(self)
	local logic = base._cache[#base._variants]
	if not logic then return end
	s.compile(logic)
	e.prepare(logic)
end

-- [[ Newer data ]]
this.NEWER = e.NEWER

-- Whether this schema can read the payload: its Engine and Variant. Fields it doesn't know
-- are only found while reading, Load refuses them
function this.readable(self: any, b: buffer): (boolean, string?)
	if buffer.len(b) < 4 then return false, "not a PackIt payload" end
	local h = e.getHeader(b)
	if not e.versions[h.Engine] then return false, `Engine v{h.Engine} is not supported` end
	local count = #this.getBase(self)._variants
	if h.Variant > count then return false, `Variant v{h.Variant} is newer than v{count}` end
	return true
end

function this.header(self: any, b: buffer): e.Header
	local ok, why = this.readable(self, b)
	if not ok then e.newer(why :: string) end
	return e.getHeader(b)
end

-- [[ Read only ]]
-- Data loaded with ReadOnly: a frozen copy, its root marked so Serialize refuses it (table.clone keeps the mark).
-- The mark is a plain metatable: freeze refuses locked ones, and a frozen table can't change its metatable anyway
local READONLY, PARTIAL = table.freeze({}), table.freeze({})
local marks = { [false] = READONLY, [true] = PARTIAL }

local function frozen(v: any): any
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in v do out[k] = frozen(x) end
	return table.freeze(out)
end

function this.readOnly(data: any, partial: boolean): any
	if type(data) ~= "table" then return data end
	local out = {}
	for k, x in data do out[k] = frozen(x) end
	return table.freeze(setmetatable(out, marks[partial]))
end

function this.isReadOnly(data: any): boolean
	if type(data) ~= "table" then return false end
	local m = getmetatable(data)
	return m == READONLY or m == PARTIAL
end

function this.isPartial(data: any): boolean
	return type(data) == "table" and getmetatable(data) == PARTIAL
end

function this.writable(data: any)
	if this.isReadOnly(data) then
		error("Data loaded with ReadOnly can't be serialized: load it again without ReadOnly to save it")
	end
end

-- Options of Template: the second argument is the same as options.Lists
function this.templating(self: any, options: (Versioning & SanitizeOptions)?, lists: boolean?): SanitizeOptions
	local ser = this.versioning(self, options) :: any
	ser.Lists = not not (lists or options and options.Lists)
	ser.Template = true
	return ser
end

function this.variant(self: any, that: any, version: number?): Variant
	local base = this.getBase(self)
	local c = #base._variants

	local version = version or (c +1)
	if version <= c then error(`Variant v{version} already exists`) end
	if version > c +1 then error(`Variant v{version} must come after v{version -1}, the latest is v{c}`) end

	local v: Variant = that.variant(base)
	table.insert(base._variants :: {Variant}, v)
	return v
end

function this.schematizeList(logical: SchematizedList, map: Map, variant: ListVariant): SchematizedList
	local logic = variant._logical
	logical.schema = logic.schema

	if type(logical) == "table" then
		logical.options = if type(logical.options) == "table" 
			then mergeLatest(logical.options :: any, logic.options :: any) 
			else logic.options
	end

	local t = logic.type
	if not t then error("List type not specified") end
	logical.type = processEntryType(t, map, nil, logical.type)

	return logical
end

local function removed(options: any): boolean
	return options ~= nil and options.Removed == true
end

function this.schematizeDict(logical: SchematizedDict, map: Map, variant: DictVariant): SchematizedDict
	local seen = {}
	for _, e in variant._logical.entries do
		if string.sub(tostring(e.key), 1, 1) == "_" then error("Keys cannot start with '_'") end

		-- A field removed in this variant gave its name to this one: it takes a new slot, and the name
		if seen[e.key] then map[e.key] = nil end
		seen[e.key] = true

		local record: any = map[e.key]
		local v = processEntryType(e.type :: any, map, e.key :: any, record
			and record._data and record._data.type)

		record = map[e.key]
		local r: any = record and record._data or BUDDY_TABLE

		local options: any = mergeLatest(r.options, e.options :: any)
		if removed(options) and not removed(e.options) then -- Declared again: back in use
			options = table.clone(options)
			options.Removed = nil
		end

		local data: any = {
			options = options,
			schema = e.schema,
			key = e.key,
			type = v
		}

		if record and record._idx and logical[record._idx :: any] then
			logical[record._idx :: any] = data :: any
			record._data = data :: any
		else
			table.insert(logical :: any, data)
			if record then
				record._idx = #logical
				record._data = data :: any
			else
				map[e.key] = {
					_idx = #logical,
					_data = data,
					_sub = {}
				}
			end
		end
	end

	return logical
end

-- [[ Template ]]
-- Templates and migrations: what is missing or no longer valid takes the default value.
-- Anything else goes through the compiled sanitizer
local function getPlan(logi: any): any
	local plan = templatePlans[logi]
	if plan then return plan end

	plan = {}
	for _, entry: any in if logi.type then { logi } else logi do
		if not logi.type and removed(entry.options) then continue end
		local i = #plan +1
		local t = if type(entry.type) == "string" then e.getType(entry.type) else nil
		plan[i] = {
			key = entry.key,
			type = entry.type,
			kind = s.kind(entry),
			options = entry.options or BUDDY_TABLE,
			sanitizers = s.flatten(entry.options and entry.options.Sanitizers),
			entry = t,
			sanitize = if t then t:Sanitizer(entry.options or BUDDY_TABLE) else nil
		}
	end

	templatePlans[logi] = plan
	return plan
end

local function templateValue(field: any, value: any, name: string, lenient: boolean?): any
	local t, o = field.entry, field.options
	local function clean(v)
		return field.sanitize(s.apply(field.sanitizers, v, t, o))
	end

	local succ, res = pcall(clean, value)
	if not succ then -- Force default value
		local default = if o.Default == nil then s.fresh(t:Default()) else s.fresh(o.Default)
		succ, res = pcall(clean, default)
		if not succ and lenient then -- Enums without a valid Default keep a placeholder, Serialize refuses it
			succ, res = pcall(s.apply, field.sanitizers, default, t, o)
		end
	end

	if not succ then error(`Failed to sanitize data for {name}: {getError(res)}`) end
	return res
end

-- Custom sanitizers only see saved structures: losing a whole list would be worse than an error
local function templateStruct(field: any, value: any, options: SanitizeOptions): any
	if value then value = s.applyStruct(field.sanitizers, value, field.kind) end
	local action: any = if isListSchema(field.type) then
		this.templateList else this.templateDict

	return action(field.type, value or BUDDY_TABLE, options)
end

function this.templateList(logi: SchematizedList, data: ListData, options: SanitizeOptions): ListData
	if not s.isList(data) then error(`Data is not a list: {data}`) end
	local field = getPlan(logi)[1]
	local o = field.options

	if #data < 1 and options.Lists then -- One placeholder
		return { if type(field.type) ~= "string" then templateStruct(field, nil, options)
			elseif field.type == "schema" then o.Schema:Template(o.SerOptions, true)
			else templateValue(field, if o.Default == nil then s.fresh(field.entry:Default()) else s.fresh(o.Default), "index 1") }
	end

	local out = table.create(#data)
	for i, v in data do
		out[i] = if type(field.type) ~= "string" then templateStruct(field, v, options)
			elseif field.type == "schema" then -- A migration must keep the saved entries
				o.Schema:Load(s.applyStruct(field.sanitizers, v or BUDDY_TABLE, "schema"), strictOf(o.SerOptions, options.StrictPayload))
			else templateValue(field, v, `index {i}`)
	end
	return out
end

function this.templateDict(logi: SchematizedDict, data: DictData, options: SanitizeOptions): DictData
	if not isDictData(data) then error(`Data is not a dictionary: {data}`) end
	local out = {}

	for _, field in getPlan(logi) do
		local key, o = field.key, field.options
		local value = data[key]

		if type(field.type) ~= "string" then
			out[key] = templateStruct(field, value, options)
			continue
		end

		if value == nil then value = s.fresh(o.Default) end
		if field.type == "schema" then
			out[key] = if value == nil then o.Schema:Template(o.SerOptions, options.Lists)
				else o.Schema:Load(s.applyStruct(field.sanitizers, value, "schema"), strictOf(o.SerOptions, options.StrictPayload))
			continue
		end

		if value == nil then value = s.fresh(field.entry:Default()) end
		out[key] = templateValue(field, value, `key {key}`, true)
	end

	if options.StrictPayload then
		for key in data do
			if out[key] == nil then
				error(`Key {key} is not allowed in this section of the schema.`)
			end
		end
	end
	return out
end

function this.sanitize(logi: Schematized, data: any, options: SanitizeOptions?, mode: s.Mode): any
	if not options or not (options :: any).Template then
		return s.clean(logi, data, mode, options and options.StrictPayload)
	end

	return if isListSchema(logi) then
		this.templateList(logi :: SchematizedList, data, options)
		else this.templateDict(logi :: SchematizedDict, data, options)
end

return this
