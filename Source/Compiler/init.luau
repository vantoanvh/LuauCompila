--!strict
--!optimize 2
--!native

--[[
	Compiles Luau source to the bytecode upstream `luau-compile` produces for the same options.

	Invariants
		Throws upstream's first syntax or compile error as `(line,column): Kind: message`, one-based.
]]

const Parse = require("./Ast")
const CompileOrThrow = require("@self/Compiler")

export type Options = CompileOrThrow.Options

const function Compile(Source: string, Options: Options?): buffer
	return CompileOrThrow(Parse(Source, Options ~= nil and Options.userDefinedClasses), Options)
end

return Compile
