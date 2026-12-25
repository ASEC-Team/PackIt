--!strict

--[[
	Removed fields: `{ Removed = true }` keeps a field in the layout without exposing it.
	Readers skip it, writers write its blank value: its Default when valid, else the cheapest
	valid value of its type. Nested leaves it out when nothing live follows it.
]]

local t = require("./Types")
local this = {}

function this.removed(entry: any): boolean
	return entry.options ~= nil and entry.options.Removed == true
end

local function leaf(entry: any): any
	local options = entry.options
	local type_ = t[entry.type]
	local clean = type_:Sanitizer(options)

	local candidates = { options.Default, type_:Default() }
	local values = options.Values
	if typeof(values) == "Enum" then table.insert(candidates, (values :: any):GetEnumItems()[1])
	elseif type(values) == "table" then table.insert(candidates, values[1]) end

	for _, v in candidates do
		if v == nil or v == "?" then continue end
		local ok, res = pcall(clean, v)
		if ok then return res end
	end
	error(`Removed field {entry.key} has no value it can be written with, give it a valid Default`)
end

-- The value written in place of a removed field
local values: {[any]: any} = setmetatable({}, { __mode = "k" }) :: any
function this.value(entry: any): any
	local cached = values[entry]
	if cached ~= nil then return cached end
	cached = this.compute(entry)
	values[entry] = cached
	return cached
end

function this.compute(entry: any): any
	local type_ = entry.type
	if type(type_) == "table" then
		if type_.type then return {} end -- List

		local out = {}
		for _, sub in type_ do out[sub.key] = this.compute(sub) end
		return out
	end
	if type_ == "schema" then return entry.options.Schema:Template(entry.options.SerOptions) end
	return leaf(entry)
end

-- Whether the logic, or anything inside it, has removed fields
local found: {[any]: boolean} = setmetatable({}, { __mode = "k" }) :: any
function this.has(logic: any): boolean
	local cached = found[logic]
	if cached ~= nil then return cached end

	local res = false
	for _, entry: any in if logic.type then { logic } else logic do
		if this.removed(entry) or type(entry.type) == "table" and this.has(entry.type) then
			res = true
			break
		end
	end
	found[logic] = res
	return res
end

-- Keys of removed fields that no live field reuses: what Engine 1 reads and must drop
local deads: {[any]: {string}} = setmetatable({}, { __mode = "k" }) :: any
function this.dead(logic: any): {string}
	local cached = deads[logic]
	if cached then return cached end

	local live, out = {}, {}
	for _, entry in logic do
		if not this.removed(entry) then live[entry.key] = true end
	end
	for _, entry in logic do
		if this.removed(entry) and not live[entry.key] then table.insert(out, entry.key) end
	end
	deads[logic] = out
	return out
end

return this
