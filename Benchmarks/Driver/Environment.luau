--!optimize 2
--!strict

--[[
	Builds the global table handed to the virtual machines that take one: VM, BakedVM, Fiu and Finu.

	Design Notes
		The guest's globals are listed as data and resolved at run time: workloads may use globals this project's own
		code does not.
]]

const Names = {
	"assert", "error", "pcall", "xpcall", "select", "type", "typeof", "tostring", "tonumber", "next", "pairs", "ipairs", "unpack",
	"rawget", "rawset", "rawequal", "rawlen", "setmetatable", "getmetatable", "newproxy",
	"math", "string", "table", "coroutine", "bit32", "buffer", "utf8", "vector",
}

const Resolve = assert(loadstring(`return {table.concat(Names, ", ")}`))
const Values = { Resolve() }
const Template: { [string]: unknown } = {}

for Index, Name in Names do
	Template[Name] = Values[Index]
end

--// a fresh table per call, so globals written by one run never reach another
const function NewEnvironment(): { [string]: unknown }
	return table.clone(Template)
end

return NewEnvironment
