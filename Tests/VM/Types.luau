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
		Classes marks cases that use the experimental user-defined classes: they compile with classes enabled, the reference is
		the stock Luau command line with the class flags on, and only engines that support classes run them.
]]

export type Case = {
	Name: string,
	Source: string,
	Arguments: { unknown }?,
	DefaultCompileOnly: boolean?,
	Classes: boolean?,
}

export type Test = {
	Name: string,
	Run: () -> (),
}

return {}
