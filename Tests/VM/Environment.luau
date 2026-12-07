--!optimize 2
--!nocheck
--!nolint UnknownGlobal

--[[
	Builds the global table handed to every test chunk and benchmark workload.

	Invariants
		Every call returns a fresh table so SETGLOBAL in one run never leaks into another.
		Only deterministic standard libraries are exposed; no I/O, clocks, or randomness seeds.
]]

const Luau = require("@lute/luau")

const Pairs, Ipairs = Luau.load(Luau.compile("return pairs, ipairs"), "=Builtins")()

const function NewEnvironment(): { [string]: unknown }
	return {
		assert = assert,
		error = error,
		pcall = pcall,
		xpcall = xpcall,
		select = select,
		type = type,
		typeof = typeof,
		tostring = tostring,
		tonumber = tonumber,
		next = next,
		pairs = Pairs,
		ipairs = Ipairs,
		rawget = rawget,
		rawset = rawset,
		rawequal = rawequal,
		rawlen = rawlen,
		setmetatable = setmetatable,
		getmetatable = getmetatable,
		newproxy = newproxy,
		math = math,
		string = string,
		table = table,
		coroutine = coroutine,
		bit32 = bit32,
		buffer = buffer,
		utf8 = utf8,
		vector = vector,
	}
end

return NewEnvironment
