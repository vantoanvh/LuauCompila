--!optimize 2
--!nocheck

--[[
	Registers every interpreter that tests and benchmarks run: the stock Luau VM as the reference, plus the engines under test.

	Design Notes
		Adding an engine means adding one entry to Subjects; Load compiles the source itself and returns a function with the chunk's call behavior.
		Configurations vary both engine settings and the Source/Compiler options, so each case also runs on -O0/-O2 and -g0/-g2 bytecode.
		ParseError splits an engine's error text into the message and, when the engine reports one, the source line.
]]

const Compile = require("./Compiler")
const Fiu = require("./Fiu")
const VM = require("../../Source/VM")
const BakedVM = require("../../Source/BakedVM")
const Luau = require("@lute/luau")

export type Configuration = {
	Name: string,
	ErrorHandling: boolean?,
	UseImportConstants: boolean?,
	ReuseClosures: boolean?,
	Compile: Compile.Options?,
}

export type Engine = {
	Name: string,
	Load: (Source: string, Env: { [string]: unknown }, Config: Configuration) -> (...unknown) -> ...unknown,
	Supports: (Config: Configuration) -> boolean,
	Normalize: (Text: string) -> string,
	ParseError: (Message: unknown) -> (string, number?),
}

const ChunkName = "=Case"

const Configurations: { Configuration } = {
	{ Name = "default" },
	{ Name = "raw", ErrorHandling = false },
	{ Name = "import-constants", UseImportConstants = true },
	{ Name = "O0-g2", Compile = { OptimizationLevel = 0, DebugLevel = 2 } },
	{ Name = "O2-g1", Compile = { OptimizationLevel = 2, DebugLevel = 1 } },
	{ Name = "O1-g0", Compile = { OptimizationLevel = 1, DebugLevel = 0 } },
}

const function LoadReference(Source: string, Env: { [string]: unknown }, Config: Configuration): (...unknown) -> ...unknown
	return Luau.load(Luau.compile(Source), ChunkName, Env)
end

const function NormalizeReference(Text: string): string
	return (string.gsub(Text, "Case:%d+: ", ""))
end

const function ParseReferenceError(Message: unknown): (string, number?)
	if type(Message) ~= "string" then
		return tostring(Message), nil
	end

	return NormalizeReference(Message), tonumber(string.match(Message, "^Case:(%d+): "))
end

const function CreateVector(X: number, Y: number, Z: number): unknown
	return vector.create(X, Y, Z)
end

const function NewFiuSettings(Env: { [string]: unknown }, Config: Configuration)
	const Settings = Fiu.NewSettings()

	Settings.VectorCtor = (CreateVector :: unknown) :: (...number) -> unknown
	Settings.VectorSize = 3
	Settings.AllowProxyErrors = true
	Settings.ErrorHandling = Config.ErrorHandling ~= false
	Settings.UseImportConstants = Config.UseImportConstants == true
	Settings.ReuseClosures = Config.ReuseClosures ~= false
	Settings.StaticEnvironment = Env :: { [unknown]: unknown }

	return Settings
end

const function LoadFiu(Source: string, Env: { [string]: unknown }, Config: Configuration): (...unknown) -> ...unknown
	const Entry = Fiu.Load(Compile(Source, Config.Compile), Env :: { [unknown]: unknown }, NewFiuSettings(Env, Config))

	return Entry
end

const function NormalizeFiu(Text: string): string
	const Unwrapped = string.gsub(Text, "Fiu VM Error %b{}: ", "")

	return (string.gsub(Unwrapped, "[%w_%./\\]*Fiu%.luau:%d+: ", ""))
end

const function ParseFiuError(Message: unknown): (string, number?)
	if type(Message) ~= "string" then
		return tostring(Message), nil
	end

	local Remaining: string = Message
	local Line: number? = nil

	while true do
		const Header, Rest = string.match(Remaining, "^Fiu VM Error {([^}]*)}: (.*)$")

		if Header == nil then
			break
		end

		Line = tonumber(string.match(Header, "Line: (%d+)")) or Line
		Remaining = Rest
	end

	return NormalizeFiu(Message), Line
end

const function SupportsEverything(Config: Configuration): boolean
	return true
end

-- Fiu is the typed baseline rather than the optimization target, so it runs the engine-setting variants plus -O2 bytecode.
const function SupportsFiuVariants(Config: Configuration): boolean
	return Config.Compile == nil or Config.Name == "O2-g1"
end

const function SupportsCompileOptions(Config: Configuration): boolean
	return Config.ErrorHandling == nil and Config.UseImportConstants == nil
end

-- VM.luau and BakedVM.luau share one API, settings shape and error format.
const function LoaderFor(Module: typeof(VM)): (Source: string, Env: { [string]: unknown }, Config: Configuration) -> (...unknown) -> ...unknown
	return function(Source: string, Env: { [string]: unknown }, Config: Configuration): (...unknown) -> ...unknown
		const Settings = Module.NewSettings()

		Settings.VectorCtor = (CreateVector :: unknown) :: (...number) -> unknown
		Settings.VectorSize = 3

		const Entry = Module.Load(Compile(Source, Config.Compile), Env :: { [unknown]: unknown }, Settings)

		return Entry
	end
end

const function NormalizeVM(Text: string): string
	return (string.gsub(Text, "[%w_%./\]*VM%.luau:%d+: ", ""))
end

const function ParseVMError(Message: unknown): (string, number?)
	if type(Message) ~= "string" then
		return tostring(Message), nil
	end

	return NormalizeVM(Message), nil
end

-- BakedVM raises errors from its generated handler modules (Source/BakedVM/<Module>.luau and Source/BakedVM/Variants/...).
const function NormalizeBaked(Text: string): string
	return (string.gsub(Text, "[%w_%./\\]*BakedVM[%w_%./\\]*%.luau:%d+: ", ""))
end

const function ParseBakedError(Message: unknown): (string, number?)
	if type(Message) ~= "string" then
		return tostring(Message), nil
	end

	return NormalizeBaked(Message), nil
end

const Reference: Engine = {
	Name = "luau",
	Load = LoadReference,
	Supports = SupportsEverything,
	Normalize = NormalizeReference,
	ParseError = ParseReferenceError,
}

const Subjects: { Engine } = {
	{
		Name = "fiu",
		Load = LoadFiu,
		Supports = SupportsFiuVariants,
		Normalize = NormalizeFiu,
		ParseError = ParseFiuError,
	},
	{
		Name = "vm",
		Load = LoaderFor(VM),
		Supports = SupportsCompileOptions,
		Normalize = NormalizeVM,
		ParseError = ParseVMError,
	},
	{
		Name = "baked",
		Load = LoaderFor(BakedVM),
		Supports = SupportsCompileOptions,
		Normalize = NormalizeBaked,
		ParseError = ParseBakedError,
	},
}

return {
	Reference = Reference,
	Subjects = Subjects,
	Configurations = Configurations,
	NewFiuSettings = NewFiuSettings,
}
