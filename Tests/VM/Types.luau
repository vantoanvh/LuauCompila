--!optimize 2
--!strict

--[[
	Shared test types.

	Design Notes
		A Case supplies Source, which each engine compiles itself: the stock Luau VM through lute's compiler,
		engines under test through Source/Compiler with the configuration's compile options.
		Every engine's result is compared against the stock Luau VM, so cases need no expected values.
		DefaultCompileOnly marks cases whose result depends on which opcodes the compiler picks (for example POWK fast paths or
		DUPCLOSURE closure sharing), so they only run under configurations that use the default compile options.
]]

export type Case = {
	Name: string,
	Source: string,
	Arguments: { unknown }?,
	DefaultCompileOnly: boolean?,
}

export type Test = {
	Name: string,
	Run: () -> (),
}

return {}
