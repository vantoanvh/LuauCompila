--!optimize 2
--!strict

--[[
	Compiles Luau source to bytecode with this repository's compiler, Source/Compiler, so every engine under test runs its output.

	Invariants
		Options map one-to-one onto the compiler's optimizationLevel, debugLevel and typeInfoLevel (luau-compile -O, -g, -t).
		Classes turns on the experimental user-defined classes (userDefinedClasses), which emit bytecode version 100.
		Bytecode is cached in memory, keyed by the options and the source, so a case compiles once per profile across engines.
		Compile errors propagate as the compiler's `(line,column): Kind: message` error.
]]

const CompileSource = require("../../Source/Compiler")

export type Options = {
	OptimizationLevel: number?,
	DebugLevel: number?,
	TypeLevel: number?,
}

const Cache: { [string]: string } = {}

const function Compile(Source: string, Options: Options?, Classes: boolean?): string
	const Given: Options = Options or {}
	const Key = `{Given.OptimizationLevel} {Given.DebugLevel} {Given.TypeLevel} {Classes}\n{Source}`

	if const Cached = Cache[Key] then
		return Cached
	end

	const Bytecode = buffer.tostring(CompileSource(Source, {
		optimizationLevel = Given.OptimizationLevel,
		debugLevel = Given.DebugLevel,
		typeInfoLevel = Given.TypeLevel,
		["userDefinedClasses"] = Classes,
	}))

	Cache[Key] = Bytecode

	return Bytecode
end

return Compile
