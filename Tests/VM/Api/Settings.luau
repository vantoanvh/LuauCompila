--!optimize 2
--!nocheck

--[[
	Settings tests: defaults, validation, vector constants, import constants, extensions, closure reuse, iteration,
	error handling, opcode decoding, native namecall, module reuse, and Close.

	Design Notes
		These cases have no stock Luau counterpart, so every expectation is spelled out against Fiu's documented behavior.
		Every chunk is compiled at run time by Source/Compiler through Tests/VM/Compiler, or by `Luau.compile` where a case compares
		against the stock VM.
]]

const Luau = require("@lute/luau")
const Fiu = require("../Fiu")
const CompileProfile = require("../Compiler")
const NewEnvironment = require("../Environment")
const Types = require("../Types")

type Settings = typeof(Fiu.NewSettings())
type Fields = { [string]: unknown }
type Store = { [unknown]: unknown }
type Packed = { n: number, [number]: unknown }
type Constructor = (...number) -> unknown
type Handler = (string, ...unknown) -> (boolean, ...unknown)

const FieldMessages: { { string } } = {
	{ "VectorCtor", "Config.VectorCtor should be a function" },
	{ "VectorSize", "Config.VectorSize should be a number" },
	{ "UseNativeNamecall", "Config.UseNativeNamecall should be a boolean" },
	{ "NamecallHandler", "Config.NamecallHandler should be a function" },
	{ "Extensions", "Config.Extensions should be a table" },
	{ "CallHooks", "Config.CallHooks should be a table of functions" },
	{ "ErrorHandling", "Config.ErrorHandling should be a boolean" },
	{ "GeneralizedIteration", "Config.GeneralizedIteration should be a boolean" },
	{ "AllowProxyErrors", "Config.AllowProxyErrors should be a boolean" },
	{ "StaticEnvironment", "Config.StaticEnvironment should be a table" },
	{ "UseImportConstants", "Config.UseImportConstants should be a boolean" },
	{ "ReuseClosures", "Config.ReuseClosures should be a boolean" },
	{ "DecodeOp", "Config.DecodeOp should be a function" },
}

const function Loose(Config: Settings): Fields
	return (Config :: unknown) :: Fields
end

const function Strict(Config: Fields): Settings
	return (Config :: unknown) :: Settings
end

const function NewEnv(): Store
	return NewEnvironment() :: Store
end

const function Placeholder()
end

const function ReturnSwapped(): string
	return "swapped"
end

const function ReturnStatic(): string
	return "static"
end

const function ReturnExtension(): string
	return "extension"
end

const function ReturnReal(): string
	return "real"
end

const function ReturnFallback(): string
	return "fallback"
end

const function ReceiverAddPlusHundred(Self: unknown, Left: number, Right: number): number
	return Left + Right + 100
end

const function ReceiverIncrement(Self: unknown, Value: number): number
	return Value + 1
end

const function Compile(Source: string): string
	return CompileProfile(Source)
end

const function CreateVector(X: number, Y: number, Z: number): unknown
	return vector.create(X, Y, Z)
end

const function NewConfig(): Settings
	const Config = Fiu.NewSettings()

	Config.VectorCtor = (CreateVector :: unknown) :: Constructor
	Config.VectorSize = 3

	return Config
end

const function Execute(Source: string, Config: Settings?, ...: unknown): Packed
	const Entry = Fiu.Load(Compile(Source), NewEnv(), Config)

	return table.pack(Entry(...))
end

const function ExpectError(Needle: string, Callback: unknown, ...: unknown)
	const Success, Problem = pcall(Callback :: (...unknown) -> ...unknown, ...)

	assert(not Success, `expected an error containing "{Needle}" but the call succeeded`)
	assert(string.find(tostring(Problem), Needle, 1, true) ~= nil, `expected "{Needle}" in error, got: {tostring(Problem)}`)
end

const function NewRecordingConstructor(Calls: { { number } }): Constructor
	const function Record(...: number): unknown
		const X, Y, Z = ...

		table.insert(Calls, { ... })

		return vector.create(X, Y, Z)
	end

	return Record
end

const function ReadWrapper(Message: unknown): { Name: string?, Line: number?, Opcode: string? }
	const Captures = { string.match(tostring(Message), "^Fiu VM Error { Name: (.-) Line: (%d+) PC: (%d+) Opcode: ([%w_]+) }") }

	return { Name = Captures[1], Line = tonumber(Captures[2]), Opcode = Captures[4] }
end

const function NewInvalidFieldTest(Field: string, Message: string, Bad: unknown): Types.Test
	const function Run()
		const Config = Loose(Fiu.NewSettings())

		Config[Field] = Bad

		ExpectError(Message, Fiu.ValidateSettings, Strict(Config))
	end

	return { Name = `settings/validate-{string.lower(Field)}-wrong-type`, Run = Run }
end

-- Defaults

const function DefaultsScalars()
	const Config = Fiu.NewSettings()

	assert(Config.VectorSize == 4, "VectorSize defaults to 4")
	assert(Config.UseNativeNamecall == false, "UseNativeNamecall defaults to false")
	assert(Config.ErrorHandling == true, "ErrorHandling defaults to true")
	assert(Config.GeneralizedIteration == true, "GeneralizedIteration defaults to true")
	assert(Config.AllowProxyErrors == false, "AllowProxyErrors defaults to false")
	assert(Config.UseImportConstants == false, "UseImportConstants defaults to false")
	assert(Config.ReuseClosures == true, "ReuseClosures defaults to true")
end

const function DefaultsTables()
	const Config = Fiu.NewSettings()

	assert(next(Config.Extensions) == nil, "Extensions defaults to empty")
	assert(next((Config.CallHooks :: unknown) :: Store) == nil, "CallHooks defaults to empty")
	assert(next(Config.StaticEnvironment) == nil, "StaticEnvironment defaults to empty")
end

const function DefaultsFresh()
	const First = Fiu.NewSettings()
	const Second = Fiu.NewSettings()

	assert(First ~= Second, "settings tables are distinct")
	assert(First.Extensions ~= Second.Extensions, "Extensions is not shared")
	assert(First.CallHooks ~= Second.CallHooks, "CallHooks is not shared")
	assert(First.StaticEnvironment ~= Second.StaticEnvironment, "StaticEnvironment is not shared")

	First.Extensions.Marker = true

	assert(Second.Extensions.Marker == nil, "mutating one settings table leaves the other untouched")
end

const function DefaultsDecodeIdentity()
	const Config = Fiu.NewSettings()

	assert(Config.DecodeOp(0) == 0, "identity for 0")
	assert(Config.DecodeOp(123) == 123, "identity for 123")
	assert(Config.DecodeOp(0xFFFFFFFF) == 0xFFFFFFFF, "identity keeps the full word")
	assert(Config.DecodeOp(0xDEADBEEF) == 0xDEADBEEF, "identity keeps arbitrary words")
end

const function DefaultsVectorCtorErrors()
	ExpectError("VectorCtor was not provided", Fiu.NewSettings().VectorCtor, 1, 2, 3)
end

const function DefaultsNamecallHandlerErrors()
	ExpectError("Native __namecall handler was not provided", Fiu.NewSettings().NamecallHandler, "Method")
end

const function DefaultsValidate()
	Fiu.ValidateSettings(Fiu.NewSettings())
end

const function DefaultsReturnsNothing()
	assert(select("#", Fiu.ValidateSettings(Fiu.NewSettings())) == 0, "ValidateSettings returns no values")
end

-- Validation

const function ValidateCustomTable()
	const Config = Fiu.NewSettings()

	Config.VectorSize = 3
	Config.UseNativeNamecall = true
	Config.ErrorHandling = false
	Config.GeneralizedIteration = false
	Config.AllowProxyErrors = true
	Config.UseImportConstants = true
	Config.ReuseClosures = true
	Config.Extensions = { Name = 1 }
	Config.StaticEnvironment = { Name = 2 }

	Fiu.ValidateSettings(Config)
end

const function ValidateNotTable()
	ExpectError("Config should be a table", Fiu.ValidateSettings, 5)
	ExpectError("Config should be a table", Fiu.ValidateSettings, "settings")
	ExpectError("Config should be a table", Fiu.ValidateSettings, nil)
	ExpectError("Config should be a table", Fiu.ValidateSettings, Placeholder)
end

const function ValidateMissingFields()
	for _, Entry in FieldMessages do
		const Config = Loose(Fiu.NewSettings())

		Config[Entry[1]] = nil

		ExpectError(Entry[2], Fiu.ValidateSettings, Strict(Config))
	end
end

const function ValidateReportsFirstFailure()
	const Config = Loose(Fiu.NewSettings())

	Config.DecodeOp = "bad"
	Config.VectorCtor = "bad"

	ExpectError("Config.VectorCtor should be a function", Fiu.ValidateSettings, Strict(Config))

	Config.VectorCtor = CreateVector

	ExpectError("Config.DecodeOp should be a function", Fiu.ValidateSettings, Strict(Config))
end

const function ValidateIgnoresExtraFields()
	const Config = Loose(Fiu.NewSettings())

	Config.Unknown = "anything"

	Fiu.ValidateSettings(Strict(Config))
end

const function ValidateDoesNotMutate()
	const Config = Fiu.NewSettings()
	const Extensions = Config.Extensions

	Fiu.ValidateSettings(Config)

	assert(Config.Extensions == Extensions, "Extensions identity unchanged")
	assert(Config.VectorSize == 4, "VectorSize unchanged")
end

const function ValidateNumberNotCoerced()
	const Config = Loose(Fiu.NewSettings())

	Config.VectorSize = "4"

	ExpectError("Config.VectorSize should be a number", Fiu.ValidateSettings, Strict(Config))
end

const function LoadValidatesConfig()
	const Config = Loose(Fiu.NewSettings())

	Config.ReuseClosures = "yes"

	ExpectError("Config.ReuseClosures should be a boolean", Fiu.Load, Compile("return 1"), NewEnv(), Strict(Config))
end

const function DeserializeValidatesConfig()
	const Config = Loose(Fiu.NewSettings())

	Config.CallHooks = false

	ExpectError("Config.CallHooks should be a table of functions", Fiu.Deserialize, Compile("return 1"), Strict(Config))
end

const function LoadValidatesBeforeReading()
	const Config = Loose(Fiu.NewSettings())

	Config.ErrorHandling = nil

	ExpectError("Config.ErrorHandling should be a boolean", Fiu.Load, "not bytecode at all", NewEnv(), Strict(Config))
end

-- Config nil versus provided

const function LoadConfigNil()
	const Entry = Fiu.Load(Compile("return 1 + 1"), NewEnv())

	assert(Entry() == 2, "Load works without a Config")
end

const function DeserializeConfigNil()
	const Module = Fiu.Deserialize(Compile("return 1 + 1"))

	assert(Module.MainProto.DebugName == "(main)", "Deserialize works without a Config")
end

const function ConfigNilVectorNeedsConstructor()
	ExpectError("VectorCtor was not provided", Fiu.Deserialize, Compile("--!optimize 2\nreturn vector.create(1, 2, 3)"))
end

const function ConfigNilPlainChunkNeedsNoConstructor()
	const Module = Fiu.Deserialize(Compile("local A = ...\nreturn A"))

	assert(Module.ProtoList[1] ~= nil, "chunks without vector constants never touch the constructor")
end

const function LoadConfigProvided()
	const Config = NewConfig()
	const Entry = Fiu.Load(Compile("return 2 * 21"), NewEnv(), Config)

	assert(Entry() == 42, "Load works with a Config")
end

const function LoadReadsConfigAtLoadTime()
	const Config = NewConfig()
	const Entry = Fiu.Load(Compile("local A = ...\nreturn A"), NewEnv(), Config)

	Config.ErrorHandling = false

	assert(Entry(7) == 7, "later mutation of the settings table does not break an existing closure")
end

-- Vector constants

const function VectorSizeThreeArguments()
	const Calls: { { number } } = {}
	const Config = NewConfig()

	Config.VectorCtor = NewRecordingConstructor(Calls)
	Config.VectorSize = 3

	Fiu.Deserialize(Compile("--!optimize 2\nreturn vector.create(1, 2, 3)"), Config)

	assert(#Calls == 1, `constructor called once, got {#Calls}`)
	assert(#Calls[1] == 3, `3 arguments expected, got {#Calls[1]}`)
	assert(Calls[1][1] == 1 and Calls[1][2] == 2 and Calls[1][3] == 3, "arguments are x, y, z")
end

const function VectorSizeFourArguments()
	const Calls: { { number } } = {}
	const Config = NewConfig()

	Config.VectorCtor = NewRecordingConstructor(Calls)
	Config.VectorSize = 4

	Fiu.Deserialize(Compile("--!optimize 2\nreturn vector.create(1, 2, 3)"), Config)

	assert(#Calls == 1, `constructor called once, got {#Calls}`)
	assert(#Calls[1] == 4, `4 arguments expected, got {#Calls[1]}`)
	assert(Calls[1][1] == 1 and Calls[1][2] == 2 and Calls[1][3] == 3 and Calls[1][4] == 0, "arguments are x, y, z, w")
end

const function VectorSizeDefaultIsFour()
	const Calls: { { number } } = {}
	const Config = Fiu.NewSettings()

	Config.VectorCtor = NewRecordingConstructor(Calls)

	Fiu.Deserialize(Compile("--!optimize 2\nreturn vector.create(1, 2, 3)"), Config)

	assert(#Calls[1] == 4, "the default VectorSize passes four components")
end

const function VectorSizeAnythingButFourIsThree()
	for _, Size in { 0, 1, 2, 3, 5, 8 } do
		const Calls: { { number } } = {}
		const Config = NewConfig()

		Config.VectorCtor = NewRecordingConstructor(Calls)
		Config.VectorSize = Size

		Fiu.Deserialize(Compile("--!optimize 2\nreturn vector.create(1, 2, 3)"), Config)

		assert(#Calls[1] == 3, `VectorSize {Size} should pass three components`)
	end
end

const function VectorConstructorResultIsUsed()
	const Marker = { Marker = true }
	const Config = NewConfig()

	const function Construct()
		return Marker
	end

	Config.VectorCtor = Construct

	const Entry = Fiu.Load(Compile("--!optimize 2\nreturn vector.create(4, 5, 6)"), NewEnv(), Config)

	assert(Entry() == Marker, "the constant is whatever the constructor returned")
end

const function VectorRealValue()
	const Entry = Fiu.Load(Compile("--!optimize 2\nreturn vector.create(4, 5, 6)"), NewEnv(), NewConfig())
	const Value = Entry()

	assert(Value == vector.create(4, 5, 6), "constructor built the vector constant")
end

const function VectorConstructedAtLoadNotRunTime()
	const Calls: { { number } } = {}
	const Config = NewConfig()

	Config.VectorCtor = NewRecordingConstructor(Calls)

	const Entry = Fiu.Load(Compile("--!optimize 2\nreturn vector.create(1, 2, 3)"), NewEnv(), Config)

	assert(#Calls == 1, "constructed during deserialization")

	Entry()
	Entry()
	Entry()

	assert(#Calls == 1, "execution never calls the constructor again")
end

const function VectorFloatPrecision()
	const Calls: { { number } } = {}
	const Config = NewConfig()

	Config.VectorCtor = NewRecordingConstructor(Calls)

	Fiu.Deserialize(Compile("--!optimize 2\nreturn vector.create(0.1, 0.25, 1e10)"), Config)

	assert(Calls[1][1] == (string.unpack("<f", string.pack("<f", 0.1))), "components are float32 values")
	assert(Calls[1][1] ~= 0.1, "float32 storage rounds 0.1")
	assert(Calls[1][2] == 0.25, "exact fractions survive")
end

const function VectorMultipleConstants()
	const Calls: { { number } } = {}
	const Config = NewConfig()

	Config.VectorCtor = NewRecordingConstructor(Calls)

	Fiu.Deserialize(Compile("--!optimize 2\nlocal A = vector.create(1, 2, 3)\nlocal B = vector.create(4, 5, 6)\nreturn A, B"), Config)

	assert(#Calls == 2, `two vector constants, got {#Calls}`)
end

-- Import constants and the static environment

const function ImportRuntimeLookup()
	const Env = NewEnv()
	const Entry = Fiu.Load(Compile("local X = ...\nreturn math.abs(X)"), Env, NewConfig())

	assert(Entry(-3) == 3, "baseline")

	Env.math = { abs = ReturnSwapped }

	assert(Entry(-3) == "swapped", "imports read the environment at run time when UseImportConstants is off")
end

const function ImportConstantsFrozenAtLoad()
	const Env = NewEnv()
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = Env

	const Entry = Fiu.Load(Compile("local X = ...\nreturn math.abs(X)"), Env, Config)

	Env.math = { abs = ReturnSwapped }

	assert(Entry(-3) == 3, "imports resolved against StaticEnvironment during deserialization")
end

const function ImportConstantsUseStaticNotEnv()
	const Env = NewEnv()
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = { math = { abs = ReturnStatic } }

	const Entry = Fiu.Load(Compile("local X = ...\nreturn math.abs(X)"), Env, Config)

	assert(Entry(-3) == "static", "the static environment wins over the runtime environment")
end

const function ImportConstantsOneComponent()
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = { Thing = "one" }

	assert(Execute("return Thing", Config)[1] == "one", "single-name import")
end

const function ImportConstantsTwoComponents()
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = { Thing = { Field = "two" } }

	assert(Execute("return Thing.Field", Config)[1] == "two", "two-name import")
end

const function ImportConstantsThreeComponents()
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = { Thing = { Field = { Leaf = "three" } } }

	assert(Execute("return Thing.Field.Leaf", Config)[1] == "three", "three-name import")
end

const function ImportConstantsMissingBase()
	const Config = NewConfig()

	Config.UseImportConstants = true

	ExpectError("attempt to index nil", Execute, "return Thing.Field.Leaf", Config)
end

const function ImportConstantsMissingMiddle()
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = { Thing = {} }

	ExpectError("attempt to index nil", Execute, "return Thing.Field.Leaf", Config)
end

const function ImportConstantsMissingLeaf()
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = { Thing = { Field = {} } }

	--// an unresolved constant falls back to the runtime environment, which here has no Thing
	ExpectError("attempt to index nil", Execute, "return Thing.Field.Leaf", Config)
end

const function ImportRuntimeMissingBaseErrors()
	const Config = NewConfig()

	Config.ErrorHandling = false

	ExpectError("attempt to index nil", Execute, "return Thing.Field.Leaf", Config)
end

const function ImportConstantsIgnoreExtensions()
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = { Thing = "static" }
	Config.Extensions = { Thing = "extension" }

	assert(Execute("return Thing", Config)[1] == "static", "resolved constants bypass Extensions")
end

const function ImportConstantsDoNotAffectGlobals()
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = { Value = "static" }

	const Entry = Fiu.Load(Compile("Value = 5\nreturn Value"), NewEnv(), Config)

	assert(Entry() == 5, "GETGLOBAL/SETGLOBAL still use the runtime environment")
end

const function ImportConstantsStaticMutationAfterLoad()
	const Static: Store = { Thing = "before" }
	const Config = NewConfig()

	Config.UseImportConstants = true
	Config.StaticEnvironment = Static

	const Entry = Fiu.Load(Compile("return Thing"), NewEnv(), Config)

	Static.Thing = "after"

	assert(Entry() == "before", "constants are captured when the chunk is deserialized")
end

-- Extensions

const function ExtensionsOverrideImport()
	const Config = NewConfig()

	Config.Extensions = { math = { abs = ReturnExtension } }

	assert(Execute("local X = ...\nreturn math.abs(X)", Config, -1)[1] == "extension", "Extensions win over the environment for imports")
end

const function ExtensionsAddMissingGlobal()
	const Config = NewConfig()

	Config.Extensions = { Injected = "hello" }

	assert(Execute("return Injected", Config)[1] == "hello", "Extensions add names the environment lacks")
end

const function ExtensionsOverrideGetGlobal()
	const Config = NewConfig()

	Config.Extensions = { Value = "extension" }

	assert(Execute("Value = 1\nreturn Value", Config)[1] == "extension", "GETGLOBAL consults Extensions first")
end

const function ExtensionsDoNotAffectSetGlobal()
	const Env = NewEnv()
	const Config = NewConfig()

	Config.Extensions = { Value = "extension" }

	Fiu.Load(Compile("Value = 99"), Env, Config)()

	assert(Env.Value == 99, "SETGLOBAL writes the environment")
	assert(Config.Extensions.Value == "extension", "SETGLOBAL leaves Extensions untouched")
end

const function ExtensionsFallBackToEnvironment()
	const Config = NewConfig()

	Config.Extensions = { Other = 1 }

	assert(Execute("local X = ...\nreturn math.abs(X)", Config, -4)[1] == 4, "names missing from Extensions fall through to the environment")
end

const function ExtensionsEmptyIsHarmless()
	assert(Execute("local X = ...\nreturn math.abs(X)", NewConfig(), -4)[1] == 4, "empty Extensions leave behavior unchanged")
end

const function ExtensionsReadAtRunTime()
	const Config = NewConfig()
	const Entry = Fiu.Load(Compile("return Dynamic"), NewEnv(), Config)

	Config.Extensions.Dynamic = "late"

	assert(Entry() == "late", "Extensions are consulted at run time, not snapshotted")
end

const function ExtensionsOverrideBuiltinFunction()
	const Config = NewConfig()
	local Calls = 0

	const function Print(...: unknown)
		Calls += 1
	end

	Config.Extensions = { print = Print }

	Execute("print(1)\nprint(2)\nreturn 0", Config)

	assert(Calls == 2, `extension function called twice, got {Calls}`)
end

-- ReuseClosures

const CaptureSource = "local K = ...\nreturn function() return K end"
const NoCaptureSource = "return function() return 1 end"

const function NewReuseConfig(Reuse: boolean): Settings
	const Config = NewConfig()

	Config.ReuseClosures = Reuse

	return Config
end

const function ReuseSameCaptureSameObject()
	const Entry = Fiu.Load(Compile(CaptureSource), NewEnv(), NewReuseConfig(true))
	const First = Entry(1)
	const Second = Entry(1)

	assert(First == Second, "unchanged by-value capture returns the identical closure")
	assert((First :: () -> unknown)() == 1, "reused closure still returns its capture")
end

const function ReuseChangedCaptureNewObject()
	const Entry = Fiu.Load(Compile(CaptureSource), NewEnv(), NewReuseConfig(true))
	const First = Entry(1)
	const Second = Entry(2)

	assert(First ~= Second, "changed by-value capture must not reuse the closure")
	assert((First :: () -> unknown)() == 1, "the earlier closure keeps its original capture")
	assert((Second :: () -> unknown)() == 2, "the new closure sees the new capture")
end

const function ReuseDisabledAlwaysNewObject()
	const Entry = Fiu.Load(Compile(CaptureSource), NewEnv(), NewReuseConfig(false))

	assert(Entry(1) ~= Entry(1), "ReuseClosures=false allocates every time")
end

const function ReuseNoCaptureSameObject()
	const Entry = Fiu.Load(Compile(NoCaptureSource), NewEnv(), NewReuseConfig(true))

	assert(Entry() == Entry(), "closures without captures are shared")
end

const function ReuseNoCaptureDisabled()
	const Entry = Fiu.Load(Compile(NoCaptureSource), NewEnv(), NewReuseConfig(false))

	assert(Entry() ~= Entry(), "no sharing when disabled, even without captures")
end

const function ReuseLoopSharesClosure()
	const Source = "local Fns = {}\nfor I = 1, 4 do\n\tFns[I] = function() return 1 end\nend\nreturn Fns"
	const Shared = Execute(Source, NewReuseConfig(true))[1] :: { unknown }
	const Separate = Execute(Source, NewReuseConfig(false))[1] :: { unknown }

	assert(Shared[1] == Shared[2] and Shared[2] == Shared[3] and Shared[3] == Shared[4], "loop iterations share one closure")
	assert(Separate[1] ~= Separate[2] and Separate[2] ~= Separate[3], "loop iterations differ without reuse")
end

const function ReuseLoopWithStableCapture()
	const Source = "local K = ...\nlocal Fns = {}\nfor I = 1, 3 do\n\tFns[I] = function() return K end\nend\nreturn Fns"
	const Shared = Execute(Source, NewReuseConfig(true), 5)[1] :: { unknown }

	assert(Shared[1] == Shared[2] and Shared[2] == Shared[3], "stable capture inside a loop shares the closure")
end

const function ReuseCacheIsPerInstruction()
	const Source = "return function() return 1 end, function() return 2 end"
	const Entry = Fiu.Load(Compile(Source), NewEnv(), NewReuseConfig(true))
	const A1, B1 = Entry()
	const A2, B2 = Entry()

	assert(A1 ~= B1, "distinct closure expressions stay distinct")
	assert(A1 == A2 and B1 == B2, "each expression reuses its own closure")
end

const function ReuseCacheIsPerLoad()
	const Bytecode = Compile(NoCaptureSource)
	const First = Fiu.Load(Bytecode, NewEnv(), NewReuseConfig(true))
	const Second = Fiu.Load(Bytecode, NewEnv(), NewReuseConfig(true))

	assert(First() ~= Second(), "separate Load calls never share closures")
end

const function ReuseNilCaptureCompares()
	const Entry = Fiu.Load(Compile(CaptureSource), NewEnv(), NewReuseConfig(true))
	const First = Entry(nil)
	const Second = Entry(nil)
	const Third = Entry(false)

	assert(First == Second, "nil capture compares equal to nil")
	assert(Second ~= Third, "false is not nil")
end

const function ReuseUsesRawEquality()
	const Entry = Fiu.Load(Compile(CaptureSource), NewEnv(), NewReuseConfig(true))
	const First = Entry(0)
	const Second = Entry(-0)
	const Key: Store = {}
	const Third = Entry(Key)
	const Fourth = Entry(Key)
	const Fifth = Entry({})

	assert(First == Second, "0 and -0 are equal")
	assert(Third ~= Fourth, "a capture that differs from the cached one never reuses, and never replaces the cached closure")
	assert(Fourth ~= Fifth, "different table captures never share a closure")
end

const function ReuseMatchesStockIdentityPattern()
	const Compiled = Luau.compile(CaptureSource)
	const Stock = Luau.load(Compiled, "=Stock", NewEnv())
	const Replica = Fiu.Load(Compiled.bytecode, NewEnv(), NewReuseConfig(true))
	const Arguments = { 1, 1, 2, 2, 1 }
	const StockClosures: { unknown } = {}
	const FiuClosures: { unknown } = {}

	for Index, Argument in Arguments do
		StockClosures[Index] = Stock(Argument)
		FiuClosures[Index] = Replica(Argument)
	end

	for Left = 1, #Arguments do
		for Right = Left + 1, #Arguments do
			assert(
				(StockClosures[Left] == StockClosures[Right]) == (FiuClosures[Left] == FiuClosures[Right]),
				`identity of closures {Left} and {Right} differs from the stock VM (stock {StockClosures[Left] == StockClosures[Right]})`
			)
		end
	end
end

-- GeneralizedIteration

const function NewIterationConfig(Generalized: boolean): Settings
	const Config = NewConfig()

	Config.GeneralizedIteration = Generalized
	Config.ErrorHandling = false

	return Config
end

const IterateTable = "local T = ...\nlocal Sum = 0\nfor _, V in T do\n\tSum += V\nend\nreturn Sum"

const function IterationEnabledTable()
	assert(Execute(IterateTable, NewIterationConfig(true), { 1, 2, 3 })[1] == 6, "generalized iteration walks a table")
end

const function IterationDisabledTableErrors()
	ExpectError("attempt to call a table value", Execute, IterateTable, NewIterationConfig(false), { 1, 2, 3 })
end

const function IterationDisabledWrappedError()
	const Config = NewIterationConfig(false)

	Config.ErrorHandling = true

	ExpectError("Opcode: FORGLOOP", Execute, IterateTable, Config, { 1, 2, 3 })
end

const function IterationDisabledNextStillWorks()
	const Source = "local T = ...\nlocal Sum = 0\nfor _, V in next, T do\n\tSum += V\nend\nreturn Sum"

	assert(Execute(Source, NewIterationConfig(false), { 1, 2, 3 })[1] == 6, "next, t iterates without generalized iteration")
end

const function IterationDisabledPairsStillWorks()
	const Source = "local T = ...\nlocal Sum = 0\nfor _, V in pairs(T) do\n\tSum += V\nend\nreturn Sum"

	assert(Execute(Source, NewIterationConfig(false), { 4, 5, 6 })[1] == 15, "pairs(t) iterates without generalized iteration")
end

const function IterationDisabledIpairsStillWorks()
	const Source = "local T = ...\nlocal Sum = 0\nfor I, V in ipairs(T) do\n\tSum += I * V\nend\nreturn Sum"

	assert(Execute(Source, NewIterationConfig(false), { 4, 5, 6 })[1] == 32, "ipairs(t) iterates without generalized iteration")
end

const function IterationDisabledCustomIterator()
	const Source = "local Count = ...\nlocal Sum = 0\nlocal function Iter(Limit, I)\n\tif I < Limit then\n\t\treturn I + 1\n\tend\n\treturn nil\nend\nfor I in Iter, Count, 0 do\n\tSum += I\nend\nreturn Sum"

	assert(Execute(Source, NewIterationConfig(false), 4)[1] == 10, "custom function iterators are unaffected")
end

const function IterationEnabledMetamethodIter()
	const Source = "local Obj = setmetatable({}, { __iter = function() return next, { 7, 8 } end })\nlocal Sum = 0\nfor _, V in Obj do\n\tSum += V\nend\nreturn Sum"

	assert(Execute(Source, NewIterationConfig(true))[1] == 15, "__iter metamethod honored when enabled")
end

const function IterationDisabledMetamethodIterIgnored()
	const Source = "local Obj = setmetatable({}, { __iter = function() return next, { 7, 8 } end })\nfor _, V in Obj do\nend\nreturn 1"

	ExpectError("attempt to call a table value", Execute, Source, NewIterationConfig(false))
end

const function IterationEnabledEmptyTable()
	const Source = "local Count = 0\nfor _ in {} do\n\tCount += 1\nend\nreturn Count"

	assert(Execute(Source, NewIterationConfig(true))[1] == 0, "empty table yields no iterations")
end

const function IterationEnabledNestedLoops()
	const Source = "local Total = 0\nfor _, Row in { { 1, 2 }, { 3, 4 } } do\n\tfor _, V in Row do\n\t\tTotal += V\n\tend\nend\nreturn Total"

	assert(Execute(Source, NewIterationConfig(true))[1] == 10, "nested generalized loops keep independent state")
end

const function IterationEnabledBreakAndReenter()
	const Source = "local T = { 1, 2, 3, 4 }\nlocal Seen = 0\nfor _ = 1, 3 do\n\tfor _, V in T do\n\t\tSeen += 1\n\t\tif V == 2 then\n\t\t\tbreak\n\t\tend\n\tend\nend\nreturn Seen"

	assert(Execute(Source, NewIterationConfig(true))[1] == 6, "break abandons the iterator and a later loop restarts cleanly")
end

-- ErrorHandling

const MultilineError = "local A = ...\nlocal B = ...\nlocal Gap = 0\nlocal C = A + B + nil + Gap\nreturn C"

const function NewErrorConfig(Handling: boolean): Settings
	const Config = NewConfig()

	Config.ErrorHandling = Handling

	return Config
end

const function ErrorWrapperPresent()
	const Success, Message = pcall(Execute, "error('boom')", NewErrorConfig(true))

	assert(not Success, "the chunk errors")
	assert(string.find(tostring(Message), "Fiu VM Error { Name: (main) Line: 1 PC: ", 1, true) == 1, `wrapper prefix expected, got {tostring(Message)}`)
	assert(string.find(tostring(Message), "boom", 1, true) ~= nil, "original message preserved")
end

const function ErrorWrapperAbsent()
	const Success, Message = pcall(Execute, "error('boom')", NewErrorConfig(false))

	assert(not Success, "the chunk errors")
	assert(string.find(tostring(Message), "Fiu VM Error", 1, true) == nil, `no wrapper expected, got {tostring(Message)}`)
	assert(string.find(tostring(Message), "boom", 1, true) ~= nil, "original message preserved")
end

const function ErrorWrapperFields()
	const Success, Message = pcall(Execute, "local Message = ...\nerror(Message)", NewErrorConfig(true), "field check")
	const Fields = ReadWrapper(Message)

	assert(not Success, "the chunk errors")
	assert(Fields.Name == "(main)", `Name should be (main), got {Fields.Name}`)
	assert(Fields.Line == 2, `Line should be 2, got {Fields.Line}`)
	assert(Fields.Opcode == "CALL", `Opcode should be CALL, got {Fields.Opcode}`)
	assert(string.match(tostring(Message), "PC: (%d+)") ~= nil, "PC is numeric")
end

const function ErrorLineMatchesSourceLine()
	const Success, Message = pcall(Execute, MultilineError, NewErrorConfig(true), 1, 2)
	const Fields = ReadWrapper(Message)

	assert(not Success, "arithmetic on nil must fail")
	assert(Fields.Line == 4, `error is on source line 4, wrapper says {Fields.Line}`)
	assert(Fields.Opcode == "ADD" or Fields.Opcode == "ADDK", `unexpected opcode {Fields.Opcode}`)
end

const function ErrorLineMatchesStockLine()
	const Compiled = Luau.compile(MultilineError)
	const StockSuccess, StockMessage = pcall(Luau.load(Compiled, "=Stock", NewEnv()), 1, 2)
	const FiuSuccess, FiuMessage = pcall(Fiu.Load(Compiled.bytecode, NewEnv(), NewErrorConfig(true)), 1, 2)
	const StockLine = tonumber(string.match(tostring(StockMessage), "^Stock:(%d+):"))
	const FiuLine = ReadWrapper(FiuMessage).Line

	assert(not StockSuccess and not FiuSuccess, "both engines error")
	assert(StockLine == FiuLine, `stock reports line {StockLine}, Fiu reports {FiuLine}`)
end

const function ErrorFunctionName()
	const Source = "local function Inner(X)\n\treturn X.Field.Deeper\nend\nreturn Inner({})"
	const Success, Message = pcall(Execute, Source, NewErrorConfig(true))
	const Text = tostring(Message)

	assert(not Success, "indexing nil must fail")
	assert(string.find(Text, "Fiu VM Error { Name: (main) Line: 4 ", 1, true) == 1, `outer wrapper names (main), got {Text}`)
	assert(string.find(Text, "{ Name: Inner Line: 2 ", 1, true) ~= nil, `inner wrapper names the function and its line, got {Text}`)
	assert(string.find(Text, "Opcode: GETTABLEKS", 1, true) ~= nil, `inner opcode recorded, got {Text}`)
end

const function ErrorAnonymousFunctionName()
	const Source = "return (function(X)\n\treturn X.Field.Deeper\nend)({})"
	const Success, Message = pcall(Execute, Source, NewErrorConfig(true))

	assert(not Success, "indexing nil must fail")
	assert(string.find(tostring(Message), "{ Name: (??) Line: 2 ", 1, true) ~= nil, `unnamed functions use (??), got {tostring(Message)}`)
end

const function ErrorWithoutLineInfo()
	const Bytecode = CompileProfile("local F = ...\nF()", { DebugLevel = 0 })
	const Entry = Fiu.Load(Bytecode, NewEnv(), NewErrorConfig(true))
	const Success, Message = pcall(Entry)

	assert(not Success, "calling nil must fail")
	assert(string.match(tostring(Message), "^Fiu VM Error { Name: %(main%) PC: %d+ Opcode: CALL }: ") ~= nil, `line field omitted without line info, got {tostring(Message)}`)
	assert(string.find(tostring(Message), "attempt to call a nil value", 1, true) ~= nil, "underlying message preserved")
end

const function ErrorWithoutDebugNames()
	const Bytecode = CompileProfile("local function Inner(X)\n\treturn X.Field\nend\nreturn Inner(nil)", { DebugLevel = 0 })
	const Success, Message = pcall(Fiu.Load(Bytecode, NewEnv(), NewErrorConfig(true)))

	assert(not Success, "indexing nil must fail")
	assert(string.find(tostring(Message), "{ Name: (??) PC: ", 1, true) ~= nil, `stripped function names become (??), got {tostring(Message)}`)
	assert(string.find(tostring(Message), "Line:", 1, true) == nil, "no line numbers without line info")
end

const function ErrorLineAcrossCompileProfiles()
	const Source = "local A = ...\nlocal B = ...\nlocal Gap = 0\nlocal C = A + B + nil + Gap\nreturn C"

	for Optimization = 0, 2 do
		for Debug = 1, 2 do
			const Bytecode = CompileProfile(Source, { OptimizationLevel = Optimization, DebugLevel = Debug })
			const Success, Message = pcall(Fiu.Load(Bytecode, NewEnv(), NewErrorConfig(true)), 1, 2)

			assert(not Success, "arithmetic on nil must fail")
			assert(ReadWrapper(Message).Line == 4, `-O{Optimization} -g{Debug}: line 4 expected, got {ReadWrapper(Message).Line}`)
		end
	end
end

const function ErrorRawStringMessage()
	const Success, Message = pcall(Execute, "error('plain', 0)", NewErrorConfig(false))

	assert(not Success and (Message :: unknown) == "plain", `raw string error passes through, got {tostring(Message)}`)
end

const function ErrorWrappedStringMessage()
	const Success, Message = pcall(Execute, "error('plain', 0)", NewErrorConfig(true))

	assert(not Success, "must error")
	assert(string.match(tostring(Message), "^Fiu VM Error { .- }: plain$") ~= nil, `wrapper then message, got {tostring(Message)}`)
end

const function ErrorWrapperDoesNotAddPosition()
	const Success, Message = pcall(Execute, "error('plain', 0)", NewErrorConfig(true))

	assert(not Success, "must error")
	assert(string.find(tostring(Message), "Fiu.luau", 1, true) == nil, "level 0 error text carries no Fiu source position")
end

const function ErrorRawTablePassesThrough()
	const Success, Message = pcall(Execute, "local Payload = ...\nerror(Payload)", NewErrorConfig(false), { Code = 7 })

	assert(not Success and type(Message) == "table" and (Message :: Fields).Code == 7, "raw mode rethrows the original table")
end

const function ErrorRawDoesNotNeedProxyFlag()
	const Config = NewErrorConfig(false)

	Config.AllowProxyErrors = false

	const Payload = { Code = 8 }
	const Success, Message = pcall(Execute, "local Payload = ...\nerror(Payload)", Config, Payload)

	assert(not Success and Message == Payload, "AllowProxyErrors only matters when ErrorHandling is on")
end

-- AllowProxyErrors

const function NewProxyConfig(Allow: boolean): Settings
	const Config = NewConfig()

	Config.AllowProxyErrors = Allow

	return Config
end

const function ProxyErrorsPassThrough()
	const Payload = { Code = 9 }
	const Success, Message = pcall(Execute, "local Payload = ...\nerror(Payload)", NewProxyConfig(true), Payload)

	assert(not Success, "must error")
	assert(Message == Payload, "the exact table is rethrown, unchanged")
end

const function ProxyErrorsBecomeTypeName()
	const Success, Message = pcall(Execute, "local Payload = ...\nerror(Payload)", NewProxyConfig(false), { Code = 9 })

	assert(not Success, "must error")
	assert(string.match(tostring(Message), "^Fiu VM Error { .- }: table$") ~= nil, `message becomes the type name, got {tostring(Message)}`)
end

const function ProxyErrorBooleanBecomesTypeName()
	const Success, Message = pcall(Execute, "error(true)", NewProxyConfig(false))

	assert(not Success, "must error")
	assert(string.match(tostring(Message), "^Fiu VM Error { .- }: boolean$") ~= nil, `boolean errors report their type, got {tostring(Message)}`)
end

const function ProxyErrorBooleanPassesThrough()
	const Success, Message = pcall(Execute, "error(true)", NewProxyConfig(true))

	assert(not Success and (Message :: unknown) == true, "booleans pass through when proxy errors are allowed")
end

const function ProxyErrorNilBecomesTypeName()
	const Success, Message = pcall(Execute, "error(nil)", NewProxyConfig(false))

	assert(not Success, "must error")
	assert(string.match(tostring(Message), "^Fiu VM Error { .- }: nil$") ~= nil, `nil errors report nil, got {tostring(Message)}`)
end

const function ProxyErrorStringsAreWrappedEitherWay()
	for _, Allow in { true, false } do
		const Success, Message = pcall(Execute, "error('text', 0)", NewProxyConfig(Allow))

		assert(not Success, "must error")
		assert(string.match(tostring(Message), "^Fiu VM Error { .- }: text$") ~= nil, `strings are always wrapped, got {tostring(Message)}`)
	end
end

const function ProxyErrorThroughNestedFunctions()
	const Source = "local Payload = ...\nlocal function Inner()\n\terror(Payload)\nend\nlocal function Outer()\n\tInner()\nend\nOuter()"
	const Payload = { Code = 10 }
	const Success, Message = pcall(Execute, Source, NewProxyConfig(true), Payload)

	assert(not Success and Message == Payload, "the table survives every wrapper layer")
end

const function ProxyErrorCaughtByPcallInsideChunk()
	const Source = "local Payload = ...\nlocal Ok, Caught = pcall(error, Payload)\nreturn Ok, Caught == Payload"
	const Result = Execute(Source, NewProxyConfig(false), { Code = 11 })

	assert(Result[1] == false and Result[2] == true, "pcall inside the chunk is not affected by the wrapper")
end

const function ProxyErrorNumberMatchesStock()
	const Source = "local Ok, Caught = pcall(function()\n\terror(42, 0)\nend)\nreturn type(Caught), Caught"
	const Compiled = Luau.compile(Source)
	const Stock = table.pack(Luau.load(Compiled, "=Stock", NewEnv())())
	const Actual = table.pack(Fiu.Load(Compiled.bytecode, NewEnv(), NewProxyConfig(true))())

	assert(Stock[1] == "number" and Stock[2] == 42, "stock Luau hands the number back to pcall")
	assert(Actual[1] == Stock[1], `a number error caught by pcall inside the chunk must stay a number, Fiu returned {Actual[1]}: {tostring(Actual[2])}`)
	assert(Actual[2] == Stock[2], `value changed from {tostring(Stock[2])} to {tostring(Actual[2])}`)
end

-- DecodeOp

const DecodeSource = "local A = ...\nreturn A + 5"
const AddKOpcode = 39
const SubKOpcode = 40

const function CountInstructions(Target: unknown): number
	local Count = 0

	for _, Proto in (Target :: { ProtoList: { { Code: { { Opcode: number } } } } }).ProtoList do
		for _, Inst in Proto.Code do
			if Inst.Opcode >= 0 then
				Count += 1
			end
		end
	end

	return Count
end

const function NewCountingConfig(State: { Calls: number }): Settings
	const Config = NewConfig()

	const function Decode(Word: number): number
		State.Calls += 1

		return Word
	end

	Config.DecodeOp = Decode

	return Config
end

const function AddToSubtract(Word: number): number
	if bit32.band(Word, 0xFF) == AddKOpcode then
		return SubKOpcode
	end

	return Word
end

const function Pollute(Word: number): number
	return Word + 0x12300
end

const function DecodeIdentityCounted()
	const State = { Calls = 0 }
	const Config = NewCountingConfig(State)
	const Entry = Fiu.Load(Compile(DecodeSource), NewEnv(), Config)

	assert(State.Calls == CountInstructions(Fiu.Deserialize(Compile(DecodeSource))), `DecodeOp should run once per instruction, ran {State.Calls}`)
	assert(Entry(6) == 11, "identity decode runs the program")
end

const function DecodeSkipsAuxWords()
	const State = { Calls = 0 }
	const Bytecode = Compile("local T = ...\nT.Field = 1\nreturn { 1, 2, 3 }")
	const Module = Fiu.Deserialize(Bytecode, NewCountingConfig(State))
	local AuxWords = 0

	for _, Inst in (Module.MainProto.Code :: { { Opcode: number } }) do
		if Inst.Opcode == -1 then
			AuxWords += 1
		end
	end

	assert(AuxWords >= 2, "SETTABLEKS and NEWTABLE carry AUX words")
	assert(State.Calls == CountInstructions(Module), `AUX words are not decoded, DecodeOp ran {State.Calls} times for {CountInstructions(Module)} instructions`)
end

const function DecodeReceivesFullWords()
	const Seen: { number } = {}
	const Config = NewConfig()

	const function Decode(Word: number): number
		table.insert(Seen, Word)

		return Word
	end

	Config.DecodeOp = Decode

	const Bytecode = Compile("local A, B = ...\nlocal T = {}\nT[A] = B * 2\nreturn T[A] + A")
	const Module = Fiu.Deserialize(Bytecode, Config)
	local Position = 0

	for _, Inst in (Module.MainProto.Code :: { { Opcode: number, OpMode: number, A: number, B: number, C: number } }) do
		if Inst.Opcode < 0 then
			continue
		end

		Position += 1

		assert(bit32.band(Seen[Position], 0xFF) == Inst.Opcode, `word {Position} carries opcode {Inst.Opcode}`)

		if Inst.OpMode == 3 then
			assert(bit32.band(bit32.rshift(Seen[Position], 8), 0xFF) == Inst.A, "A byte")
			assert(bit32.band(bit32.rshift(Seen[Position], 16), 0xFF) == Inst.B, "B byte")
			assert(bit32.band(bit32.rshift(Seen[Position], 24), 0xFF) == Inst.C, "C byte")
		end
	end

	assert(Position == #Seen, "every decoded word was an instruction word")
end

const function DecodeRemapsSemantics()
	const Config = NewConfig()

	Config.DecodeOp = AddToSubtract

	assert(Fiu.Load(Compile(DecodeSource), NewEnv(), Config)(6) == 1, "ADDK remapped to SUBK computes 6 - 5")
end

const function DecodeRemapsEverywhere()
	const Config = NewConfig()

	Config.DecodeOp = AddToSubtract

	const Entry = Fiu.Load(Compile("local function Bump(X)\n\treturn X + 5\nend\nlocal A = ...\nreturn Bump(A) + 5"), NewEnv(), Config)

	assert(Entry(20) == 10, "every proto is decoded through DecodeOp: (20 - 5) - 5")
end

const function DecodeResultIsMasked()
	const Config = NewConfig()

	Config.DecodeOp = Pollute

	assert(Fiu.Load(Compile(DecodeSource), NewEnv(), Config)(6) == 11, "only the low byte of the decoded value selects the opcode")
end

const function DecodeUpdatesOpNames()
	const Config = NewConfig()

	Config.DecodeOp = AddToSubtract

	const Module = Fiu.Deserialize(Compile(DecodeSource), Config)
	local Names = ""

	for _, Inst in (Module.MainProto.Code :: { { OpName: string } }) do
		Names ..= `{Inst.OpName} `
	end

	assert(string.find(Names, "SUBK", 1, true) ~= nil and string.find(Names, "ADDK", 1, true) == nil, `OpName reflects the decoded opcode, got {Names}`)
	assert(table.find(Module.MainProto.DebugCode, SubKOpcode) ~= nil and table.find(Module.MainProto.DebugCode, AddKOpcode) == nil, "DebugCode stores the decoded opcode")
end

const function DecodeIdentityAcrossCompileProfiles()
	for Optimization = 0, 2 do
		const Bytecode = CompileProfile(DecodeSource, { OptimizationLevel = Optimization })
		const State = { Calls = 0 }
		const Config = NewCountingConfig(State)
		const Entry = Fiu.Load(Bytecode, NewEnv(), Config)

		assert(State.Calls == CountInstructions(Fiu.Deserialize(Bytecode)), `-O{Optimization}: one DecodeOp call per instruction`)
		assert(Entry(6) == 11, `-O{Optimization}: result`)
	end
end

const function DecodeCountMatchesInstructionCount()
	const Bytecode = Compile("local T = {}\nfor I = 1, 3 do\n\tT[I] = I * 2\nend\nreturn T")
	local Calls = 0
	const Config = NewConfig()

	const function Decode(Word: number): number
		Calls += 1

		return Word
	end

	Config.DecodeOp = Decode

	const Module = Fiu.Deserialize(Bytecode, Config)
	local Instructions = 0

	for _, Proto in Module.ProtoList do
		for _, Inst in Proto.Code do
			if Inst.Opcode >= 0 then
				Instructions += 1
			end
		end
	end

	assert(Calls == Instructions, `DecodeOp ran {Calls} times for {Instructions} instructions`)
end

const function DecodeErrorPropagates()
	const Config = NewConfig()

	const function Decode(Word: number): number
		error("decoder exploded", 0)
	end

	Config.DecodeOp = Decode

	ExpectError("decoder exploded", Fiu.Deserialize, Compile("return 1"), Config)
end

const function DecodeRunsOnCompilerOutputToo()
	local Calls = 0
	const Config = NewConfig()

	const function Decode(Word: number): number
		Calls += 1

		return Word
	end

	Config.DecodeOp = Decode

	Fiu.Deserialize(Compile("return 1"), Config)

	assert(Calls >= 3, `compiler bytecode is decoded as well, {Calls} calls`)
end

-- UseNativeNamecall and NamecallHandler

const NamecallSource = "local T = ...\nreturn T:Add(1, 2)"

const function NewNamecallConfig(Log: { string }, Native: boolean): Settings
	const Config = NewConfig()

	Config.UseNativeNamecall = Native

	const function Handle(Name: string, ...: unknown): (boolean, ...unknown)
		table.insert(Log, Name)

		if Name == "Add" then
			const Left, Right = select(2, ...)

			return true, (Left :: number) + (Right :: number)
		end

		return false
	end

	Config.NamecallHandler = Handle

	return Config
end

const function NamecallClaimed()
	const Log: { string } = {}
	const Receiver = { Add = ReturnFallback }
	const Result = Execute(NamecallSource, NewNamecallConfig(Log, true), Receiver)

	assert(Result[1] == 3, `handler result expected, got {tostring(Result[1])}`)
	assert(#Log == 1 and Log[1] == "Add", "handler invoked once with the method name")
end

const function NamecallDisabledSkipsHandler()
	const Log: { string } = {}
	const Receiver = { Add = ReceiverAddPlusHundred }
	const Result = Execute(NamecallSource, NewNamecallConfig(Log, false), Receiver)

	assert(Result[1] == 103, "regular method call is used")
	assert(#Log == 0, "handler is not consulted when UseNativeNamecall is false")
end

const function NamecallFallsBack()
	const Log: { string } = {}
	const Receiver = { Other = ReceiverIncrement }
	const Result = Execute("local T = ...\nreturn T:Other(41)", NewNamecallConfig(Log, true), Receiver)

	assert(Result[1] == 42, "false from the handler falls back to the method lookup")
	assert(#Log == 1 and Log[1] == "Other", "handler saw the method first")
end

const function NamecallHandlerReceivesSelfAndArguments()
	local Captured: Packed? = nil
	const Config = NewConfig()
	const Receiver: Store = {}

	Config.UseNativeNamecall = true

	const function Handle(Name: string, ...: unknown): (boolean, ...unknown)
		Captured = table.pack(Name, ...)

		return true, "ok"
	end

	Config.NamecallHandler = Handle

	Execute("local T = ...\nreturn T:Method('a', 2, true)", Config, Receiver)

	const Seen = Captured :: Packed

	assert(Seen.n == 5, `five values expected, got {Seen.n}`)
	assert(Seen[1] == "Method" and Seen[2] == Receiver and Seen[3] == "a" and Seen[4] == 2 and Seen[5] == true, "name, self, arguments in order")
end

const function NamecallFixedResults()
	const Config = NewConfig()

	Config.UseNativeNamecall = true

	const function Handle(): (boolean, ...unknown)
		return true, "first", "second", "third"
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local T = ...\nlocal A, B = T:Pair()\nreturn A, B", Config, {})

	assert(Result.n == 2 and Result[1] == "first" and Result[2] == "second", "fixed result count truncates extra values")
end

const function NamecallFixedResultsPadded()
	const Config = NewConfig()

	Config.UseNativeNamecall = true

	const function Handle(): (boolean, ...unknown)
		return true, "only"
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local T = ...\nlocal A, B, C = T:Pair()\nreturn A, B, C", Config, {})

	assert(Result.n == 3 and Result[1] == "only" and Result[2] == nil and Result[3] == nil, "missing values are nil")
end

const function NamecallMultretResults()
	const Config = NewConfig()

	Config.UseNativeNamecall = true

	const function Handle(): (boolean, ...unknown)
		return true, 1, 2, 3, 4
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local T = ...\nreturn T:Many()", Config, {})

	assert(Result.n == 4 and Result[1] == 1 and Result[4] == 4, `all four results expected, got {Result.n}`)
end

const function NamecallZeroResults()
	const Config = NewConfig()

	Config.UseNativeNamecall = true

	const function Handle(): (boolean, ...unknown)
		return true
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local T = ...\nreturn T:Nothing()", Config, {})

	assert(Result.n == 0, `no results expected, got {Result.n}`)
end

const function NamecallMultretArguments()
	local Captured: Packed? = nil
	const Config = NewConfig()
	const Receiver: Store = {}

	Config.UseNativeNamecall = true

	const function Handle(Name: string, ...: unknown): (boolean, ...unknown)
		Captured = table.pack(...)

		return true, "done"
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local T = ...\nreturn T:Sum(select(2, ...))", Config, Receiver, 10, 20, 30)
	const Seen = Captured :: Packed

	assert(Result[1] == "done", "call completes")
	assert(Seen.n == 4, `self plus three arguments expected, got {Seen.n}`)
	assert(Seen[1] == Receiver and Seen[2] == 10 and Seen[3] == 20 and Seen[4] == 30, "open argument list expands in order")
end

const function NamecallMultretArgumentsSummed()
	const Config = NewConfig()

	Config.UseNativeNamecall = true

	const function Handle(Name: string, ...: unknown): (boolean, ...unknown)
		local Total = 0

		for Index = 2, select("#", ...) do
			Total += select(Index, ...) :: number
		end

		return true, Total
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local T = ...\nreturn T:Sum(select(2, ...))", Config, {}, 1, 2, 3, 4)

	assert(Result[1] == 10, `sum of the open arguments expected, got {tostring(Result[1])}`)
end

const function NamecallStringMethodClaimed()
	const Config = NewConfig()

	Config.UseNativeNamecall = true

	const function Handle(Name: string, ...: unknown): (boolean, ...unknown)
		return true, `claimed {Name}`
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local S = ...\nreturn S:upper()", Config, "abc")

	assert(Result[1] == "claimed upper", "string methods can be claimed too")
end

const function NamecallStringMethodFallback()
	const Config = NewConfig()

	Config.UseNativeNamecall = true

	const function Handle(): (boolean, ...unknown)
		return false
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local S = ...\nreturn S:upper()", Config, "abc")

	assert(Result[1] == "ABC", "unclaimed string methods use the string metatable")
end

const function NamecallNonTrueIsFallback()
	const Config = NewConfig()

	Config.UseNativeNamecall = true

	const function Handle(): (boolean, ...unknown)
		return (1 :: unknown) :: boolean, "ignored"
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local T = ...\nreturn T:Value()", Config, { Value = ReturnReal })

	assert(Result[1] == "real", "only the exact value true claims the call")
end

const function NamecallNoValuesIsFallback()
	const Config = NewConfig()

	Config.UseNativeNamecall = true

	const function Handle(): (boolean, ...unknown)
		return (nil :: unknown) :: boolean
	end

	Config.NamecallHandler = Handle

	const Result = Execute("local T = ...\nreturn T:Value()", Config, { Value = ReturnReal })

	assert(Result[1] == "real", "a nil answer falls back")
end

const function NamecallClaimedSkipsMethodLookup()
	const Config = NewConfig()
	local Looked = false

	Config.UseNativeNamecall = true

	const function Handle(): (boolean, ...unknown)
		return true, "claimed"
	end

	Config.NamecallHandler = Handle

	const Source = "local Mark = ...\nlocal T = setmetatable({}, { __index = function() Mark() end })\nreturn T:Anything()"
	const function MarkLooked()
		Looked = true
	end

	const Result = Execute(Source, Config, MarkLooked)

	assert(Result[1] == "claimed", "claimed")
	assert(not Looked, "the method is never looked up on a claimed call")
end

const function NamecallRepeatedInLoop()
	const Log: { string } = {}
	const Source = "local T = ...\nlocal Total = 0\nfor I = 1, 5 do\n\tTotal += T:Add(I, I)\nend\nreturn Total"
	const Result = Execute(Source, NewNamecallConfig(Log, true), {})

	assert(Result[1] == 30, `5 claimed calls expected to sum to 30, got {tostring(Result[1])}`)
	assert(#Log == 5, "handler runs for every call")
end

const function NamecallClaimedFollowedByCode()
	const Log: { string } = {}
	const Source = "local T = ...\nlocal A = T:Add(1, 2)\nlocal B = T:Add(A, 10)\nreturn A, B"
	const Result = Execute(Source, NewNamecallConfig(Log, true), {})

	assert(Result[1] == 3 and Result[2] == 13, "execution resumes after the skipped CALL")
end

-- Load with module tables and Close

const function LoadAcceptsModuleTable()
	const Config = NewConfig()
	const Module = Fiu.Deserialize(Compile("local A = ...\nreturn A * 2"), Config)
	const Entry = Fiu.Load(Module, NewEnv(), Config)

	assert(Entry(21) == 42, "an already-deserialized module can be loaded")
end

const function LoadAcceptsModuleTableWithoutConfig()
	const Module = Fiu.Deserialize(Compile("local A = ...\nreturn A * 2"))
	const Entry = Fiu.Load(Module, NewEnv())

	assert(Entry(4) == 8, "module tables load without a Config")
end

const function LoadModuleTableIsNotRedeserialized()
	local Calls = 0
	const Config = NewConfig()

	const function Decode(Word: number): number
		Calls += 1

		return Word
	end

	Config.DecodeOp = Decode

	const Module = Fiu.Deserialize(Compile("return 1"), Config)
	const Before = Calls

	Fiu.Load(Module, NewEnv(), Config)
	Fiu.Load(Module, NewEnv(), Config)

	assert(Calls == Before, "loading a module table does not decode again")
end

const function LoadModuleTableSharedBetweenLoads()
	const Module = Fiu.Deserialize(Compile("local Count = ...\nreturn function() return Count end"))
	const First = Fiu.Load(Module, NewEnv())
	const Second = Fiu.Load(Module, NewEnv())

	assert((First(1) :: () -> unknown)() == 1 and (Second(2) :: () -> unknown)() == 2, "two instantiations of one module stay independent")
end

const function LoadModuleTableEditsAreHonored()
	const Module = Fiu.Deserialize(Compile("return 1"))
	const Code = Module.MainProto.Code

	for _, Inst in Code do
		if Inst.OpName == "LOADN" then
			Inst.D = 99
		end
	end

	assert(Fiu.Load(Module, NewEnv())() == 99, "Load executes the module table as given")
end

const function LoadAcceptsBuffer()
	const Entry = Fiu.Load(buffer.fromstring(Compile("return 'from buffer'")), NewEnv(), NewConfig())

	assert(Entry() == "from buffer", "Load accepts a buffer")
end

const function LoadReturnsTwoValues()
	const Count = select("#", Fiu.Load(Compile("return 1"), NewEnv(), NewConfig()))
	const Entry, Close = Fiu.Load(Compile("return 1"), NewEnv(), NewConfig())

	assert(Count == 2, `Load returns two values, got {Count}`)
	assert(type(Entry) == "function" and type(Close) == "function", "a function and a Close function")
end

const function LoadEnvironmentGlobals()
	const Env = NewEnv()
	const Entry = Fiu.Load(Compile("Counter = (Counter or 0) + 1\nreturn Counter"), Env, NewConfig())

	assert(Entry() == 1 and Entry() == 2, "GETGLOBAL and SETGLOBAL run against Env")
	assert(Env.Counter == 2, "SETGLOBAL wrote into the supplied environment")
end

const function LoadEnvironmentsIndependent()
	const Bytecode = Compile("Value = (Value or 0) + 1\nreturn Value")
	const First = NewEnv()
	const Second = NewEnv()
	const EntryOne = Fiu.Load(Bytecode, First, NewConfig())
	const EntryTwo = Fiu.Load(Bytecode, Second, NewConfig())

	EntryOne()
	EntryOne()

	assert(EntryTwo() == 1, "environments do not leak between loads")
	assert(First.Value == 2 and Second.Value == 1, "each environment holds its own counter")
end

const function NewTicker(Limit: number): (() -> (), { Closer: (() -> ())?, Count: number })
	const State: { Closer: (() -> ())?, Count: number } = { Closer = nil, Count = 0 }

	const function Tick()
		State.Count += 1

		if State.Count >= Limit then
			(State.Closer :: () -> ())()
		end
	end

	return Tick, State
end

const function CloseStopsInfiniteLoop()
	const Tick, State = NewTicker(1)
	const Entry, Close = Fiu.Load(Compile("local Tick = ...\nwhile true do\n\tTick()\nend"), NewEnv(), NewConfig())

	State.Closer = Close

	const Result = table.pack(Entry(Tick))

	assert(State.Count == 1, `loop stopped after the first tick, ran {State.Count}`)
	assert(Result.n == 0, "an interrupted function returns nothing")
end

const function CloseStopsAfterManyIterations()
	const Tick, State = NewTicker(5)
	const Entry, Close = Fiu.Load(Compile("local Tick = ...\nfor _ = 1, 1000000 do\n\tTick()\nend"), NewEnv(), NewConfig())

	State.Closer = Close

	Entry(Tick)

	assert(State.Count == 5, `exactly five ticks expected, got {State.Count}`)
end

const function CloseStopsRawMode()
	const Tick, State = NewTicker(3)
	const Config = NewConfig()

	Config.ErrorHandling = false

	const Entry, Close = Fiu.Load(Compile("local Tick = ...\nwhile true do\n\tTick()\nend"), NewEnv(), Config)

	State.Closer = Close

	Entry(Tick)

	assert(State.Count == 3, `three ticks expected without the error wrapper, got {State.Count}`)
end

const function CloseBeforeCallStopsImmediately()
	local Calls = 0
	const Entry, Close = Fiu.Load(Compile("local Tick = ...\nTick()\nreturn 'ran'"), NewEnv(), NewConfig())

	Close()

	const function CountCall()
		Calls += 1
	end

	const Result = table.pack(Entry(CountCall))

	assert(Calls == 0, "no instruction runs after Close")
	assert(Result.n == 0, "no values returned")
end

const function CloseStopsNestedFunctions()
	const Tick, State = NewTicker(1)
	const Source = "local Tick = ...\nlocal function Work()\n\twhile true do\n\t\tTick()\n\tend\nend\nWork()\nreturn 'finished'"
	const Entry, Close = Fiu.Load(Compile(Source), NewEnv(), NewConfig())

	State.Closer = Close

	const Result = table.pack(Entry(Tick))

	assert(State.Count == 1, "the inner loop stopped")
	assert(Result.n == 0, "the outer function stops too instead of continuing past the call")
end

const function CloseAffectsEveryClosureOfTheLoad()
	const Entry, Close = Fiu.Load(Compile("return function() return 'alive' end"), NewEnv(), NewConfig())
	const Inner = Entry() :: () -> unknown

	assert(Inner() == "alive", "closure works before Close")

	Close()

	assert(select("#", Inner()) == 0, "closures created earlier stop running")
	assert(select("#", Entry()) == 0, "so does the entry function")
end

const function CloseIsPerLoad()
	const Bytecode = Compile("return 'alive'")
	const EntryOne, CloseOne = Fiu.Load(Bytecode, NewEnv(), NewConfig())
	const EntryTwo = Fiu.Load(Bytecode, NewEnv(), NewConfig())

	CloseOne()

	assert(select("#", EntryOne()) == 0, "closed load stops")
	assert(EntryTwo() == "alive", "another load of the same bytecode keeps running")
end

const function CloseIsIdempotent()
	const Close = select(2, Fiu.Load(Compile("return 1"), NewEnv(), NewConfig()))

	Close()
	Close()
	Close()
end

const function CloseReturnsNothing()
	const Close = select(2, Fiu.Load(Compile("return 1"), NewEnv(), NewConfig()))

	assert(select("#", Close()) == 0, "Close returns no values")
end

const function CloseDoesNotRaiseOnPendingCall()
	const Tick, State = NewTicker(1)
	const Entry, Close = Fiu.Load(Compile("local Tick = ...\nlocal Value = Tick() or 'unset'\nreturn Value"), NewEnv(), NewConfig())

	State.Closer = Close

	const Success, Problem = pcall(Entry, Tick)

	assert(Success, `Close from inside a host call must not raise, got {tostring(Problem)}`)
end

const function CloseModuleLoadedClosure()
	const Tick, State = NewTicker(2)
	const Config = NewConfig()
	const Module = Fiu.Deserialize(Compile("local Tick = ...\nwhile true do\n\tTick()\nend"), Config)
	const Entry, Close = Fiu.Load(Module, NewEnv(), Config)

	State.Closer = Close

	Entry(Tick)

	assert(State.Count == 2, "Close works for module-table loads as well")
end

const Tests: { Types.Test } = {
	{ Name = "settings/defaults-scalars", Run = DefaultsScalars },
	{ Name = "settings/defaults-tables", Run = DefaultsTables },
	{ Name = "settings/defaults-fresh", Run = DefaultsFresh },
	{ Name = "settings/defaults-decode-identity", Run = DefaultsDecodeIdentity },
	{ Name = "settings/defaults-vector-ctor-errors", Run = DefaultsVectorCtorErrors },
	{ Name = "settings/defaults-namecall-handler-errors", Run = DefaultsNamecallHandlerErrors },
	{ Name = "settings/defaults-validate", Run = DefaultsValidate },
	{ Name = "settings/defaults-validate-returns-nothing", Run = DefaultsReturnsNothing },
	{ Name = "settings/validate-custom-table", Run = ValidateCustomTable },
	{ Name = "settings/validate-not-table", Run = ValidateNotTable },
	{ Name = "settings/validate-missing-fields", Run = ValidateMissingFields },
	{ Name = "settings/validate-reports-first-failure", Run = ValidateReportsFirstFailure },
	{ Name = "settings/validate-ignores-extra-fields", Run = ValidateIgnoresExtraFields },
	{ Name = "settings/validate-does-not-mutate", Run = ValidateDoesNotMutate },
	{ Name = "settings/validate-number-not-coerced", Run = ValidateNumberNotCoerced },
	{ Name = "settings/load-validates-config", Run = LoadValidatesConfig },
	{ Name = "settings/deserialize-validates-config", Run = DeserializeValidatesConfig },
	{ Name = "settings/load-validates-before-reading", Run = LoadValidatesBeforeReading },
	{ Name = "settings/load-config-nil", Run = LoadConfigNil },
	{ Name = "settings/deserialize-config-nil", Run = DeserializeConfigNil },
	{ Name = "settings/config-nil-vector-needs-constructor", Run = ConfigNilVectorNeedsConstructor },
	{ Name = "settings/config-nil-plain-chunk-needs-no-constructor", Run = ConfigNilPlainChunkNeedsNoConstructor },
	{ Name = "settings/load-config-provided", Run = LoadConfigProvided },
	{ Name = "settings/load-reads-config-at-load-time", Run = LoadReadsConfigAtLoadTime },
	{ Name = "settings/vector-size-three-arguments", Run = VectorSizeThreeArguments },
	{ Name = "settings/vector-size-four-arguments", Run = VectorSizeFourArguments },
	{ Name = "settings/vector-size-default-is-four", Run = VectorSizeDefaultIsFour },
	{ Name = "settings/vector-size-anything-but-four-is-three", Run = VectorSizeAnythingButFourIsThree },
	{ Name = "settings/vector-constructor-result-is-used", Run = VectorConstructorResultIsUsed },
	{ Name = "settings/vector-real-value", Run = VectorRealValue },
	{ Name = "settings/vector-constructed-at-load-not-run-time", Run = VectorConstructedAtLoadNotRunTime },
	{ Name = "settings/vector-float32-precision", Run = VectorFloatPrecision },
	{ Name = "settings/vector-multiple-constants", Run = VectorMultipleConstants },
	{ Name = "settings/import-runtime-lookup", Run = ImportRuntimeLookup },
	{ Name = "settings/import-constants-frozen-at-load", Run = ImportConstantsFrozenAtLoad },
	{ Name = "settings/import-constants-use-static-not-env", Run = ImportConstantsUseStaticNotEnv },
	{ Name = "settings/import-constants-one-component", Run = ImportConstantsOneComponent },
	{ Name = "settings/import-constants-two-components", Run = ImportConstantsTwoComponents },
	{ Name = "settings/import-constants-three-components", Run = ImportConstantsThreeComponents },
	{ Name = "settings/import-constants-missing-base", Run = ImportConstantsMissingBase },
	{ Name = "settings/import-constants-missing-middle", Run = ImportConstantsMissingMiddle },
	{ Name = "settings/import-constants-missing-leaf", Run = ImportConstantsMissingLeaf },
	{ Name = "settings/import-runtime-missing-base-errors", Run = ImportRuntimeMissingBaseErrors },
	{ Name = "settings/import-constants-ignore-extensions", Run = ImportConstantsIgnoreExtensions },
	{ Name = "settings/import-constants-do-not-affect-globals", Run = ImportConstantsDoNotAffectGlobals },
	{ Name = "settings/import-constants-static-mutation-after-load", Run = ImportConstantsStaticMutationAfterLoad },
	{ Name = "settings/extensions-override-import", Run = ExtensionsOverrideImport },
	{ Name = "settings/extensions-add-missing-global", Run = ExtensionsAddMissingGlobal },
	{ Name = "settings/extensions-override-getglobal", Run = ExtensionsOverrideGetGlobal },
	{ Name = "settings/extensions-do-not-affect-setglobal", Run = ExtensionsDoNotAffectSetGlobal },
	{ Name = "settings/extensions-fall-back-to-environment", Run = ExtensionsFallBackToEnvironment },
	{ Name = "settings/extensions-empty-is-harmless", Run = ExtensionsEmptyIsHarmless },
	{ Name = "settings/extensions-read-at-run-time", Run = ExtensionsReadAtRunTime },
	{ Name = "settings/extensions-override-builtin-function", Run = ExtensionsOverrideBuiltinFunction },
	{ Name = "settings/reuse-same-capture-same-object", Run = ReuseSameCaptureSameObject },
	{ Name = "settings/reuse-changed-capture-new-object", Run = ReuseChangedCaptureNewObject },
	{ Name = "settings/reuse-disabled-always-new-object", Run = ReuseDisabledAlwaysNewObject },
	{ Name = "settings/reuse-no-capture-same-object", Run = ReuseNoCaptureSameObject },
	{ Name = "settings/reuse-no-capture-disabled", Run = ReuseNoCaptureDisabled },
	{ Name = "settings/reuse-loop-shares-closure", Run = ReuseLoopSharesClosure },
	{ Name = "settings/reuse-loop-with-stable-capture", Run = ReuseLoopWithStableCapture },
	{ Name = "settings/reuse-cache-is-per-instruction", Run = ReuseCacheIsPerInstruction },
	{ Name = "settings/reuse-cache-is-per-load", Run = ReuseCacheIsPerLoad },
	{ Name = "settings/reuse-nil-capture-compares", Run = ReuseNilCaptureCompares },
	{ Name = "settings/reuse-uses-raw-equality", Run = ReuseUsesRawEquality },
	{ Name = "settings/reuse-matches-stock-identity-pattern", Run = ReuseMatchesStockIdentityPattern },
	{ Name = "settings/iteration-enabled-table", Run = IterationEnabledTable },
	{ Name = "settings/iteration-disabled-table-errors", Run = IterationDisabledTableErrors },
	{ Name = "settings/iteration-disabled-wrapped-error", Run = IterationDisabledWrappedError },
	{ Name = "settings/iteration-disabled-next-still-works", Run = IterationDisabledNextStillWorks },
	{ Name = "settings/iteration-disabled-pairs-still-works", Run = IterationDisabledPairsStillWorks },
	{ Name = "settings/iteration-disabled-ipairs-still-works", Run = IterationDisabledIpairsStillWorks },
	{ Name = "settings/iteration-disabled-custom-iterator", Run = IterationDisabledCustomIterator },
	{ Name = "settings/iteration-enabled-metamethod-iter", Run = IterationEnabledMetamethodIter },
	{ Name = "settings/iteration-disabled-metamethod-iter-ignored", Run = IterationDisabledMetamethodIterIgnored },
	{ Name = "settings/iteration-enabled-empty-table", Run = IterationEnabledEmptyTable },
	{ Name = "settings/iteration-enabled-nested-loops", Run = IterationEnabledNestedLoops },
	{ Name = "settings/iteration-enabled-break-and-reenter", Run = IterationEnabledBreakAndReenter },
	{ Name = "settings/error-wrapper-present", Run = ErrorWrapperPresent },
	{ Name = "settings/error-wrapper-absent", Run = ErrorWrapperAbsent },
	{ Name = "settings/error-wrapper-fields", Run = ErrorWrapperFields },
	{ Name = "settings/error-line-matches-source-line", Run = ErrorLineMatchesSourceLine },
	{ Name = "settings/error-line-matches-stock-line", Run = ErrorLineMatchesStockLine },
	{ Name = "settings/error-function-name", Run = ErrorFunctionName },
	{ Name = "settings/error-anonymous-function-name", Run = ErrorAnonymousFunctionName },
	{ Name = "settings/error-without-line-info", Run = ErrorWithoutLineInfo },
	{ Name = "settings/error-without-debug-names", Run = ErrorWithoutDebugNames },
	{ Name = "settings/error-line-across-compile-profiles", Run = ErrorLineAcrossCompileProfiles },
	{ Name = "settings/proxy-error-number-matches-stock", Run = ProxyErrorNumberMatchesStock },
	{ Name = "settings/error-raw-string-message", Run = ErrorRawStringMessage },
	{ Name = "settings/error-wrapped-string-message", Run = ErrorWrappedStringMessage },
	{ Name = "settings/error-wrapper-does-not-add-position", Run = ErrorWrapperDoesNotAddPosition },
	{ Name = "settings/error-raw-table-passes-through", Run = ErrorRawTablePassesThrough },
	{ Name = "settings/error-raw-does-not-need-proxy-flag", Run = ErrorRawDoesNotNeedProxyFlag },
	{ Name = "settings/proxy-errors-pass-through", Run = ProxyErrorsPassThrough },
	{ Name = "settings/proxy-errors-become-type-name", Run = ProxyErrorsBecomeTypeName },
	{ Name = "settings/proxy-error-boolean-becomes-type-name", Run = ProxyErrorBooleanBecomesTypeName },
	{ Name = "settings/proxy-error-boolean-passes-through", Run = ProxyErrorBooleanPassesThrough },
	{ Name = "settings/proxy-error-nil-becomes-type-name", Run = ProxyErrorNilBecomesTypeName },
	{ Name = "settings/proxy-error-strings-are-wrapped-either-way", Run = ProxyErrorStringsAreWrappedEitherWay },
	{ Name = "settings/proxy-error-through-nested-functions", Run = ProxyErrorThroughNestedFunctions },
	{ Name = "settings/proxy-error-caught-by-pcall-inside-chunk", Run = ProxyErrorCaughtByPcallInsideChunk },
	{ Name = "settings/decode-identity-counted", Run = DecodeIdentityCounted },
	{ Name = "settings/decode-skips-aux-words", Run = DecodeSkipsAuxWords },
	{ Name = "settings/decode-receives-full-words", Run = DecodeReceivesFullWords },
	{ Name = "settings/decode-remaps-semantics", Run = DecodeRemapsSemantics },
	{ Name = "settings/decode-remaps-everywhere", Run = DecodeRemapsEverywhere },
	{ Name = "settings/decode-identity-across-compile-profiles", Run = DecodeIdentityAcrossCompileProfiles },
	{ Name = "settings/decode-result-is-masked", Run = DecodeResultIsMasked },
	{ Name = "settings/decode-updates-op-names", Run = DecodeUpdatesOpNames },
	{ Name = "settings/decode-count-matches-instruction-count", Run = DecodeCountMatchesInstructionCount },
	{ Name = "settings/decode-error-propagates", Run = DecodeErrorPropagates },
	{ Name = "settings/decode-runs-on-compiler-output-too", Run = DecodeRunsOnCompilerOutputToo },
	{ Name = "settings/namecall-claimed", Run = NamecallClaimed },
	{ Name = "settings/namecall-disabled-skips-handler", Run = NamecallDisabledSkipsHandler },
	{ Name = "settings/namecall-falls-back", Run = NamecallFallsBack },
	{ Name = "settings/namecall-handler-receives-self-and-arguments", Run = NamecallHandlerReceivesSelfAndArguments },
	{ Name = "settings/namecall-fixed-results", Run = NamecallFixedResults },
	{ Name = "settings/namecall-fixed-results-padded", Run = NamecallFixedResultsPadded },
	{ Name = "settings/namecall-multret-results", Run = NamecallMultretResults },
	{ Name = "settings/namecall-zero-results", Run = NamecallZeroResults },
	{ Name = "settings/namecall-multret-arguments", Run = NamecallMultretArguments },
	{ Name = "settings/namecall-multret-arguments-summed", Run = NamecallMultretArgumentsSummed },
	{ Name = "settings/namecall-string-method-claimed", Run = NamecallStringMethodClaimed },
	{ Name = "settings/namecall-string-method-fallback", Run = NamecallStringMethodFallback },
	{ Name = "settings/namecall-non-true-is-fallback", Run = NamecallNonTrueIsFallback },
	{ Name = "settings/namecall-no-values-is-fallback", Run = NamecallNoValuesIsFallback },
	{ Name = "settings/namecall-claimed-skips-method-lookup", Run = NamecallClaimedSkipsMethodLookup },
	{ Name = "settings/namecall-repeated-in-loop", Run = NamecallRepeatedInLoop },
	{ Name = "settings/namecall-claimed-followed-by-code", Run = NamecallClaimedFollowedByCode },
	{ Name = "settings/load-accepts-module-table", Run = LoadAcceptsModuleTable },
	{ Name = "settings/load-accepts-module-table-without-config", Run = LoadAcceptsModuleTableWithoutConfig },
	{ Name = "settings/load-module-table-is-not-redeserialized", Run = LoadModuleTableIsNotRedeserialized },
	{ Name = "settings/load-module-table-shared-between-loads", Run = LoadModuleTableSharedBetweenLoads },
	{ Name = "settings/load-module-table-edits-are-honored", Run = LoadModuleTableEditsAreHonored },
	{ Name = "settings/load-accepts-buffer", Run = LoadAcceptsBuffer },
	{ Name = "settings/load-returns-two-values", Run = LoadReturnsTwoValues },
	{ Name = "settings/load-environment-globals", Run = LoadEnvironmentGlobals },
	{ Name = "settings/load-environments-independent", Run = LoadEnvironmentsIndependent },
	{ Name = "settings/close-stops-infinite-loop", Run = CloseStopsInfiniteLoop },
	{ Name = "settings/close-stops-after-many-iterations", Run = CloseStopsAfterManyIterations },
	{ Name = "settings/close-stops-raw-mode", Run = CloseStopsRawMode },
	{ Name = "settings/close-before-call-stops-immediately", Run = CloseBeforeCallStopsImmediately },
	{ Name = "settings/close-stops-nested-functions", Run = CloseStopsNestedFunctions },
	{ Name = "settings/close-affects-every-closure-of-the-load", Run = CloseAffectsEveryClosureOfTheLoad },
	{ Name = "settings/close-is-per-load", Run = CloseIsPerLoad },
	{ Name = "settings/close-is-idempotent", Run = CloseIsIdempotent },
	{ Name = "settings/close-returns-nothing", Run = CloseReturnsNothing },
	{ Name = "settings/close-does-not-raise-on-pending-call", Run = CloseDoesNotRaiseOnPendingCall },
	{ Name = "settings/close-module-loaded-closure", Run = CloseModuleLoadedClosure },
}

const BadValues: Fields = {
	VectorCtor = "text",
	VectorSize = "3",
	UseNativeNamecall = 1,
	NamecallHandler = {},
	Extensions = false,
	CallHooks = "hooks",
	ErrorHandling = "true",
	GeneralizedIteration = 0,
	AllowProxyErrors = "no",
	StaticEnvironment = 5,
	UseImportConstants = {},
	ReuseClosures = "yes",
	DecodeOp = "decode",
}

for _, Entry in FieldMessages do
	table.insert(Tests, NewInvalidFieldTest(Entry[1], Entry[2], BadValues[Entry[1]]))
end

return Tests
