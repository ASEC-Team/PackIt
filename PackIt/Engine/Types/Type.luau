--!strict
--!native

local e = require("../Enums")
local s = e.Sanitizers

local this, methods = {}, {}

export type Sanitizers = {((value: any, type: string) -> any?)|Sanitizers}
export type EntryType = string -- Supposed to be "type1"|"type2"|...

export type IntSizes = e.ByteSize|e.WordSize|e.TriByteSize|e.DWordSize
export type FloatSizes = e.DWordSize|e.QWordSize
export type Sizes = IntSizes|e.QWordSize
export type ByteSize = e.ByteSize
export type NoneSize = e.NoneSize

-- Had to repeat stuff cuz it messes up the front-end api typecheck
export type LengthOptions = {
	Sanitizers: Sanitizers?,
	Removed: boolean?, -- Kept in the layout, hidden from the data
	Default: any?,

	Length: number?,
	Lenght: number? -- Old spelling of Length, still read
}
export type LenghtOptions = LengthOptions

export type EntryOptions = {
	Sanitizers: Sanitizers?,
	Removed: boolean?, -- Kept in the layout, hidden from the data
	Round: number?,
	Default: any?,
	Size: Sizes?
}

export type EnumOptions = {
	Sanitizers: Sanitizers?,
	Removed: boolean?, -- Kept in the layout, hidden from the data
	Default: any?,
	Size: Sizes?,

	Values: Enum|{string}
}

export type UnifiedEntryOptions = {
	Values: Enum|{string|EnumItem}?,
	Length: number?,
	Lenght: number?,
	Index: number?

} & EntryOptions

-- Options are a ParserOptions; typed any so each parser can narrow them (or take none)
export type Lenght = (value: any, options: any) -> number
export type Write = (buffer: buffer, offset: number, value: any, options: any) -> number?
export type Read = (buffer: buffer, offset: number, options: any) -> (any, number?)
export type ParserOptions = {
	options: UnifiedEntryOptions?,
	size: number?,
	tag: string?,
	value: any?
}

export type Parser = {
	type: ((value: any, options: any) -> any)?, -- auto: the Entry a value is written as
	prepare: ((value: any, options: any) -> (any, number, any, any, number))?, -- auto: everything a write needs
	raw: ((value: any, options: any) -> any)?,
	lenght: Lenght?,
	size: number?,
	write: Write,
	read: Read
}

type Parsers = {[number]: Parser}
export type Entry = {
	_san: {e.Sanitizer}?,
	_variants: {[string]: Entry},
	name: EntryType,
	_this: Parsers,
	_def: number,
	_val: any?,

	Variant: (self: Entry, tag: string, defParser: number, parsers: Parsers) -> (),
	Parser: (self: Entry, options: ParserOptions?) -> Parser,
	Write: (self: Entry, b: buffer, offset: number, value: any, options: ParserOptions?) -> number,
	Read: (self: Entry, b: buffer, offset: number, options: ParserOptions?) -> (any, number),
	Bytes: (self: Entry, value: any?, options: ParserOptions?) -> number,
	Sanitizer: (self: Entry, options: EntryOptions) -> (val: any) -> any,
	Sanitize: (self: Entry, val: any, options: EntryOptions) -> any,
	Default: (self: Entry) -> any,
	Type: (self: Entry, val: any?, options: EntryOptions?) -> string,
	RawValue: (self: Entry, val: any, options: ParserOptions) -> any
}

local function getSizes(self: Entry)
	local sizes = {}
	for key, _ in self._this do
		table.insert(sizes, key)
	end
	return sizes
end

local function getParser(self: Entry, size: number?): Parser
	local s = self._this[size or self._def]
	
	if not s then
		error(`Invalid size {size} for type {self.name}, accepts: {
			table.concat(getSizes(self), ", ")}`)
	end

	return s
end

local function getVariant(self: Entry, tag: string?): Entry
	return tag and self._variants[tag] or self
	--[[ if not tag then return self end
	local v = self._variants[tag]
	assert(v, `Unknown variant {tag} of type {self.name}`)
	return v ]]
end

local function useOptions(self: Entry, options: ParserOptions?): Parser
	if not options then return getParser(self) end
	return getParser(getVariant(self, options.tag), options.size)
end

function methods.Variant(self: Entry, tag: string, defParser: number, parsers: Parsers)
	self._variants[tag] = this.new(self.name, defParser, parsers)
end

function methods.Parser(self: Entry, options: ParserOptions?): Parser
	return useOptions(self, options)
end

function methods.Write(self: Entry, b: buffer, offset: number, value: any, options: ParserOptions?): number
	local parser = useOptions(self, options)
	local off = parser.write(b, offset, value, options)
	return off or offset + (parser.lenght
		and parser.lenght(value, options)
		or parser.size or 0) --(self :: Entry):Bytes(value, options) :: number
end

function methods.Read(self: Entry, b: buffer, offset: number, options: ParserOptions?): (any, number)
	local parser = useOptions(self, options)
	local res, off = parser.read(b, offset, options)
	return res, off or offset +(parser.size or 0)
end

function methods.Bytes(self: Entry, value: any?, options: ParserOptions?): number
	local parser = useOptions(self, options)
	return parser.lenght and parser.lenght(value, options)
		or parser.size or 0
end

-- Resolves the options once: compiled checks keep the result, :Sanitize resolves them on every call
function methods.Sanitizer(self: Entry, options: EntryOptions): (val: any) -> any
	local found = self._san
	if not found then return function(val) return val end end
	local sanitizers: {e.Sanitizer} = found

	local opt = table.clone(options :: any)
	opt.Size = opt.Size or e.Sizes[self._def :: any]
	local parser, raws = getParser(self), { options = options :: any }
	local toRaw, auto = parser.raw, self.name == "auto"
	local name = self.name

	return function(val)
		local typeName = if auto then (parser :: any).type(val, opt) else name
		local raw = if toRaw then toRaw(val, raws) else val
		for _, sanit in sanitizers do
			local v = sanit(raw, typeName, opt)
			val = if v == nil then val else v
		end
		return val
	end
end

function methods.Sanitize(self: Entry, val: any, options: EntryOptions): any
	if not self._san then return val end
	return self:Sanitizer(options)(val)
end

function methods.Default(self: Entry): any
	if self._val == nil then return "?" end -- false is a value (bool)
	return self._val
end

function methods.Type(self: Entry, val: any?, options: EntryOptions?)
	local t = self
	if t.name == "auto" then -- ONLY AUTO HAS THIS
		local parser = useOptions(self)
		t = (parser :: any).type(val, options)
	end
	
	return t.name
end

function methods.RawValue(self: Entry, val: any, options: ParserOptions)
	local parser = useOptions(self)
	return parser.raw and parser.raw(val, options) or val
end

local metatable = { __index = methods }

function this.new(name: string, defParser: number, parsers: Parsers, defaultValue: any?, sanitizers: {e.Sanitizer}?): Entry
	for size, v in parsers do
		v.size = v.size or size
	end

	return table.freeze(setmetatable({
		_val = defaultValue,
		_san = sanitizers,
		_def = defParser,
		_this = parsers,
		_variants = {},
		name = name

	}, metatable)) :: any
end

return this

--[[function this.new(name: string, fields: {Entry}): Entry
	local t = { name = name, size = 0 }
	for _, property in fields do
		t.size += property.size
	end
	
	function t.write(b: buffer, offset: number, ...: any)
		for _, field in fields do
			field.write(b, offset, ...)
			offset += field.size
		end
	end

	function t.read(b: buffer, offset: number): ...any
		local values = {}
		
		for _, field in fields do
			table.insert(values,
				field.read(b, offset))
			
			offset += field.size
		end
		
		return table.unpack(values)
	end
	
	return table.freeze(t) :: Entry
end]]