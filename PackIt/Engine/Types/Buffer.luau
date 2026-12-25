--!strict
--!native

local this = {}

function this.writeu24(buf: buffer, offset: number, value: number)
	buffer.writeu8(buf, offset, bit32.band(value, 0xFF))
	buffer.writeu8(buf, offset + 1, bit32.extract(value, 8, 8))
	buffer.writeu8(buf, offset + 2, bit32.rshift(value, 16))
end

function this.readu24(buf: buffer, offset: number): number
	local b1 = buffer.readu8(buf, offset)
	local b2 = buffer.readu8(buf, offset + 1)
	local b3 = buffer.readu8(buf, offset + 2)

	return bit32.bor(
		b1,
		bit32.lshift(b2, 8),
		bit32.lshift(b3, 16)
	)
end

function this.writei24(buf: buffer, offset: number, value: number)
	local uvalue = bit32.band(value, 0xFFFFFF)

	buffer.writeu8(buf, offset, bit32.band(uvalue, 0xFF))
	buffer.writeu8(buf, offset + 1, bit32.extract(uvalue, 8, 8))
	buffer.writeu8(buf, offset + 2, bit32.rshift(uvalue, 16))
end

function this.readi24(buf: buffer, offset: number): number
	local b1 = buffer.readu8(buf, offset)
	local b2 = buffer.readu8(buf, offset + 1)
	local b3 = buffer.readu8(buf, offset + 2)

	local uvalue = bit32.bor(
		b1,
		bit32.lshift(b2, 8),
		bit32.lshift(b3, 16)
	)

	if bit32.btest(uvalue, 0x800000) then
		return uvalue - 0x1000000
	end

	return uvalue
end

-- 16-bit floats: 1 sign bit, 5 of exponent, 10 of mantissa. Up to 65504, about 3 digits
local POWERS = table.create(30)
for e = 1, 30 do POWERS[e] = 2 ^(e -25) end

function this.writef16(buf: buffer, offset: number, value: number)
	local abs, bits = math.abs(value), 0
	if value ~= value then
		bits = 0x7E00
	elseif abs >= 65520 then -- Rounds past the biggest one
		bits = 0x7C00
	elseif abs < 2 ^-14 then
		bits = math.round(abs *2 ^24)
	else
		local mantissa, exponent = math.frexp(abs) -- mantissa from .5 to 1
		bits = (exponent +14) *1024 +math.round(mantissa *2048) -1024 -- Rounding up to 2048 is the next exponent
	end
	
	buffer.writeu16(buf, offset, if value < 0 then bits +0x8000 else bits)
end

function this.readf16(buf: buffer, offset: number): number
	local bits = buffer.readu16(buf, offset)
	local sign = 1
	if bits >= 0x8000 then
		bits -= 0x8000
		sign = -1
	end
	
	local exponent, mantissa = bits // 1024, bits %1024
	if exponent == 0 then return sign *mantissa *2 ^-24 end
	if exponent == 31 then return if mantissa == 0 then sign *math.huge else 0 /0 end
	return sign *(1024 +mantissa) *POWERS[exponent]
end

return this
