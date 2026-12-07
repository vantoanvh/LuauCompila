--!optimize 2
--!nocheck

--[[
	Registers every interpreter that tests and benchmarks run: the stock Luau VM as the reference, plus the engines under test.

	Design Notes
		Adding an engine means adding one entry to Subjects; Load compiles the source itself and returns a function with the chunk's call behavior.
		Configurations vary both engine settings and the Source/Compiler options, so each case also runs on -O0/-O2 and -g0/-g2 bytecode.
		ParseError splits an engine's error text into the message and, when the engine reports one, the source line.
		lute's VM has no classes, so the reference outcome of a class case comes from the stock Luau command line (downloaded by the
		benchmark setup into Benchmarks/Rivals) with the class flags on: a driver script runs the case there and prints its outcome.
]]

const Compile = require("./Compiler")
const Fiu = require("./Fiu")
const VM = require("../../Source/VM")
const BakedVM = require("../../Source/BakedVM")
const NewEnvironment = require("./Environment")
const Luau = require("@lute/luau")
const Fs = require("@lute/fs")
const Process = require("@lute/process")

export type Configuration = {
	Name: string,
	ErrorHandling: boolean?,
	UseImportConstants: boolean?,
	ReuseClosures: boolean?,
	Compile: Compile.Options?,
}

export type Engine = {
	Name: string,
	Load: (Source: string, Env: { [string]: unknown }, Config: Configuration, Classes: boolean) -> (...unknown) -> ...unknown,
	Supports: (Config: Configuration) -> boolean,
	Classes: boolean,
	Normalize: (Text: string) -> string,
	ParseError: (Message: unknown) -> (string, number?),
}

const ChunkName = "=Case"

const StockLuau = "Benchmarks/Rivals/luau/0.749/luau"
const StockFlags = "--fflags=DebugLuauUserDefinedClasses=true,DebugLuauUserDefinedClassesRuntime=true"
const DriverDirectory = ".cache/vm-classes"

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

-- The outcome of a class case on the stock Luau command line, in the form Run.luau's Outcome gives (`ok ...` or `error ...`),
-- and the error line when there is one.
const function RunStock(Name: string, Source: string): (string, number?)
	const Executable = if Fs.exists(`{StockLuau}.exe`) then `{StockLuau}.exe` else StockLuau
	const Driver = `{DriverDirectory}/{string.gsub(Name, "[^%w]", "_")}.luau`
	const DescribeFile = Fs.open("Tests/VM/Describe.luau", "r")
	const DescribeSource = Fs.read(DescribeFile)
	const Globals: { string } = {}

	Fs.close(DescribeFile)

	table.insert(Globals, "class = class")

	for Global in NewEnvironment() do
		table.insert(Globals, `{Global} = {Global}`)
	end

	table.sort(Globals)

	const Script = table.concat({
		`local Describe = (function()\n{DescribeSource}\nend)()`,
		`local Chunk = assert(loadstring({string.format("%q", Source)}, "{ChunkName}"))`,
		`setfenv(Chunk, \{ {table.concat(Globals, ", ")} \})`,
		"local function Normalize(Text) return (string.gsub(Text, \"Case:%d+: \", \"\")) end",
		"local Result = table.pack(pcall(Chunk))",
		"if Result[1] then",
		"\tprint(\"nil\")",
		"\tprint(`ok {Describe.Results(table.pack(table.unpack(Result, 2, Result.n)), Normalize)}`)",
		"elseif type(Result[2]) ~= \"string\" then",
		"\tprint(\"nil\")",
		"\tprint(`error {tostring(Result[2])}`)",
		"else",
		"\tprint(tostring(tonumber(string.match(Result[2], \"^Case:(%d+): \"))))",
		"\tprint(`error {Normalize(Result[2])}`)",
		"end",
	}, "\n")

	if not Fs.exists(DriverDirectory) then
		pcall(Fs.mkdir, DriverDirectory)
	end

	const Handle = Fs.open(Driver, "w")

	Fs.write(Handle, Script)
	Fs.close(Handle)

	const Output = Process.run({ Executable, StockFlags, Driver })
	const Text = string.gsub(Output.stdout, "\r\n", "\n")
	const Line, Outcome = string.match(Text, "^(%w+)\n(.*)\n$")

	if Outcome == nil then
		return `stock luau failed: {Output.stdout}{Output.stderr}`, nil
	end

	return Outcome, tonumber(Line)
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

const function LoadFiu(Source: string, Env: { [string]: unknown }, Config: Configuration, Classes: boolean): (...unknown) -> ...unknown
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
const function LoaderFor(Module: typeof(VM)): (Source: string, Env: { [string]: unknown }, Config: Configuration, Classes: boolean) -> (...unknown) -> ...unknown
	return function(Source: string, Env: { [string]: unknown }, Config: Configuration, Classes: boolean): (...unknown) -> ...unknown
		const Settings = Module.NewSettings()

		Settings.VectorCtor = (CreateVector :: unknown) :: (...number) -> unknown
		Settings.VectorSize = 3

		if Classes then
			Env.class = Module.ClassLibrary
		end

		const Entry = Module.Load(Compile(Source, Config.Compile, Classes), Env :: { [unknown]: unknown }, Settings)

		return Entry
	end
end

-- Errors raised by the shared class runtime, Source/Classes.luau, carry its position.
const function NormalizeClasses(Text: string): string
	return (string.gsub(Text, "[%w_%./\\]*Classes%.luau:%d+: ", ""))
end

const function NormalizeVM(Text: string): string
	return NormalizeClasses((string.gsub(Text, "[%w_%./\]*VM%.luau:%d+: ", "")))
end

const function ParseVMError(Message: unknown): (string, number?)
	if type(Message) ~= "string" then
		return tostring(Message), nil
	end

	return NormalizeVM(Message), nil
end

-- BakedVM raises errors from its generated handler modules (Source/BakedVM/<Module>.luau and Source/BakedVM/Variants/...).
const function NormalizeBaked(Text: string): string
	return NormalizeClasses((string.gsub(Text, "[%w_%./\\]*BakedVM[%w_%./\\]*%.luau:%d+: ", "")))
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
	Classes = false,
	Normalize = NormalizeReference,
	ParseError = ParseReferenceError,
}

const Subjects: { Engine } = {
	{
		Name = "fiu",
		Load = LoadFiu,
		Supports = SupportsFiuVariants,
		Classes = false,
		Normalize = NormalizeFiu,
		ParseError = ParseFiuError,
	},
	{
		Name = "vm",
		Load = LoaderFor(VM),
		Supports = SupportsCompileOptions,
		Classes = true,
		Normalize = NormalizeVM,
		ParseError = ParseVMError,
	},
	{
		Name = "baked",
		Load = LoaderFor(BakedVM),
		Supports = SupportsCompileOptions,
		Classes = true,
		Normalize = NormalizeBaked,
		ParseError = ParseBakedError,
	},
}

return {
	Reference = Reference,
	Subjects = Subjects,
	Configurations = Configurations,
	NewFiuSettings = NewFiuSettings,
	RunStock = RunStock,
}
