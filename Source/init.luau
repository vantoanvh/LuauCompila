--!strict
--!optimize 2

--[[
	The package entry point: the compiler and the interpreter that runs its bytecode.

	Design Notes
		BakedVM is left out so the package loads without it; require it as `Source/BakedVM`.
]]

const Compile = require("@self/Compiler")
const VM = require("@self/VM")

export type Options = Compile.Options

return {
	Compile = Compile,
	VM = VM,
}
