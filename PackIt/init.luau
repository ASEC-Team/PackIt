--!strict
--!native

--[[
		# PackIt
		Define schemas, serialize,
		sanitize and compress data.
		
		by richiitalia
		~ Riky47#3355
		
		Version: see PackIt.VERSION
		(date of the last change).
]]

local Schema = require("@self/Schema")
local Dict = require("@self/Schema/Dict")
local List = require("@self/Schema/List")

local this, schemas = {}, {}
this.VERSION = "2026.12.25"
local configs = {}

export type Dict = Schema.DictVariant
export type List = Schema.ListVariant
export type Patch = Schema.PatchSchema

-- A schema seen through the type of its data: Load, Serialize and the rest take and return T.
-- Luau can't read T from the builder calls, so it is written once:
--   local Item: PackIt.Typed<ItemData> = PackIt.typed(ItemSchema)
export type Typed<T> = {
	Load: (self: Typed<T>, data: buffer | T, options: Schema.SerOptions?) -> T,
	Serialize: (self: Typed<T>, data: T, options: Schema.SerOptions?) -> buffer,
	Deserialize: (self: Typed<T>, data: buffer, options: (Schema.SerOptions | boolean)?) -> (T, number),
	Write: (self: Typed<T>, b: buffer?, offset: number?, data: T, options: Schema.SerOptions?) -> (number, buffer),
	Read: (self: Typed<T>, b: buffer, offset: number?, options: Schema.SerOptions?, stop: number?) -> (T, number),
	Bytes: (self: Typed<T>, data: T, options: Schema.SerOptions?) -> number,
	Template: (self: Typed<T>, options: (Schema.Versioning & Schema.TemplateOptions)?, lists: boolean?) -> T,
	Apply: (self: Typed<T>, state: T, patch: any) -> T,
	CanRead: (self: Typed<T>, data: buffer) -> (boolean, string?),
}

local function new(tag: string?, s: Schema.Variant): Schema.Variant
	if not tag then return s end
	assert(not schemas[tag], `Schema already exists for tag {tag}`)
	schemas[tag] = s
	return s
end

local function aliases(s: Schema.Variant, ...: string?)
	for i=1, select("#", ...) do
		new(select(i, ...), s)
	end
	
	return s
end

Schema.register = aliases

function this.dict(tag: string?, ...: string): Schema.DictVariant
	return aliases(Dict.new(), tag, ...) :: Schema.DictVariant
end

function this.list(tag: string?, ...: string): Schema.ListVariant
	return aliases(List.new(), tag, ...) :: Schema.ListVariant
end

function this.tuple(tag: string?, ...: string): Schema.TupleVariant
	return aliases(Dict.new(true), tag, ...) :: Schema.TupleVariant
end

function this.fromLogic(type: Schema.SchemaTypes, logic: Schema.Schematized, tag: string?, ...: string): Schema.Variant
	if type == "List" then
		return aliases(List.fromLogic(logic :: Schema.SchematizedList), tag, ...)
	end
	return aliases(Dict.fromLogic(logic :: Schema.SchematizedDict, type == "Tuple"), tag, ...)
end

-- The same schema, typed: no copy, no cost
function this.typed<T>(schema: Schema.Variant): Typed<T>
	if not Schema.getBase(schema)._type then
		error("Provided parameter schema is not a valid schema type.")
	end
	return schema :: any
end

function this.set(schema: Schema.Variant, tag: string, ...: any)
	if not tag then error("Tag is required to store a schema.") end
	if not Schema.getBase(schema)._type then
		error("Provided parameter schema is not a valid schema type.")
	end
	
	return aliases(schema, tag, ...)
end

-- Errors of data written by a newer schema or PackIt: refused so an older server never saves over it
function this.isNewer(err: any): boolean
	return string.find(tostring(err), Schema.NEWER, 1, true) ~= nil
end

-- Data loaded with ReadOnly, which Serialize refuses. Partial: fields this schema doesn't know were left out
function this.isReadOnly(data: any): boolean return Schema.isReadOnly(data) end
function this.isPartial(data: any): boolean return Schema.isPartial(data) end

function this.get(tag: string): Schema.Variant
	local s = schemas[tag]
	assert(s, `Schema does not exists for tag {tag}`)
	return s
end

_G.ASEC = _G.ASEC or {}
_G.ASEC.PackIt = this
return this
