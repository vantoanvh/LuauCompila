--!optimize 2
--!strict

--[[
	GetCoverage tests: callback arguments, nesting depth, hit counting, saturation, and argument validation.

	Design Notes
		Every module comes from a real compiler. Source/Compiler and `Luau.compile(source)` never emit COVERAGE, while the lute 1.0.1
		binding emits it as soon as any options table is passed (its option fields appear to be ignored), so coverage cases use
		`Luau.compile(source, {})`; CompileCoverage fails loudly if lute stops doing that.
		Hit counters live in the deserialized instruction (`Inst.E`), so a module shared by several Load calls accumulates across them.
]]

const Luau = require("@lute/luau")
const Fiu = require("../Fiu")
const Compile = require("../Compiler")
const NewEnvironment = require("../Environment")
const Types = require("../Types")

type Module = typeof(Fiu.Deserialize(""))
type Store = { [unknown]: unknown }
type Hits = { [number]: number }

type Inst = {
	Opcode: number,
	OpName: string,
	E: number,
}

type ProtoView = {
	LineInfoEnabled: boolean,
	InstructionLineInfo: { number },
	LineDefined: number,
	DebugName: string,
	Code: { Inst },
}

type ModuleView = {
	ProtoList: { ProtoView },
	MainProto: ProtoView,
}

type Entry = {
	Name: string,
	LineDefined: number,
	Depth: number,
	Hits: Hits,
	Size: number,
}

const Saturated = 8388607

const SimpleSource = "local X = ...\nX = X + 1\nreturn X"
const LoopSource = "local N = ...\nlocal Sum = 0\nfor I = 1, N do\n\tSum += I\nend\nreturn Sum"
const SameLineSource = "local N = ...\nfor I = 1, N do Sink = I end"
const NestedSource = "local function Outer()\n\tlocal function Inner()\n\t\treturn 1\n\tend\n\treturn Inner()\nend\nreturn Outer()"
const SiblingSource = "local function Left()\n\treturn 1\nend\nlocal function Right()\n\treturn 2\nend\nreturn Left() + Right()"
const CallerSource = "local function F(X)\n\tif X > 0 then\n\t\treturn 1\n\tend\n\treturn 2\nend\nF(1)\nF(1)\nF(-1)"

const function NewEnv(): Store
	return NewEnvironment() :: Store
end

const function View(Target: unknown): ModuleView
	return Target :: ModuleView
end

const function ExpectError(Needle: string, Callback: unknown, ...: unknown)
	const Success, Problem = pcall(Callback :: (...unknown) -> ...unknown, ...)

	assert(not Success, `expected an error containing "{Needle}" but the call succeeded`)
	assert(string.find(tostring(Problem), Needle, 1, true) ~= nil, `expected "{Needle}" in error, got: {tostring(Problem)}`)
end

const function CountCoverage(Target: Module): number
	local Found = 0

	for _, Proto in View(Target).ProtoList do
		for _, Inst in Proto.Code do
			if Inst.OpName == "COVERAGE" then
				Found += 1
			end
		end
	end

	return Found
end

const function CompileCoverage(Source: string): Module
	const Target = Fiu.Deserialize(Luau.compile(Source, {}).bytecode)

	assert(CountCoverage(Target) > 0, "lute's Luau.compile(source, {}) no longer emits COVERAGE")

	return Target
end

const function Collect(Target: Module, ProtoId: number?): { Entry }
	const Entries: { Entry } = {}

	const function Record(Name: string, LineDefined: number, Depth: number, Found: Hits, Size: number)
		table.insert(Entries, { Name = Name, LineDefined = LineDefined, Depth = Depth, Hits = Found, Size = Size })
	end

	Fiu.GetCoverage(Target, ProtoId, Record)

	return Entries
end

const function Ignore(Name: string, LineDefined: number, Depth: number, Found: Hits, Size: number)
end

const function Describe(Found: Hits): string
	const Parts: { string } = {}

	for Line, Count in Found do
		table.insert(Parts, `{Line}={Count}`)
	end

	table.sort(Parts)

	return table.concat(Parts, ",")
end

const function IndexOf(Target: Module, Name: string): number
	for Index, Proto in View(Target).ProtoList do
		if Proto.DebugName == Name then
			return Index
		end
	end

	error(`no proto named {Name}`)
end

const function CoverageAtLine(Proto: ProtoView, Line: number): Inst
	for Index, Inst in Proto.Code do
		if Inst.OpName == "COVERAGE" and Proto.InstructionLineInfo[Index] == Line then
			return Inst
		end
	end

	error(`no COVERAGE on line {Line}`)
end

const function Instantiate(Target: Module): (...unknown) -> ...unknown
	const Entry = Fiu.Load(Target, NewEnv())

	return Entry
end

-- Callback arguments

const function CallbackReceivesArguments()
	const Entries = Collect(CompileCoverage(SimpleSource))

	assert(#Entries == 1, `one proto, one callback, got {#Entries}`)
	assert(Entries[1].Name == "(main)", `main proto name, got {Entries[1].Name}`)
	assert(Entries[1].Depth == 0, "main is depth 0")
	assert(type(Entries[1].Hits) == "table", "hits is a table")
	assert(type(Entries[1].Size) == "number", "size is a number")
	assert(type(Entries[1].LineDefined) == "number", "line defined is a number")
end

const function CallbackHitsStartAtZero()
	assert(Describe(Collect(CompileCoverage(SimpleSource))[1].Hits) == "1=0,2=0,3=0", "untouched COVERAGE instructions report 0 hits")
end

const function CallbackSizeIsMaxLine()
	assert(Collect(CompileCoverage(SimpleSource))[1].Size == 3, "largest line in the module")
end

const function CallbackSizeCountsLinesWithoutCoverage()
	assert(Collect(CompileCoverage(LoopSource))[1].Size == 6, "Size covers every instruction's line, not only COVERAGE lines")
end

const function CallbackLineDefinedForwarded()
	const Target = CompileCoverage(SimpleSource)

	View(Target).MainProto.LineDefined = 17

	assert(Collect(Target)[1].LineDefined == 17, "LineDefined comes from the proto")
end

const function CallbackOnlyCoverageLinesAppear()
	const Found = Collect(CompileCoverage(LoopSource))[1].Hits

	assert(Found[5] == nil, "the `end` line has no COVERAGE instruction")
	assert(Found[4] == 0 and Found[3] == 0, "statement lines do")
end

const function CallbackHitsTableIsFresh()
	const Target = CompileCoverage(SimpleSource)

	assert(Collect(Target)[1].Hits ~= Collect(Target)[1].Hits, "every callback gets a new table")
end

const function CallbackSameLineKeepsMaximum()
	const Target = CompileCoverage(SameLineSource)

	Instantiate(Target)(3)

	assert(Describe(Collect(Target)[1].Hits) == "1=1,2=3", "the for statement ran once, its body three times, both on line 2: the larger count wins")
end

const function CallbackSameLineMaximumByEdit()
	const Target = CompileCoverage(SameLineSource)
	const Main = View(Target).MainProto

	CoverageAtLine(Main, 2).E = 9

	assert(Collect(Target)[1].Hits[2] == 9, "an edited counter above the others is reported")
end

const function CallbackCountsIndependentPerLine()
	const Target = CompileCoverage(LoopSource)

	Instantiate(Target)(3)

	assert(Describe(Collect(Target)[1].Hits) == "1=1,2=1,3=1,4=3,6=1", "each line keeps its own count")
end

const function CallbackReturnsNothing()
	assert(select("#", Fiu.GetCoverage(CompileCoverage(SimpleSource), nil, Ignore)) == 0, "GetCoverage returns no values")
end

const function CallbackIdempotent()
	const Target = CompileCoverage(SimpleSource)

	Instantiate(Target)(1)

	assert(Describe(Collect(Target)[1].Hits) == Describe(Collect(Target)[1].Hits), "reading coverage never resets it")
end

const function CallbackExplicitNilProtoId()
	const Entries = Collect(CompileCoverage(NestedSource), nil)

	assert(#Entries == 3 and Entries[1].Name == "(main)", "an explicit nil starts at the main proto")
end

-- Nesting

const function NestedDepthIncreases()
	const Entries = Collect(CompileCoverage(NestedSource))

	assert(#Entries == 3, `main, Outer, Inner, got {#Entries}`)
	assert(Entries[1].Depth == 0 and Entries[2].Depth == 1 and Entries[3].Depth == 2, "depth grows by one per nesting level")
end

const function NestedOrderIsDepthFirst()
	const Entries = Collect(CompileCoverage(NestedSource))

	assert(Entries[1].Name == "(main)" and Entries[2].Name == "Outer" and Entries[3].Name == "Inner", `callback order was {Entries[1].Name}, {Entries[2].Name}, {Entries[3].Name}`)
end

const function NestedLineDefinedPerProto()
	const Entries = Collect(CompileCoverage(NestedSource))

	assert(Entries[2].LineDefined == 1 and Entries[3].LineDefined == 2, "each proto reports its own LineDefined")
end

const function NestedSizeSharedByAllCallbacks()
	const Entries = Collect(CompileCoverage(NestedSource))

	assert(Entries[1].Size == 7 and Entries[2].Size == 7 and Entries[3].Size == 7, "Size is the maximum line across the whole tree")
end

const function NestedHitsPerProto()
	const Entries = Collect(CompileCoverage(NestedSource))

	assert(Describe(Entries[1].Hits) == "1=0,7=0", "main hits")
	assert(Describe(Entries[2].Hits) == "2=0,5=0", "Outer hits")
	assert(Describe(Entries[3].Hits) == "3=0", "Inner hits")
end

const function NestedHitsAfterRun()
	const Target = CompileCoverage(NestedSource)

	Instantiate(Target)()

	const Entries = Collect(Target)

	assert(Describe(Entries[1].Hits) == "1=1,7=1", "main hits after a run")
	assert(Describe(Entries[2].Hits) == "2=1,5=1", "Outer hits after a run")
	assert(Describe(Entries[3].Hits) == "3=1", "Inner hits after a run")
end

const function SiblingsShareDepth()
	const Entries = Collect(CompileCoverage(SiblingSource))

	assert(#Entries == 3, "main plus two children")
	assert(Entries[2].Depth == 1 and Entries[3].Depth == 1, "siblings sit at the same depth")
	assert(Entries[2].Name == "Left" and Entries[3].Name == "Right", "siblings follow definition order")
end

const function ProtoIdStartsAtGivenProto()
	const Target = CompileCoverage(NestedSource)
	const Entries = Collect(Target, IndexOf(Target, "Outer"))

	assert(#Entries == 2, `Outer and Inner only, got {#Entries}`)
	assert(Entries[1].Name == "Outer" and Entries[1].Depth == 0, "the chosen proto is depth 0")
	assert(Entries[2].Name == "Inner" and Entries[2].Depth == 1, "its children follow")
end

const function ProtoIdLeaf()
	const Target = CompileCoverage(NestedSource)
	const Entries = Collect(Target, IndexOf(Target, "Inner"))

	assert(#Entries == 1 and Entries[1].Name == "Inner" and Entries[1].Depth == 0, "a leaf proto yields exactly one callback")
end

const function ProtoIdKeepsModuleSize()
	const Target = CompileCoverage(NestedSource)

	assert(Collect(Target, IndexOf(Target, "Inner"))[1].Size == 7, "Size is still computed from the main proto's tree")
end

const function ProtoIdMainIndex()
	const Target = CompileCoverage(NestedSource)
	const Entries = Collect(Target, IndexOf(Target, "(main)"))

	assert(#Entries == 3 and Entries[1].Name == "(main)", "passing the main proto's index equals omitting it")
end

const function ProtoIdOutOfRange()
	ExpectError("", Fiu.GetCoverage, CompileCoverage(NestedSource), 99, Ignore)
end

-- Hit counting

const function HitsAfterOneRun()
	const Target = CompileCoverage(SimpleSource)

	Instantiate(Target)(1)

	assert(Describe(Collect(Target)[1].Hits) == "1=1,2=1,3=1", "each COVERAGE ran once")
end

const function HitsAfterRepeatedRuns()
	const Target = CompileCoverage(SimpleSource)
	const Entry = Instantiate(Target)

	for _ = 1, 5 do
		Entry(1)
	end

	assert(Describe(Collect(Target)[1].Hits) == "1=5,2=5,3=5", "five runs, five hits")
end

const function HitsInsideLoopRepeatedRuns()
	const Target = CompileCoverage(LoopSource)
	const Entry = Instantiate(Target)

	Entry(3)
	Entry(2)

	assert(Describe(Collect(Target)[1].Hits) == "1=2,2=2,3=2,4=5,6=2", "counts accumulate across calls")
end

const function HitsZeroIterations()
	const Target = CompileCoverage(LoopSource)

	Instantiate(Target)(0)

	assert(Collect(Target)[1].Hits[4] == 0, "a loop that never runs leaves its body at zero")
	assert(Collect(Target)[1].Hits[6] == 1, "the code after it still counts")
end

const function HitsPerCallee()
	const Target = CompileCoverage(CallerSource)

	Instantiate(Target)()

	const Entries = Collect(Target)

	assert(Entries[1].Name == "(main)" and Describe(Entries[1].Hits) == "1=1,7=1,8=1,9=1", `main ran once, got {Describe(Entries[1].Hits)}`)
	assert(Entries[2].Name == "F" and Describe(Entries[2].Hits) == "2=3,3=2,5=1", `F ran three times, got {Describe(Entries[2].Hits)}`)
end

const function HitsAccumulateAcrossLoads()
	const Target = CompileCoverage(SimpleSource)
	const First = Instantiate(Target)
	const Second = Instantiate(Target)

	First(1)
	First(1)
	Second(1)
	Second(1)

	assert(Describe(Collect(Target)[1].Hits) == "1=4,2=4,3=4", "the counters belong to the module, not to a particular Load")
end

const function HitsUntouchedBeforeExecution()
	const Target = CompileCoverage(LoopSource)

	Instantiate(Target)

	assert(Describe(Collect(Target)[1].Hits) == "1=0,2=0,3=0,4=0,6=0", "loading alone does not count")
end

const function HitsDecodedAsZero()
	const Target = CompileCoverage(SimpleSource)

	for _, Proto in View(Target).ProtoList do
		for _, Inst in Proto.Code do
			if Inst.OpName == "COVERAGE" then
				assert(Inst.E == 0, "the compiler writes COVERAGE with a zero counter")
			end
		end
	end
end

const function HitsDoNotChangeResults()
	const Plain = Fiu.Load(Luau.compile(LoopSource).bytecode, NewEnv())
	const Covered = Instantiate(CompileCoverage(LoopSource))

	assert(Plain(4) == Covered(4) and Covered(4) == 10, "COVERAGE is transparent to the program")
end

const function HitsWithoutErrorHandling()
	const Target = CompileCoverage(LoopSource)
	const Config = Fiu.NewSettings()

	Config.ErrorHandling = false

	Fiu.Load(Target, NewEnv(), Config)(3)

	assert(Describe(Collect(Target)[1].Hits) == "1=1,2=1,3=1,4=3,6=1", "the raw execution path counts too")
end

-- Saturation

const function SaturationStopsAtMax()
	const Target = CompileCoverage(SimpleSource)
	const Counter = CoverageAtLine(View(Target).MainProto, 2)

	Counter.E = Saturated - 1

	const Entry = Instantiate(Target)

	Entry(1)

	assert(Counter.E == Saturated, `one run reaches 2^23-1, got {Counter.E}`)

	Entry(1)
	Entry(1)

	assert(Counter.E == Saturated, "further runs leave the counter saturated")
	assert(Collect(Target)[1].Hits[2] == Saturated, "coverage reports the saturated value")
end

const function SaturationAlreadyAtMax()
	const Target = CompileCoverage(SimpleSource)
	const Counter = CoverageAtLine(View(Target).MainProto, 1)

	Counter.E = Saturated

	Instantiate(Target)(1)

	assert(Counter.E == Saturated, "an already saturated counter stays put")
end

const function SaturationApproach()
	const Target = CompileCoverage(SimpleSource)
	const Main = View(Target).MainProto
	const Near = CoverageAtLine(Main, 2)
	const Other = CoverageAtLine(Main, 3)
	const Entry = Instantiate(Target)

	Near.E = Saturated - 3

	for _ = 1, 10 do
		Entry(1)
	end

	assert(Near.E == Saturated, "ten runs from three below the limit still end at the limit")
	assert(Other.E == 10, "the other counter is unaffected by saturation")
end

const function SaturationValueIsTwoToTheTwentyThirdMinusOne()
	assert(Saturated == 2 ^ 23 - 1, "sanity check on the constant used by these tests")
end

const function SaturationIsPerInstruction()
	const Target = CompileCoverage(LoopSource)
	const Main = View(Target).MainProto
	const Body = CoverageAtLine(Main, 4)

	Body.E = Saturated - 1

	Instantiate(Target)(3)

	assert(Body.E == Saturated, "the loop-body counter saturates on its own")
	assert(CoverageAtLine(Main, 3).E == 1, "the loop-header counter keeps counting normally")
end

const function SaturationSurvivesManyIterations()
	const Target = CompileCoverage(LoopSource)
	const Body = CoverageAtLine(View(Target).MainProto, 4)

	Body.E = Saturated - 2

	Instantiate(Target)(50)

	assert(Body.E == Saturated, "fifty iterations from two below the limit clamp at the limit")
end

-- Argument validation

const function ValidationMissingLineInfo()
	const Target = Fiu.Deserialize(Compile(SimpleSource, { DebugLevel = 0 }))

	assert(View(Target).MainProto.LineInfoEnabled == false, "-g0 output carries no line info")

	ExpectError("proto must have debug enabled", Fiu.GetCoverage, Target, nil, Ignore)
end

const function ValidationMissingLineInfoRunsNoCallback()
	local Calls = 0
	const Target = Fiu.Deserialize(Compile(SimpleSource, { DebugLevel = 0 }))

	const function Count()
		Calls += 1
	end

	pcall((Fiu.GetCoverage :: unknown) :: (...unknown) -> ...unknown, Target, nil, Count)

	assert(Calls == 0, "validation completes before any callback")
end

const function ValidationNestedProtoMissingLineInfo()
	const Target = CompileCoverage(NestedSource)

	View(Target).ProtoList[IndexOf(Target, "Inner")].LineInfoEnabled = false

	ExpectError("proto must have debug enabled", Fiu.GetCoverage, Target, nil, Ignore)
end

const function ValidationNestedFailureRunsNoCallback()
	local Calls = 0
	const Target = CompileCoverage(NestedSource)

	View(Target).ProtoList[IndexOf(Target, "Inner")].LineInfoEnabled = false

	const function Count()
		Calls += 1
	end

	pcall((Fiu.GetCoverage :: unknown) :: (...unknown) -> ...unknown, Target, nil, Count)

	assert(Calls == 0, "the maximum-line pass fails before the first callback")
end

const function ValidationModuleNotTable()
	for _, Bad in { 5, "module", true } do
		ExpectError("Module must be a table", Fiu.GetCoverage, Bad, nil, Ignore)
	end

	ExpectError("Module must be a table", Fiu.GetCoverage, nil, nil, Ignore)
end

const function ValidationCallbackNotFunction()
	const Target = CompileCoverage(SimpleSource)

	for _, Bad in { 5, "callback", true, {} } do
		ExpectError("Callback must be a function", Fiu.GetCoverage, Target, nil, Bad)
	end

	ExpectError("Callback must be a function", Fiu.GetCoverage, Target, nil, nil)
end

const function ValidationProtoIdWrongType()
	const Target = CompileCoverage(SimpleSource)

	for _, Bad in { "1", true, {} } do
		ExpectError("ProtoId must be a number or nil", Fiu.GetCoverage, Target, Bad, Ignore)
	end
end

const function ValidationProtoIdNumberAccepted()
	assert(#Collect(CompileCoverage(SimpleSource), 1) == 1, "numeric ProtoId is accepted")
end

const function ValidationModuleCheckedFirst()
	ExpectError("Module must be a table", Fiu.GetCoverage, "bad", "bad", "bad")
end

const function ValidationProtoIdCheckedBeforeCallback()
	ExpectError("ProtoId must be a number or nil", Fiu.GetCoverage, CompileCoverage(SimpleSource), "bad", "bad")
end

const function ValidationCallbackCheckedBeforeLineInfo()
	const Target = Fiu.Deserialize(Compile(SimpleSource, { DebugLevel = 0 }))

	ExpectError("Callback must be a function", Fiu.GetCoverage, Target, nil, "bad")
end

-- Compiler output

const function CompilerDefaultHasNoCoverage()
	assert(CountCoverage(Fiu.Deserialize(Luau.compile(CallerSource).bytecode)) == 0, "Luau.compile(source) never emits COVERAGE")
end

const function CompilerProfilesHaveNoCoverage()
	for Level = 0, 2 do
		assert(CountCoverage(Fiu.Deserialize(Compile(CallerSource, { OptimizationLevel = Level, DebugLevel = 2 }))) == 0, `Source/Compiler -O{Level} never emits COVERAGE`)
	end
end

const function CompilerOptionsTableEmitsCoverage()
	assert(CountCoverage(Fiu.Deserialize(Luau.compile(CallerSource, {}).bytecode)) == 7, "an options table makes lute emit COVERAGE at every statement start")
end

const function CompilerDefaultModuleReportsEmptyHits()
	const Entries = Collect(Fiu.Deserialize(Luau.compile(CallerSource).bytecode))

	assert(#Entries == 2, `main plus F, got {#Entries}`)

	for _, Found in Entries do
		assert(next(Found.Hits) == nil, "no COVERAGE instructions means no hit lines")
		assert(Found.Size >= 9, "Size still reports the largest source line")
	end
end

const function CompilerCoverageEndToEnd()
	const Target = CompileCoverage(CallerSource)

	Instantiate(Target)()

	const Entries = Collect(Target)

	assert(Entries[1].Name == "(main)" and Describe(Entries[1].Hits) == "1=1,7=1,8=1,9=1", `main coverage was {Describe(Entries[1].Hits)}`)
	assert(Entries[2].Name == "F" and Entries[2].Depth == 1, "F is nested under main")
	assert(Describe(Entries[2].Hits) == "2=3,3=2,5=1", `F coverage was {Describe(Entries[2].Hits)}`)
	assert(Entries[2].Size == 9, "largest line is the last call")
end

const Tests: { Types.Test } = {
	{ Name = "coverage/callback-receives-arguments", Run = CallbackReceivesArguments },
	{ Name = "coverage/callback-hits-start-at-zero", Run = CallbackHitsStartAtZero },
	{ Name = "coverage/callback-size-is-max-line", Run = CallbackSizeIsMaxLine },
	{ Name = "coverage/callback-size-counts-lines-without-coverage", Run = CallbackSizeCountsLinesWithoutCoverage },
	{ Name = "coverage/callback-line-defined-forwarded", Run = CallbackLineDefinedForwarded },
	{ Name = "coverage/callback-only-coverage-lines-appear", Run = CallbackOnlyCoverageLinesAppear },
	{ Name = "coverage/callback-hits-table-is-fresh", Run = CallbackHitsTableIsFresh },
	{ Name = "coverage/callback-same-line-keeps-maximum", Run = CallbackSameLineKeepsMaximum },
	{ Name = "coverage/callback-same-line-maximum-by-edit", Run = CallbackSameLineMaximumByEdit },
	{ Name = "coverage/callback-counts-independent-per-line", Run = CallbackCountsIndependentPerLine },
	{ Name = "coverage/callback-returns-nothing", Run = CallbackReturnsNothing },
	{ Name = "coverage/callback-idempotent", Run = CallbackIdempotent },
	{ Name = "coverage/callback-explicit-nil-proto-id", Run = CallbackExplicitNilProtoId },
	{ Name = "coverage/nested-depth-increases", Run = NestedDepthIncreases },
	{ Name = "coverage/nested-order-is-depth-first", Run = NestedOrderIsDepthFirst },
	{ Name = "coverage/nested-line-defined-per-proto", Run = NestedLineDefinedPerProto },
	{ Name = "coverage/nested-size-shared-by-all-callbacks", Run = NestedSizeSharedByAllCallbacks },
	{ Name = "coverage/nested-hits-per-proto", Run = NestedHitsPerProto },
	{ Name = "coverage/nested-hits-after-run", Run = NestedHitsAfterRun },
	{ Name = "coverage/siblings-share-depth", Run = SiblingsShareDepth },
	{ Name = "coverage/proto-id-starts-at-given-proto", Run = ProtoIdStartsAtGivenProto },
	{ Name = "coverage/proto-id-leaf", Run = ProtoIdLeaf },
	{ Name = "coverage/proto-id-keeps-module-size", Run = ProtoIdKeepsModuleSize },
	{ Name = "coverage/proto-id-main-index", Run = ProtoIdMainIndex },
	{ Name = "coverage/proto-id-out-of-range", Run = ProtoIdOutOfRange },
	{ Name = "coverage/hits-after-one-run", Run = HitsAfterOneRun },
	{ Name = "coverage/hits-after-repeated-runs", Run = HitsAfterRepeatedRuns },
	{ Name = "coverage/hits-inside-loop-repeated-runs", Run = HitsInsideLoopRepeatedRuns },
	{ Name = "coverage/hits-zero-iterations", Run = HitsZeroIterations },
	{ Name = "coverage/hits-per-callee", Run = HitsPerCallee },
	{ Name = "coverage/hits-accumulate-across-loads", Run = HitsAccumulateAcrossLoads },
	{ Name = "coverage/hits-untouched-before-execution", Run = HitsUntouchedBeforeExecution },
	{ Name = "coverage/hits-decoded-as-zero", Run = HitsDecodedAsZero },
	{ Name = "coverage/hits-do-not-change-results", Run = HitsDoNotChangeResults },
	{ Name = "coverage/hits-without-error-handling", Run = HitsWithoutErrorHandling },
	{ Name = "coverage/saturation-stops-at-max", Run = SaturationStopsAtMax },
	{ Name = "coverage/saturation-already-at-max", Run = SaturationAlreadyAtMax },
	{ Name = "coverage/saturation-approach", Run = SaturationApproach },
	{ Name = "coverage/saturation-value-is-two-to-the-twenty-third-minus-one", Run = SaturationValueIsTwoToTheTwentyThirdMinusOne },
	{ Name = "coverage/saturation-is-per-instruction", Run = SaturationIsPerInstruction },
	{ Name = "coverage/saturation-survives-many-iterations", Run = SaturationSurvivesManyIterations },
	{ Name = "coverage/validation-missing-line-info", Run = ValidationMissingLineInfo },
	{ Name = "coverage/validation-missing-line-info-runs-no-callback", Run = ValidationMissingLineInfoRunsNoCallback },
	{ Name = "coverage/validation-nested-proto-missing-line-info", Run = ValidationNestedProtoMissingLineInfo },
	{ Name = "coverage/validation-nested-failure-runs-no-callback", Run = ValidationNestedFailureRunsNoCallback },
	{ Name = "coverage/validation-module-not-table", Run = ValidationModuleNotTable },
	{ Name = "coverage/validation-callback-not-function", Run = ValidationCallbackNotFunction },
	{ Name = "coverage/validation-proto-id-wrong-type", Run = ValidationProtoIdWrongType },
	{ Name = "coverage/validation-proto-id-number-accepted", Run = ValidationProtoIdNumberAccepted },
	{ Name = "coverage/validation-module-checked-first", Run = ValidationModuleCheckedFirst },
	{ Name = "coverage/validation-proto-id-checked-before-callback", Run = ValidationProtoIdCheckedBeforeCallback },
	{ Name = "coverage/validation-callback-checked-before-line-info", Run = ValidationCallbackCheckedBeforeLineInfo },
	{ Name = "coverage/compiler-default-has-no-coverage", Run = CompilerDefaultHasNoCoverage },
	{ Name = "coverage/compiler-profiles-have-no-coverage", Run = CompilerProfilesHaveNoCoverage },
	{ Name = "coverage/compiler-options-table-emits-coverage", Run = CompilerOptionsTableEmitsCoverage },
	{ Name = "coverage/compiler-default-module-reports-empty-hits", Run = CompilerDefaultModuleReportsEmptyHits },
	{ Name = "coverage/compiler-coverage-end-to-end", Run = CompilerCoverageEndToEnd },
}

return Tests
