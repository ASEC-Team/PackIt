--!strict
--!native

--[[
	A patch of a dictionary schema: the same fields, each one can be left out.
	Made by Schema:Patch(). It has no variants and no header, so it only writes and reads:
	what is saved, or sent between servers of different versions, has to be a whole record.

	- Absent fields stay absent: no Default, no error.
	- Inline dictionaries can be patched too. Lists, tuples, embedded schemas and dictionaries
	  with their own Sanitizers are always whole, see Engine/Enums.patchable.
]]

local u = require("./")
local this, methods = {}, {}

-- The source's latest fields, also when it changed and was built again
local function logicOf(self: any): any
	local source = self._source
	return u.built(source) or source:Logic()
end

function methods.Write(self: any, b: buffer?, offset: number?, data: any, options: any?): (number, buffer)
	return u.writePatch(logicOf(self), b, offset, data, options)
end

function methods.Read(self: any, b: buffer, offset: number?, options: any?, stop: number?): (any, number)
	return u.readPatch(logicOf(self), b, offset, options, stop)
end

function methods.Apply(self: any, state: any, patch: any): any
	return u.apply(logicOf(self), state, patch)
end

-- The whole record: what a full send looks like
function methods.Template(self: any, options: any?, lists: boolean?): any
	return self._source:Template(options, lists)
end

-- Compiles it ahead of the first use
function methods.Build(self: any): any
	u.warmPatch(logicOf(self))
	return self
end

function methods.Type(self: any): "Patch"
	return "Patch"
end

for _, name in { "Serialize", "Deserialize", "Load", "Bytes", "CanRead", "Logic", "SubSchema", "Variant", "Patch" } do
	(methods :: any)[name] = function()
		error(`A patch has no :{name}(), only Write, Read, Apply and Template: use the schema it was made from`, 2)
	end
end

local metatable = { __index = methods }

function this.new(source: any): any
	local base = u.getBase(source) :: any
	if base._type ~= "Dict" then error(`Only dictionary schemas can be patched, got a {base._type}`) end
	return setmetatable({ _type = "Patch", _source = base._variants[1] }, metatable)
end

return this
