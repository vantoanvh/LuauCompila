--!optimize 2
--!strict

--[[
	One adapter per compiler under test. An adapter takes the compiler's module and returns a function from source to
	bytecode that throws on a compile error.

	Invariants
		All compile at optimization level 2 and debug level 1. Our compiler has no flags and matches the upstream command
		line, which turns every `Luau*` fast flag on. The rivals default to the engine's flag values, so each has two
		adapters: as shipped, and switched over to every flag on.
]]

const OuroCompilerFlags: { [string]: boolean } = {}
const OuroGrammarFlags: { [string]: boolean } = {}

-- from Compiler.h:CompileOptions
const OwnOptions = { optimizationLevel = 2, debugLevel = 1 }

-- from ouro/src/Types.luau:CompileOptions
const OuroShippedOptions = { optimizationLevel = 2, debugLevel = 1 }

-- from ouro/src/Types.luau:CompileOptions
const OuroFlaggedOptions = { optimizationLevel = 2, debugLevel = 1, flags = OuroCompilerFlags, parseOptions = { profile = OuroGrammarFlags } }

-- from luauception/src/luau_entrypoint/LuauCompiler.luau:LuauCompileOptions
const LuauCeptionOptions = { OptimizationLevel = 2, DebugLevel = 1 }

export type Compile = (Source: string) -> string

type OwnCompiler = (Source: string, Options: typeof(OwnOptions)) -> buffer

-- from ouro/src/init.luau:compile
type Ouro = {
	compile: (Source: string, Options: { [string]: unknown }) -> (string?, string?),
	Compiler: { CompilerFlags: { [string]: unknown } },
	Profiles: { named: { upstream: { [string]: boolean } } },
}

-- from luauception/src/luau_entrypoint/LuauCompiler.luau:LuauCompiler
type Instance = {
	WASM: { luauception_flags_reset: () -> () },
	Compile: (self: Instance, Source: string, Options: typeof(LuauCeptionOptions)) -> string,
}

-- from luauception/src/luau_entrypoint/LuauCompiler.luau:new
type LuauCeptionModule = { new: () -> Instance }

--// bytecode starting with a zero byte carries the error message
const function Unwrap(Bytecode: string): string
	if string.byte(Bytecode, 1) == 0 then
		error(string.sub(Bytecode, 2), 0)
	end

	return Bytecode
end

const function Own(Compiler: OwnCompiler): Compile
	return function(Source: string): string
		return buffer.tostring(Compiler(Source, OwnOptions))
	end
end

const function CompileOuro(Ouro: Ouro, Options: { [string]: unknown }): Compile
	return function(Source: string): string
		const Bytecode, Message = Ouro.compile(Source, Options)

		return Unwrap(assert(Bytecode, Message))
	end
end

const function OuroShipped(Ouro: Ouro): Compile
	return CompileOuro(Ouro, OuroShippedOptions)
end

const function OuroFlagged(Ouro: Ouro): Compile
	for Name, Value in Ouro.Compiler.CompilerFlags do
		if type(Value) == "boolean" and string.find(Name, "^Luau") then
			OuroCompilerFlags[Name] = true
		end
	end

	for Name in Ouro.Profiles.named.upstream do
		if string.find(Name, "^Luau") then
			OuroGrammarFlags[Name] = true
		end
	end

	return CompileOuro(Ouro, OuroFlaggedOptions)
end

const function CompileLuauCeption(Instance: Instance): Compile
	return function(Source: string): string
		return Unwrap(Instance:Compile(Source, LuauCeptionOptions))
	end
end

const function LuauCeptionShipped(LuauCompiler: LuauCeptionModule): Compile
	return CompileLuauCeption(LuauCompiler.new())
end

const function LuauCeptionFlagged(LuauCompiler: LuauCeptionModule): Compile
	const Instance = LuauCompiler.new()

	Instance.WASM.luauception_flags_reset()

	return CompileLuauCeption(Instance)
end

return {
	Own = Own,
	OuroShipped = OuroShipped,
	OuroFlagged = OuroFlagged,
	LuauCeptionShipped = LuauCeptionShipped,
	LuauCeptionFlagged = LuauCeptionFlagged,
}
