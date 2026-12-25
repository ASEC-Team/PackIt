--!strict
--!native

--[[
	Engine v2, Flat and Nested.

	Schemas are compiled once into closures, then written in a single pass
	into a growable scratch buffer (no size pass, embedded schemas are
	written in place). The field bytes are the same as v1, the structure:

	- Flat: fields one after another, nothing else. Any schema change needs
	  a Variant.
	- Nested: every dict / tuple and embedded schema starts with its byte length. New fields can be
	  appended at the end of any dict without a Variant (give them a Default),
	  and an older schema skips the fields it doesn't know, in lists too.

	Lists are a count, then their items: the items that can gain fields carry their own length.
	Lengths and counts are 1 byte under 255, else 255 + 2 bytes, else 255 + 0xFFFF + 4 bytes.
]]

local c = require("@self/Compiler")
local t = require("./Types")

local this = {}

-- Returns the payload, header included
function this.encode(logic: t.Schematized, data: t.Data, options: t._SerOptions): buffer
	local op = c.compile(logic, options.Mode :: any)
	if op.wsize then -- Every field has a fixed size: straight into the final buffer
		local b = buffer.create(c.HEADER +op.wsize)
		c.writeHeader(b, 0, options.Variant, options.Mode :: any);
		(op.write :: any)(b, c.HEADER, data)
		return b
	end

	local w = c.acquire(not options.SkipSanitize)
	local offset = c.header(w, 0, options.Variant, options.Mode :: any)
	offset = c.put(op, w, offset, data)

	local b = buffer.create(offset)
	buffer.copy(b, 0, w.b, 0, offset)
	c.release(w)
	return b
end

-- Same as encode, without keeping the result
function this.bytes(logic: t.Schematized, data: t.Data, options: t._SerOptions): number
	local w = c.acquire(not options.SkipSanitize)
	local offset = c.header(w, 0, options.Variant, options.Mode :: any)
	offset = c.put(c.compile(logic, options.Mode :: any), w, offset, data)

	c.release(w)
	return offset
end

this.compile, this.compilePatch = c.compile, c.compilePatch

-- Writes the fields at offset, without a header. b nil: a new buffer that ends where the data ends.
-- Returns where the data ends, and the buffer: a bigger copy (up to there) when b had no room
-- op: what compile returned, the caller keeps it
function this.write(op: any, data: t.Data, clean: boolean, b: buffer?, offset: number): (number, buffer)
	local size = op.wsize
	if size and (not b or offset +size <= buffer.len(b)) then
		local b = b or buffer.create(offset +size);
		(op.write :: any)(b, offset, data)
		return offset +size, b
	end

	if b then
		local w = { b = b, cap = buffer.len(b), clean = clean }
		return c.put(op, w, offset, data), w.b
	end

	local w = c.acquire(clean)
	local stop = c.put(op, w, offset, data)
	local out = buffer.create(stop)
	buffer.copy(out, offset, w.b, offset, stop -offset)
	c.release(w)
	return stop, out
end

-- Reads what write wrote, never past stop
function this.read(op: any, b: buffer, offset: number, stop: number, clean: boolean): (t.Data, number)
	if offset < 0 or stop > buffer.len(b) or offset +(op.rsize or 0) > stop then
		error("Corrupted payload: out of bounds")
	end

	local size = op.rsize
	if size then return op.read(b, offset), offset +size end

	local data, at = op.get(b, offset, stop, clean)
	if at > stop then error("Corrupted payload: overrun") end
	return data, at
end

-- clean: the caller sanitizes the result, embedded schemas included
-- ctx: { Lenient = true } skips the fields this schema doesn't know instead of refusing, and sets ctx.Partial
function this.decode(logic: t.Schematized, b: buffer, offset: number, mode: t.Mode, clean: boolean, ctx: any?): (t.Data, number)
	return c.get(c.compile(logic, mode), b, offset, buffer.len(b), clean, ctx)
end

-- Compiles both modes ahead of the first use
function this.prepare(logic: t.Schematized)
	c.compile(logic, "Nested")
	c.compile(logic, "Flat")
end

return this
