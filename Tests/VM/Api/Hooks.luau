--!optimize 2
--!strict

--[[
	CallHooks tests: StepHook, InterruptHook, BreakHook, PanicHook, and absent hooks.

	Design Notes
		Every chunk comes from Source/Compiler through Tests/VM/Compiler.
		Breakpoints are placed the way a debugger does: a compiled instruction's opcode is overwritten with BREAK while DebugCode keeps the original.
		Hooks record into plain log tables through factories so each test asserts against its own isolated log.
]]

const Fiu = require("../Fiu")
const CompileProfile = require("../Compiler")
const NewEnvironment = require("../Environment")
const Types = require("../Types")

type Settings = typeof(Fiu.NewSettings())
type CallHooks = typeof(Fiu.NewSettings().CallHooks)
type Store = { [unknown]: unknown }
type Packed = { n: number, [number]: unknown }
type Debugging = { Pc: number, Top: number, Name: string }
type Registers = { unknown }
type Hook = (Registers, Debugging, unknown, unknown, unknown) -> ()
type BreakHook = (Registers, Debugging, unknown, unknown, unknown) -> (unknown, ...unknown)
type PanicHook = (unknown, Registers, Debugging, unknown, unknown, unknown) -> ()
type ProtoView = { DebugName: string, InstructionLineInfo: { number }, Code: { { Opcode: number, OpName: string } }, CodeSize: number }
type LoadedModule = typeof(Fiu.Deserialize(""))
type ModuleView = { MainProto: ProtoView }

type Log = {
	Calls: number,
	Names: { string },
	Pcs: { number },
	Tops: { number },
	Protos: { string },
}

type Shapes = {
	Stack: Registers?,
	Debugging: Debugging?,
	Proto: unknown,
	Module: unknown,
	Upvals: unknown,
}

type PanicLog = {
	Calls: number,
	Messages: { unknown },
	Names: { string },
	Pcs: { number },
	Lines: { number },
	Shapes: Shapes,
}

-- local A = ...; return A + 6 compiles to PREPVARARGS, GETVARARGS, ADDK, RETURN
const ArithmeticSource = "local A = ...\nreturn A + 6"
const ArithmeticSteps = 4
const BreakOpcode = 1

const function NewEnv(): Store
	return NewEnvironment() :: Store
end

const function Compile(Source: string): string
	return CompileProfile(Source)
end

const function NewLog(): Log
	return { Calls = 0, Names = {}, Pcs = {}, Tops = {}, Protos = {} }
end

const function NewPanicLog(): PanicLog
	return { Calls = 0, Messages = {}, Names = {}, Pcs = {}, Lines = {}, Shapes = {} }
end

const function NewRecorder(Log: Log): Hook
	const function Record(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown)
		Log.Calls += 1

		table.insert(Log.Names, Debugging.Name)
		table.insert(Log.Pcs, Debugging.Pc)
		table.insert(Log.Tops, Debugging.Top)
		table.insert(Log.Protos, (Proto :: ProtoView).DebugName)
	end

	return Record
end

const function NewShapeRecorder(Shapes: Shapes): Hook
	const function Record(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown)
		Shapes.Stack = Stack
		Shapes.Debugging = { Pc = Debugging.Pc, Top = Debugging.Top, Name = Debugging.Name }
		Shapes.Proto = Proto
		Shapes.Module = Module
		Shapes.Upvals = Upvals
	end

	return Record
end

const function NewBreakHook(Log: Log, Verdict: unknown, Extra: { unknown }): BreakHook
	const function Break(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown): (unknown, ...unknown)
		Log.Calls += 1

		table.insert(Log.Names, Debugging.Name)
		table.insert(Log.Pcs, Debugging.Pc)
		table.insert(Log.Tops, Debugging.Top)
		table.insert(Log.Protos, (Proto :: ProtoView).DebugName)

		return Verdict, table.unpack(Extra)
	end

	return Break
end

const function NewPanicRecorder(Log: PanicLog): PanicHook
	const function Panic(Message: unknown, Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown)
		Log.Calls += 1
		Log.Shapes.Stack = Stack
		Log.Shapes.Debugging = Debugging
		Log.Shapes.Proto = Proto
		Log.Shapes.Module = Module
		Log.Shapes.Upvals = Upvals

		table.insert(Log.Messages, Message)
		table.insert(Log.Names, Debugging.Name)
		table.insert(Log.Pcs, Debugging.Pc)
		table.insert(Log.Lines, (Proto :: ProtoView).InstructionLineInfo[Debugging.Pc])
	end

	return Panic
end

const function NewConfig(Hooks: CallHooks): Settings
	const Config = Fiu.NewSettings()

	Config.CallHooks = Hooks

	return Config
end

const function Start(Bytecode: string, Hooks: CallHooks): (((...unknown) -> ...unknown), () -> ())
	return Fiu.Load(Bytecode, NewEnv(), NewConfig(Hooks))
end

const function ExpectNames(Label: string, Actual: { string }, Expected: { string })
	assert(table.concat(Actual, ",") == table.concat(Expected, ","), `{Label}: expected [{table.concat(Expected, ",")}] but got [{table.concat(Actual, ",")}]`)
end

const function ExpectNumbers(Label: string, Actual: { number }, Expected: { number })
	assert(table.concat(Actual, ",") == table.concat(Expected, ","), `{Label}: expected [{table.concat(Expected, ",")}] but got [{table.concat(Actual, ",")}]`)
end

const function CountName(Names: { string }, Name: string): number
	local Found = 0

	for _, Candidate in Names do
		if Candidate == Name then
			Found += 1
		end
	end

	return Found
end

const function InstructionNames(Bytecode: string): { string }
	const Names: { string } = {}

	for _, Inst in ((Fiu.Deserialize(Bytecode) :: unknown) :: ModuleView).MainProto.Code do
		if Inst.Opcode >= 0 then
			table.insert(Names, Inst.OpName)
		end
	end

	return Names
end

const function InstructionPcs(Bytecode: string): { number }
	const Pcs: { number } = {}

	for Index, Inst in ((Fiu.Deserialize(Bytecode) :: unknown) :: ModuleView).MainProto.Code do
		if Inst.Opcode >= 0 then
			table.insert(Pcs, Index)
		end
	end

	return Pcs
end

const function FindPc(Module: unknown, Name: string): number
	for Index, Inst in (Module :: ModuleView).MainProto.Code do
		if Inst.OpName == Name then
			return Index
		end
	end

	error(`no {Name} instruction`)
end

const function Breakpoint(Module: unknown, Pc: number)
	const Proto = (Module :: { MainProto: unknown }).MainProto :: { Code: { { Opcode: number } } }

	Proto.Code[Pc].Opcode = BreakOpcode
end

const function JumpXSource(): string
	const Lines = { "local T, Flag = ...", "while Flag do" }

	for _ = 1, 12000 do
		table.insert(Lines, "T.A = 1")
	end

	table.insert(Lines, "Flag = nil")
	table.insert(Lines, "end")

	return table.concat(Lines, "\n")
end

const function CountingHost(State: { Calls: number }): () -> ()
	const function Host()
		State.Calls += 1
	end

	return Host
end

const function ThreeValues(): (number, number, number)
	return 10, 20, 30
end

const NamecallSource = "local T = ...\nreturn T:Add(1, 2)"

const function NewNamecallConfig(Hooks: CallHooks, Claim: boolean): Settings
	const Config = NewConfig(Hooks)

	const function Handle(Name: string, ...: unknown): (boolean, ...unknown)
		if Claim then
			return true, 3
		end

		return false
	end

	Config.UseNativeNamecall = true
	Config.NamecallHandler = Handle

	return Config
end

const function Add(Self: unknown, Left: number, Right: number): number
	return Left + Right
end

const function PatchedModule(Config: Settings): LoadedModule
	const Module = Fiu.Deserialize(Compile(ArithmeticSource), Config)

	Breakpoint(Module, FindPc(Module, "ADDK"))

	return Module
end

const function RunPatched(Module: LoadedModule, Config: Settings): ...unknown
	return Fiu.Load(Module, NewEnv(), Config)(5)
end

-- StepHook

const function StepCountsInstructions()
	const Log = NewLog()
	const Entry = Start(Compile(ArithmeticSource), { StepHook = NewRecorder(Log) })

	assert(Entry(5) == 11, "program still computes 5 + 6")
	assert(Log.Calls == #InstructionNames(Compile(ArithmeticSource)), `one step per instruction, got {Log.Calls}`)
end

const function StepArithmeticConstantMatchesCompiler()
	assert(#InstructionNames(Compile(ArithmeticSource)) == ArithmeticSteps, "ArithmeticSteps documents the compiled instruction count")
end

const function StepReportsPcSequence()
	const Log = NewLog()

	Start(Compile(ArithmeticSource), { StepHook = NewRecorder(Log) })(5)

	ExpectNumbers("Pc sequence", Log.Pcs, InstructionPcs(Compile(ArithmeticSource)))
end

const function StepReportsOpcodeNames()
	const Log = NewLog()

	Start(Compile(ArithmeticSource), { StepHook = NewRecorder(Log) })(5)

	ExpectNames("opcode names", Log.Names, InstructionNames(Compile(ArithmeticSource)))
	assert(Log.Names[1] == "PREPVARARGS" and Log.Names[#Log.Names] == "RETURN", "main chunks start with PREPVARARGS and end with RETURN")
end

const function StepSkipsAuxWords()
	const Bytecode = Compile("return {}")
	const Log = NewLog()
	const Module = (Fiu.Deserialize(Bytecode) :: unknown) :: ModuleView
	local AuxWords = 0

	for _, Inst in Module.MainProto.Code do
		if Inst.Opcode == -1 then
			AuxWords += 1
		end
	end

	Start(Bytecode, { StepHook = NewRecorder(Log) })()

	assert(AuxWords >= 1, "NEWTABLE carries an AUX word")
	ExpectNumbers("Pc skips the AUX word", Log.Pcs, InstructionPcs(Bytecode))
end

const function StepReceivesAllArguments()
	const Shapes: Shapes = {}

	Start(Compile(ArithmeticSource), { StepHook = NewShapeRecorder(Shapes) })(5)

	assert(type(Shapes.Stack) == "table", "Stack is a table")
	assert(type(Shapes.Debugging) == "table", "Debugging is a table")
	assert(type(Shapes.Proto) == "table", "Proto is a table")
	assert(type(Shapes.Module) == "table", "Module is a table")
	assert(type(Shapes.Upvals) == "table", "Upvals is a table")
end

const function StepDebuggingFieldsAreSane()
	const Shapes: Shapes = {}

	Start(Compile(ArithmeticSource), { StepHook = NewShapeRecorder(Shapes) })(5)

	const Debugging = Shapes.Debugging :: Debugging

	assert(type(Debugging.Pc) == "number" and Debugging.Pc >= 1, "Pc is a one-based number")
	assert(type(Debugging.Top) == "number", "Top is a number")
	assert(type(Debugging.Name) == "string" and Debugging.Name == "RETURN", `last step is RETURN, got {Debugging.Name}`)
end

const function StepProtoAndModuleAreConsistent()
	const Shapes: Shapes = {}

	Start(Compile(ArithmeticSource), { StepHook = NewShapeRecorder(Shapes) })(5)

	const Module = Shapes.Module :: ModuleView

	assert(Shapes.Proto == Module.MainProto, "Proto is the module's main proto")
	assert((Shapes.Proto :: ProtoView).DebugName == "(main)", "main proto is named (main)")
end

const function StepUpvalsEmptyForMain()
	const Shapes: Shapes = {}

	Start(Compile(ArithmeticSource), { StepHook = NewShapeRecorder(Shapes) })(5)

	assert(next(Shapes.Upvals :: Store) == nil, "the main closure has no upvalues")
end

const function StepUpvalsHoldCaptures()
	const Config = Fiu.NewSettings()
	local Captured: unknown = nil
	local Count = 0

	const function Step(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown)
		if (Proto :: ProtoView).DebugName == "Reader" then
			const Upvalue = (Upvals :: { { Store: Store, Index: unknown } })[1]

			Count = #(Upvals :: { unknown })
			Captured = Upvalue.Store[Upvalue.Index]
		end
	end

	Config.CallHooks = { StepHook = Step }

	Fiu.Load(Compile("local X = ...\nlocal function Reader()\n\treturn X\nend\nreturn Reader()"), NewEnv(), Config)(5)

	assert(Count == 1, `Reader captures one upvalue, got {Count}`)
	assert(Captured == 5, "the upvalue holds the captured value")
end

const function StepSeesStackBeforeExecution()
	const Config = Fiu.NewSettings()
	const First: { unknown } = {}
	const Last: { unknown } = {}
	local Seen = 0

	const function Step(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown)
		Seen += 1

		if Seen == 1 then
			for Index = 0, 7 do
				First[Index + 1] = Stack[Index]
			end
		end

		if Debugging.Name == "RETURN" then
			for Index = 0, 7 do
				Last[Index + 1] = Stack[Index]
			end
		end
	end

	Config.CallHooks = { StepHook = Step }

	assert(Fiu.Load(Compile(ArithmeticSource), NewEnv(), Config)(5) == 11, "result")

	local Holds11 = false

	for Index = 1, 8 do
		assert(First[Index] == nil, "before the first instruction every register is empty")

		Holds11 = Holds11 or Last[Index] == 11
	end

	assert(Holds11, "RETURN sees the sum in a register")
end

const function StepTopStartsAtMinusOne()
	const Log = NewLog()

	Start(Compile(ArithmeticSource), { StepHook = NewRecorder(Log) })(5)

	assert(Log.Tops[1] == -1, `Top starts at -1, got {Log.Tops[1]}`)
end

const function StepTopTracksOpenResults()
	const Log = NewLog()
	const Result = table.pack(Start(Compile("local F = ...\nreturn F()"), { StepHook = NewRecorder(Log) })(ThreeValues))

	assert(Result.n == 3 and Result[1] == 10 and Result[3] == 30, "open results flow through to RETURN")
	assert(Log.Tops[1] == -1, "Top starts unset")
	assert(Log.Tops[#Log.Tops] >= 2, `Top after a three-result open CALL is set, got {Log.Tops[#Log.Tops]}`)
end

const function StepCountsLoopIterations()
	const Log = NewLog()

	Start(Compile("for I = 1, 3 do\nend"), { StepHook = NewRecorder(Log) })()

	assert(CountName(Log.Names, "FORNPREP") == 1, "one FORNPREP")
	assert(CountName(Log.Names, "FORNLOOP") == 3, `one FORNLOOP per iteration, got {CountName(Log.Names, "FORNLOOP")}`)
end

const function StepCountsMatchInstructionsAcrossProfiles()
	for Optimization = 0, 2 do
		for Debug = 0, 2 do
			const Bytecode = CompileProfile(ArithmeticSource, { OptimizationLevel = Optimization, DebugLevel = Debug })
			const Log = NewLog()

			assert(Start(Bytecode, { StepHook = NewRecorder(Log) })(5) == 11, `-O{Optimization} -g{Debug} result`)
			assert(Log.Calls == #InstructionNames(Bytecode), `-O{Optimization} -g{Debug}: {Log.Calls} steps for {#InstructionNames(Bytecode)} instructions`)
		end
	end
end

const function StepSeesNestedFunctions()
	const Log = NewLog()

	Start(Compile("local function Inner()\n\treturn 1\nend\nreturn Inner()"), { StepHook = NewRecorder(Log) })()

	assert(table.find(Log.Protos, "Inner") ~= nil and table.find(Log.Protos, "(main)") ~= nil, "steps are reported for both the caller and the callee")
end

const function StepWorksWithoutErrorHandling()
	const Log = NewLog()
	const Config = NewConfig({ StepHook = NewRecorder(Log) })

	Config.ErrorHandling = false

	assert(Fiu.Load(Compile(ArithmeticSource), NewEnv(), Config)(5) == 11, "result")
	assert(Log.Calls == ArithmeticSteps, "the raw execution path honors the hook too")
end

const function StepInsideNativeNamecallClaimed()
	const Log = NewLog()
	const Config = NewNamecallConfig({ StepHook = NewRecorder(Log) }, true)

	assert(Fiu.Load(Compile(NamecallSource), NewEnv(), Config)({}) == 3, "claimed result")
	assert(Log.Calls == #InstructionNames(Compile(NamecallSource)), `every instruction, the CALL included, steps once; got {Log.Calls}`)
end

const function StepInsideNativeNamecallDeclined()
	const Log = NewLog()
	const Config = NewNamecallConfig({ StepHook = NewRecorder(Log) }, false)

	assert(Fiu.Load(Compile(NamecallSource), NewEnv(), Config)({ Add = Add }) == 3, "fallback result")
	assert(Log.Calls == #InstructionNames(Compile(NamecallSource)), `a declined native call must still step the CALL once, got {Log.Calls}`)
end

-- InterruptHook

const function InterruptFiresOnCallAndReturn()
	const Log = NewLog()
	const State = { Calls = 0 }

	Start(Compile("local F = ...\nF()"), { InterruptHook = NewRecorder(Log) })(CountingHost(State))

	ExpectNames("interrupt names", Log.Names, { "CALL", "RETURN" })
	assert(State.Calls == 1, "the host function ran once")
end

const function InterruptFiresBeforeCallee()
	const Order: { string } = {}
	const Config = Fiu.NewSettings()

	const function Interrupt(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown)
		table.insert(Order, Debugging.Name)
	end

	const function Host()
		table.insert(Order, "host")
	end

	Config.CallHooks = { InterruptHook = Interrupt }

	Fiu.Load(Compile("local F = ...\nF()"), NewEnv(), Config)(Host)

	ExpectNames("ordering", Order, { "CALL", "host", "RETURN" })
end

const function InterruptReturnOnly()
	const Log = NewLog()

	Start(Compile(ArithmeticSource), { InterruptHook = NewRecorder(Log) })(5)

	ExpectNames("pure arithmetic only interrupts at RETURN", Log.Names, { "RETURN" })
end

const function InterruptFornloop()
	const Log = NewLog()

	Start(Compile("for I = 1, 3 do\nend"), { InterruptHook = NewRecorder(Log) })()

	ExpectNames("FORNLOOP per iteration", Log.Names, { "FORNLOOP", "FORNLOOP", "FORNLOOP", "RETURN" })
end

const function InterruptFornloopWithBody()
	const Log = NewLog()

	Start(Compile("local Sum = 0\nfor I = 1, 5 do\n\tSum += I\nend\nreturn Sum"), { InterruptHook = NewRecorder(Log) })()

	assert(CountName(Log.Names, "FORNLOOP") == 5, `five iterations produce five FORNLOOP interrupts, got {CountName(Log.Names, "FORNLOOP")}`)
end

const function InterruptForgloopNext()
	const Log = NewLog()

	Start(Compile("local T = { 10, 20 }\nfor _ in next, T do\nend\nreturn 1"), { InterruptHook = NewRecorder(Log) })()

	ExpectNames("FORGLOOP for next iteration", Log.Names, { "FORGLOOP", "FORGLOOP", "FORGLOOP", "RETURN" })
end

const function InterruptForgloopGeneralized()
	const Log = NewLog()

	Start(Compile("local T = { 10, 20 }\nfor _ in T do\nend\nreturn 1"), { InterruptHook = NewRecorder(Log) })()

	ExpectNames("FORGLOOP for generalized iteration", Log.Names, { "FORGLOOP", "FORGLOOP", "FORGLOOP", "RETURN" })
end

const function InterruptJumpBack()
	const Log = NewLog()

	Start(Compile("local N = ...\nwhile N < 3 do\n\tN += 1\nend"), { InterruptHook = NewRecorder(Log) })(0)

	ExpectNames("JUMPBACK per back edge", Log.Names, { "JUMPBACK", "JUMPBACK", "JUMPBACK", "RETURN" })
end

const function InterruptJumpBackPc()
	const Log = NewLog()
	const Bytecode = Compile("local N = ...\nwhile N < 3 do\n\tN += 1\nend")
	const Expected = FindPc(Fiu.Deserialize(Bytecode), "JUMPBACK")

	Start(Bytecode, { InterruptHook = NewRecorder(Log) })(0)

	for Index, Name in Log.Names do
		if Name == "JUMPBACK" then
			assert(Log.Pcs[Index] == Expected, "the interrupt reports the JUMPBACK instruction's Pc")
		end
	end
end

const function InterruptJumpX()
	const Steps = NewLog()
	const Interrupts = NewLog()
	const Bytecode = Compile(JumpXSource())

	assert(table.find(InstructionNames(Bytecode), "JUMPX") ~= nil, "a loop body of 36000 words forces the compiler to emit JUMPX")

	Start(Bytecode, { StepHook = NewRecorder(Steps), InterruptHook = NewRecorder(Interrupts) })({}, true)

	assert(CountName(Steps.Names, "JUMPX") >= 1, "JUMPX executed")
	assert(CountName(Interrupts.Names, "JUMPX") == CountName(Steps.Names, "JUMPX"), "every executed JUMPX interrupts")
end

const function InterruptJumpXWithBackEdge()
	const Interrupts = NewLog()

	Start(Compile(JumpXSource()), { InterruptHook = NewRecorder(Interrupts) })({}, true)

	assert(CountName(Interrupts.Names, "JUMPBACK") == 1, "the loop's back edge still interrupts once")
end

const function InterruptMatchesStepsPerConstruct()
	const Steps = NewLog()
	const Interrupts = NewLog()
	const Source = "local F, T = ...\nfor I = 1, 2 do\n\tF()\nend\nfor _ in next, T do\nend\nlocal N = 0\nwhile N < 2 do\n\tN += 1\nend\nreturn 1"
	const State = { Calls = 0 }
	local Expected = 0

	Start(Compile(Source), { StepHook = NewRecorder(Steps), InterruptHook = NewRecorder(Interrupts) })(CountingHost(State), { 1, 2 })

	for _, Name in { "CALL", "RETURN", "JUMPBACK", "FORNLOOP", "FORGLOOP" } do
		assert(CountName(Steps.Names, Name) >= 1, `{Name} executed`)
		assert(CountName(Interrupts.Names, Name) == CountName(Steps.Names, Name), `{Name} interrupts once per execution`)

		Expected += CountName(Steps.Names, Name)
	end

	assert(#Interrupts.Names == Expected, "no other opcode interrupts")
end

const function InterruptPlainJumpDoesNot()
	const Steps = NewLog()
	const Interrupts = NewLog()

	Start(Compile("local X = ...\nif X then\n\tSink = 1\nelse\n\tSink = 2\nend\nSink = Sink + 1"), { StepHook = NewRecorder(Steps), InterruptHook = NewRecorder(Interrupts) })(true)

	assert(CountName(Steps.Names, "JUMP") >= 1, "a forward JUMP executed")
	assert(CountName(Interrupts.Names, "JUMP") == 0, "forward jumps are not interrupt points")
end

const function InterruptPerCall()
	const Log = NewLog()
	const State = { Calls = 0 }

	Start(Compile("local F = ...\nF()\nF()\nF()"), { InterruptHook = NewRecorder(Log) })(CountingHost(State))

	ExpectNames("three calls", Log.Names, { "CALL", "CALL", "CALL", "RETURN" })
	assert(State.Calls == 3, "host ran three times")
end

const function InterruptNestedFunctions()
	const Log = NewLog()

	Start(Compile("local function Inner()\n\treturn 1\nend\nreturn Inner()"), { InterruptHook = NewRecorder(Log) })()

	ExpectNames("interrupt order", Log.Names, { "CALL", "RETURN", "RETURN" })
	ExpectNames("interrupting protos", Log.Protos, { "(main)", "Inner", "(main)" })
end

const function InterruptCanCloseTheLoad()
	const Config = Fiu.NewSettings()
	const State: { Count: number, Closer: (() -> ())? } = { Count = 0, Closer = nil }

	const function Interrupt(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown)
		State.Count += 1

		if State.Count == 5 then
			(State.Closer :: () -> ())()
		end
	end

	Config.CallHooks = { InterruptHook = Interrupt }

	const Entry, Close = Fiu.Load(Compile("while true do\nend"), NewEnv(), Config)

	State.Closer = Close

	const Result = table.pack(Entry())

	assert(State.Count == 5, `the loop is cut after exactly five interrupts, got {State.Count}`)
	assert(Result.n == 0, "an interrupted loop returns nothing")
end

const function InterruptErrorSurfaces()
	const Config = Fiu.NewSettings()

	const function Interrupt(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown)
		if Debugging.Pc >= 1 then
			error("interrupted by host", 0)
		end
	end

	Config.CallHooks = { InterruptHook = Interrupt }

	const Success, Message = pcall(Fiu.Load(Compile(ArithmeticSource), NewEnv(), Config), 5)

	assert(not Success, "an erroring hook aborts the call")
	assert(string.find(tostring(Message), "interrupted by host", 1, true) ~= nil, "the hook's message is kept")
	assert(string.find(tostring(Message), "Opcode: RETURN", 1, true) ~= nil, "the wrapper attributes it to the interrupted instruction")
end

const function InterruptInsideNativeNamecallClaimed()
	const Log = NewLog()
	const Config = NewNamecallConfig({ InterruptHook = NewRecorder(Log) }, true)

	Fiu.Load(Compile(NamecallSource), NewEnv(), Config)({})

	assert(Log.Calls == 2, `one interrupt for the claimed call plus RETURN, got {Log.Calls}`)
end

const function InterruptInsideNativeNamecallDeclined()
	const Log = NewLog()
	const Config = NewNamecallConfig({ InterruptHook = NewRecorder(Log) }, false)

	Fiu.Load(Compile(NamecallSource), NewEnv(), Config)({ Add = Add })

	assert(Log.Calls == 2, `a declined call interrupts once for the CALL plus RETURN, got {Log.Calls}`)
end

-- BreakHook (breakpoints patched onto compiled instructions, as a debugger does)

const function BreakHaltsWithValues()
	const Log = NewLog()
	const Config = NewConfig({ BreakHook = NewBreakHook(Log, true, { 11, 22 }) })
	const Result = table.pack(RunPatched(PatchedModule(Config), Config))

	assert(Result.n == 2 and Result[1] == 11 and Result[2] == 22, `hook values become the results, got {Result.n} values`)
	assert(Log.Calls == 1, "hook ran once")
end

const function BreakHaltsWithNoValues()
	const Log = NewLog()
	const Config = NewConfig({ BreakHook = NewBreakHook(Log, true, {}) })

	assert(table.pack(RunPatched(PatchedModule(Config), Config)).n == 0, "returning only true halts with no results")
end

const function BreakTruthyVerdictHalts()
	const Log = NewLog()
	const Config = NewConfig({ BreakHook = NewBreakHook(Log, "yes", { "value" }) })
	const Result = table.pack(RunPatched(PatchedModule(Config), Config))

	assert(Result.n == 1 and Result[1] == "value", "any truthy first value halts")
end

const function BreakReceivesState()
	const Shapes: Shapes = {}
	const Config = Fiu.NewSettings()

	const function Break(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown): (unknown, ...unknown)
		Shapes.Stack = Stack
		Shapes.Debugging = { Pc = Debugging.Pc, Top = Debugging.Top, Name = Debugging.Name }
		Shapes.Proto = Proto
		Shapes.Module = Module
		Shapes.Upvals = Upvals

		return true
	end

	Config.CallHooks = { BreakHook = Break }

	const Module = PatchedModule(Config)

	RunPatched(Module, Config)

	const Debugging = Shapes.Debugging :: Debugging
	local HoldsArgument = false

	for Index = 0, 7 do
		HoldsArgument = HoldsArgument or (Shapes.Stack :: Registers)[Index] == 5
	end

	assert(Debugging.Name == "ADDK", `Name is the patched instruction's original name, got {Debugging.Name}`)
	assert(Debugging.Pc == FindPc(Module, "ADDK"), `Pc is the breakpoint, got {Debugging.Pc}`)
	assert(HoldsArgument, "registers written before the break are visible")
	assert((Shapes.Proto :: ProtoView).DebugName == "(main)", "proto is passed")
	assert((Shapes.Module :: ModuleView).MainProto == Shapes.Proto, "module is passed")
	assert(type(Shapes.Upvals) == "table", "upvalues are passed")
end

const function BreakFalseContinuesPatchedInstruction()
	const Log = NewLog()
	const Config = NewConfig({ BreakHook = NewBreakHook(Log, false, {}) })
	const Module = PatchedModule(Config)

	assert(RunPatched(Module, Config) == 11, "the original ADDK runs after the hook declines")
	assert(Log.Calls == 1, "hook ran exactly once")
	ExpectNumbers("breakpoint location", Log.Pcs, { FindPc(Module, "ADDK") })
end

const function BreakNilContinues()
	const Log = NewLog()
	const Config = NewConfig({ BreakHook = NewBreakHook(Log, nil, {}) })

	assert(RunPatched(PatchedModule(Config), Config) == 11, "a nil verdict behaves like false")
end

const function BreakAbsentHookRunsOriginal()
	const Config = Fiu.NewSettings()

	assert(RunPatched(PatchedModule(Config), Config) == 11, "without a BreakHook the patched instruction executes normally")
end

const function BreakEveryInstruction()
	const Log = NewLog()
	const Config = NewConfig({ BreakHook = NewBreakHook(Log, false, {}) })
	const Module = Fiu.Deserialize(Compile(ArithmeticSource), Config)
	const Pcs = InstructionPcs(Compile(ArithmeticSource))

	for _, Pc in Pcs do
		Breakpoint(Module, Pc)
	end

	assert(RunPatched(Module, Config) == 11, "breakpoints on every instruction leave the result unchanged")
	assert(Log.Calls == #Pcs, `hook ran for each instruction, got {Log.Calls}`)
	ExpectNumbers("breakpoint order", Log.Pcs, Pcs)
end

const function BreakKeepsOriginalOpName()
	const Log = NewLog()
	const Config = NewConfig({ BreakHook = NewBreakHook(Log, false, {}) })

	RunPatched(PatchedModule(Config), Config)

	ExpectNames("Debugging.Name is the patched instruction's original name", Log.Names, { "ADDK" })
end

const function BreakHookSeesMidProgramState()
	const Config = Fiu.NewSettings()
	local Operand: unknown = nil

	const function Break(Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown): (unknown, ...unknown)
		for Index = 0, 7 do
			if Stack[Index] == 5 then
				Operand = 5
			end

			assert(Stack[Index] ~= 11, "the result has not been computed yet")
		end

		return false
	end

	Config.CallHooks = { BreakHook = Break }

	assert(RunPatched(PatchedModule(Config), Config) == 11, "result")
	assert(Operand == 5, "the hook sees the operand before ADDK runs")
end

const function BreakOnCallInstruction()
	const Log = NewLog()
	const Config = NewConfig({ BreakHook = NewBreakHook(Log, false, {}) })
	const State = { Calls = 0 }
	const Module = Fiu.Deserialize(Compile("local F = ...\nF()\nreturn 7"), Config)

	Breakpoint(Module, FindPc(Module, "CALL"))

	assert(Fiu.Load(Module, NewEnv(), Config)(CountingHost(State)) == 7, "program result")
	assert(State.Calls == 1, "the call still happens after the hook declines")
	assert(Log.Calls == 1, "hook ran once")
end

const function BreakHaltBeforeCallSkipsIt()
	const Log = NewLog()
	const Config = NewConfig({ BreakHook = NewBreakHook(Log, true, { "stopped" }) })
	const State = { Calls = 0 }
	const Module = Fiu.Deserialize(Compile("local F = ...\nF()\nreturn 7"), Config)

	Breakpoint(Module, FindPc(Module, "CALL"))

	assert(Fiu.Load(Module, NewEnv(), Config)(CountingHost(State)) == "stopped", "hook values are returned")
	assert(State.Calls == 0, "halting at the breakpoint prevents the call")
end


-- PanicHook

const PanicSource = "local A = 1\nlocal B = 2\nerror('boom', 0)"

const function PanicReceivesRawMessage()
	const Log = NewPanicLog()
	const Entry = Start(Compile(PanicSource), { PanicHook = NewPanicRecorder(Log) })
	const Success, Message = pcall(Entry)

	assert(not Success, "the chunk errors")
	assert(Log.Calls == 1, `hook ran once, got {Log.Calls}`)
	assert(Log.Messages[1] == "boom", `raw message expected, got {tostring(Log.Messages[1])}`)
	assert(string.match(tostring(Message), ": boom$") ~= nil, "the wrapper error carries the same message")
end

const function PanicMessageForwardedAsWrapper()
	const Log = NewPanicLog()
	const Success, Message = pcall(Start(Compile(PanicSource), { PanicHook = NewPanicRecorder(Log) }))

	assert(not Success, "the chunk errors")
	assert(string.find(tostring(Message), "Fiu VM Error { Name: (main) Line: 3 ", 1, true) == 1, `wrapper expected, got {tostring(Message)}`)
end

const function PanicReceivesDebugging()
	const Log = NewPanicLog()

	pcall(Start(Compile(PanicSource), { PanicHook = NewPanicRecorder(Log) }))

	assert(Log.Names[1] == "CALL", `failing opcode is CALL, got {Log.Names[1]}`)
	assert(type(Log.Pcs[1]) == "number" and Log.Pcs[1] > 1, "Pc points past PREPVARARGS")
end

const function PanicDebuggingPcMatchesWrapper()
	const Log = NewPanicLog()
	const Success, Message = pcall(Start(Compile(PanicSource), { PanicHook = NewPanicRecorder(Log) }))
	const Reported = tonumber(string.match(tostring(Message), "PC: (%d+)"))

	assert(not Success, "the chunk errors")
	assert(Reported == Log.Pcs[1], `wrapper PC {Reported} equals hook PC {Log.Pcs[1]}`)
end

const function PanicLineFromDebugging()
	const Log = NewPanicLog()

	pcall(Start(Compile(PanicSource), { PanicHook = NewPanicRecorder(Log) }))

	assert(Log.Lines[1] == 3, `the failing instruction is on source line 3, got {tostring(Log.Lines[1])}`)
end

const function PanicReceivesStackProtoModuleUpvals()
	const Log = NewPanicLog()

	pcall(Start(Compile(PanicSource), { PanicHook = NewPanicRecorder(Log) }))

	assert(type(Log.Shapes.Stack) == "table", "Stack table")
	assert(type(Log.Shapes.Debugging) == "table", "Debugging table")
	assert((Log.Shapes.Proto :: ProtoView).DebugName == "(main)", "Proto is the failing function's proto")
	assert((Log.Shapes.Module :: ModuleView).MainProto == Log.Shapes.Proto, "Module is passed")
	assert(type(Log.Shapes.Upvals) == "table", "Upvals table")
end

const function PanicNotCalledOnSuccess()
	const Log = NewPanicLog()

	Start(Compile("return 1"), { PanicHook = NewPanicRecorder(Log) })()

	assert(Log.Calls == 0, "no panic without an error")
end

const function PanicTableMessageIsRaw()
	const Log = NewPanicLog()
	const Payload = { Code = 3 }
	const Success, Message = pcall(Start(Compile("local Payload = ...\nerror(Payload)"), { PanicHook = NewPanicRecorder(Log) }), Payload)

	assert(not Success, "the chunk errors")
	assert(Log.Messages[1] == Payload, "the hook sees the original table")
	assert(string.match(tostring(Message), ": table$") ~= nil, "the thrown message is the type name when proxy errors are off")
end

const function PanicTableMessageWithProxyErrors()
	const Log = NewPanicLog()
	const Payload = { Code = 4 }
	const Config = NewConfig({ PanicHook = NewPanicRecorder(Log) })

	Config.AllowProxyErrors = true

	const Success, Message = pcall(Fiu.Load(Compile("local Payload = ...\nerror(Payload)"), NewEnv(), Config), Payload)

	assert(not Success and Message == Payload, "the original table is rethrown")
	assert(Log.Messages[1] == Payload, "the hook saw it first")
end

const function PanicCalledPerWrapperLevel()
	const Log = NewPanicLog()
	const Source = "local function Inner()\n\terror('boom', 0)\nend\nInner()"
	const Success, Message = pcall(Start(Compile(Source), { PanicHook = NewPanicRecorder(Log) }))

	assert(not Success, "the chunk errors")
	assert(Log.Calls == 2, `both wrapper levels notify the hook, got {Log.Calls}`)
	assert(Log.Messages[1] == "boom", "innermost level sees the raw message")
	assert(string.find(tostring(Log.Messages[2]), "Fiu VM Error { Name: Inner ", 1, true) == 1, "outer level sees the inner wrapper text")
	assert(string.find(tostring(Message), "Fiu VM Error { Name: (main) ", 1, true) == 1, "the final error is wrapped by the outermost frame")
end

const function PanicNotCalledWithoutErrorHandling()
	const Log = NewPanicLog()
	const Config = NewConfig({ PanicHook = NewPanicRecorder(Log) })

	Config.ErrorHandling = false

	const Success, Message = pcall(Fiu.Load(Compile(PanicSource), NewEnv(), Config))

	assert(not Success, "the chunk errors")
	assert(Log.Calls == 0, "the raw execution path never calls PanicHook")
	assert(string.find(tostring(Message), "Fiu VM Error", 1, true) == nil, "and adds no wrapper")
end

const function PanicHookErrorReplacesWrapper()
	const Config = Fiu.NewSettings()

	const function Panic(Message: unknown, Stack: Registers, Debugging: Debugging, Proto: unknown, Module: unknown, Upvals: unknown)
		if Debugging.Pc >= 1 then
			error("panic hook failed", 0)
		end
	end

	Config.CallHooks = { PanicHook = Panic }

	const Success, Message = pcall(Fiu.Load(Compile(PanicSource), NewEnv(), Config))

	assert(not Success, "still an error")
	assert(Message == "panic hook failed", `the hook's own error escapes first, got {tostring(Message)}`)
end

const function PanicRuntimeErrorMessage()
	const Log = NewPanicLog()
	const Success = pcall(Start(Compile("local A = ...\nreturn A.Field.Deeper"), { PanicHook = NewPanicRecorder(Log) }), {})

	assert(not Success, "indexing nil errors")
	assert(string.find(tostring(Log.Messages[1]), "attempt to index nil with 'Deeper'", 1, true) ~= nil, `runtime message reaches the hook, got {tostring(Log.Messages[1])}`)
	assert(Log.Names[1] == "GETTABLEKS", `opcode is GETTABLEKS, got {Log.Names[1]}`)
end

-- Absent hooks

const function HooksAllAbsent()
	assert(Start(Compile(ArithmeticSource), {})(5) == 11, "an empty CallHooks table is fine")
end

const function HooksOnlyStepSet()
	const Log = NewLog()

	assert(Start(Compile(ArithmeticSource), { StepHook = NewRecorder(Log) })(5) == 11, "other hooks stay absent")
	assert(Log.Calls == ArithmeticSteps, "the single hook still runs")
end

const function HooksOnlyInterruptSet()
	const Log = NewLog()

	assert(Start(Compile(ArithmeticSource), { InterruptHook = NewRecorder(Log) })(5) == 11, "other hooks stay absent")
	assert(Log.Calls == 1, "the single hook still runs")
end

const function HooksOnlyPanicSetNeverFires()
	const Log = NewPanicLog()

	assert(Start(Compile(ArithmeticSource), { PanicHook = NewPanicRecorder(Log) })(5) == 11, "result")
	assert(Log.Calls == 0, "a panic hook alone does nothing on success")
end

const function HooksAddedAfterLoadAffectNextCall()
	const Log = NewLog()
	const Config = Fiu.NewSettings()
	const Entry = Fiu.Load(Compile(ArithmeticSource), NewEnv(), Config)

	Entry(5)

	assert(Log.Calls == 0, "no hook yet")

	Config.CallHooks.StepHook = NewRecorder(Log)

	Entry(5)

	assert(Log.Calls == ArithmeticSteps, `the shared CallHooks table is consulted on every call, got {Log.Calls}`)
end

const function HooksTableReplacementIsIgnored()
	const Log = NewLog()
	const Config = Fiu.NewSettings()
	const Entry = Fiu.Load(Compile(ArithmeticSource), NewEnv(), Config)

	Config.CallHooks = { StepHook = NewRecorder(Log) }

	Entry(5)

	assert(Log.Calls == 0, "replacing the CallHooks table after Load has no effect")
end

const function HooksRemovedAfterLoadStopFiring()
	const Log = NewLog()
	const Hooks: CallHooks = { StepHook = NewRecorder(Log) }
	const Entry = Start(Compile(ArithmeticSource), Hooks)

	Entry(5)

	Hooks.StepHook = nil

	Entry(5)

	assert(Log.Calls == ArithmeticSteps, `second call runs without the hook, got {Log.Calls}`)
end

const function HooksIndependentPerLoad()
	const First = NewLog()
	const Second = NewLog()
	const EntryOne = Start(Compile(ArithmeticSource), { StepHook = NewRecorder(First) })
	const EntryTwo = Start(Compile(ArithmeticSource), { StepHook = NewRecorder(Second) })

	EntryOne(5)
	EntryTwo(5)
	EntryTwo(5)

	assert(First.Calls == ArithmeticSteps and Second.Calls == ArithmeticSteps * 2, "each load reports to its own hooks")
end

const function HooksAllTogether()
	const Steps = NewLog()
	const Interrupts = NewLog()
	const Panics = NewPanicLog()
	const Breaks = NewLog()
	const Hooks: CallHooks = {
		StepHook = NewRecorder(Steps),
		InterruptHook = NewRecorder(Interrupts),
		PanicHook = NewPanicRecorder(Panics),
		BreakHook = NewBreakHook(Breaks, false, {}),
	}

	assert(Start(Compile(ArithmeticSource), Hooks)(5) == 11, "result with every hook installed")
	assert(Steps.Calls == ArithmeticSteps and Interrupts.Calls == 1 and Panics.Calls == 0 and Breaks.Calls == 0, "each hook fires only for its own event")
end

const Tests: { Types.Test } = {
	{ Name = "hooks/step-counts-instructions", Run = StepCountsInstructions },
	{ Name = "hooks/step-arithmetic-constant-matches-compiler", Run = StepArithmeticConstantMatchesCompiler },
	{ Name = "hooks/step-reports-pc-sequence", Run = StepReportsPcSequence },
	{ Name = "hooks/step-reports-opcode-names", Run = StepReportsOpcodeNames },
	{ Name = "hooks/step-skips-aux-words", Run = StepSkipsAuxWords },
	{ Name = "hooks/step-receives-all-arguments", Run = StepReceivesAllArguments },
	{ Name = "hooks/step-debugging-fields-are-sane", Run = StepDebuggingFieldsAreSane },
	{ Name = "hooks/step-proto-and-module-are-consistent", Run = StepProtoAndModuleAreConsistent },
	{ Name = "hooks/step-upvals-empty-for-main", Run = StepUpvalsEmptyForMain },
	{ Name = "hooks/step-upvals-hold-captures", Run = StepUpvalsHoldCaptures },
	{ Name = "hooks/step-sees-stack-before-execution", Run = StepSeesStackBeforeExecution },
	{ Name = "hooks/step-top-starts-at-minus-one", Run = StepTopStartsAtMinusOne },
	{ Name = "hooks/step-top-tracks-open-results", Run = StepTopTracksOpenResults },
	{ Name = "hooks/step-counts-loop-iterations", Run = StepCountsLoopIterations },
	{ Name = "hooks/step-counts-match-instructions-across-profiles", Run = StepCountsMatchInstructionsAcrossProfiles },
	{ Name = "hooks/step-sees-nested-functions", Run = StepSeesNestedFunctions },
	{ Name = "hooks/step-works-without-error-handling", Run = StepWorksWithoutErrorHandling },
	{ Name = "hooks/step-inside-native-namecall-claimed", Run = StepInsideNativeNamecallClaimed },
	{ Name = "hooks/step-inside-native-namecall-declined", Run = StepInsideNativeNamecallDeclined },
	{ Name = "hooks/interrupt-fires-on-call-and-return", Run = InterruptFiresOnCallAndReturn },
	{ Name = "hooks/interrupt-fires-before-callee", Run = InterruptFiresBeforeCallee },
	{ Name = "hooks/interrupt-return-only", Run = InterruptReturnOnly },
	{ Name = "hooks/interrupt-fornloop", Run = InterruptFornloop },
	{ Name = "hooks/interrupt-fornloop-with-body", Run = InterruptFornloopWithBody },
	{ Name = "hooks/interrupt-forgloop-next", Run = InterruptForgloopNext },
	{ Name = "hooks/interrupt-forgloop-generalized", Run = InterruptForgloopGeneralized },
	{ Name = "hooks/interrupt-jump-back", Run = InterruptJumpBack },
	{ Name = "hooks/interrupt-jump-back-pc", Run = InterruptJumpBackPc },
	{ Name = "hooks/interrupt-jump-x", Run = InterruptJumpX },
	{ Name = "hooks/interrupt-jump-x-with-back-edge", Run = InterruptJumpXWithBackEdge },
	{ Name = "hooks/interrupt-matches-steps-per-construct", Run = InterruptMatchesStepsPerConstruct },
	{ Name = "hooks/interrupt-plain-jump-does-not", Run = InterruptPlainJumpDoesNot },
	{ Name = "hooks/interrupt-per-call", Run = InterruptPerCall },
	{ Name = "hooks/interrupt-nested-functions", Run = InterruptNestedFunctions },
	{ Name = "hooks/interrupt-can-close-the-load", Run = InterruptCanCloseTheLoad },
	{ Name = "hooks/interrupt-error-surfaces", Run = InterruptErrorSurfaces },
	{ Name = "hooks/interrupt-inside-native-namecall-claimed", Run = InterruptInsideNativeNamecallClaimed },
	{ Name = "hooks/interrupt-inside-native-namecall-declined", Run = InterruptInsideNativeNamecallDeclined },
	{ Name = "hooks/break-halts-with-values", Run = BreakHaltsWithValues },
	{ Name = "hooks/break-halts-with-no-values", Run = BreakHaltsWithNoValues },
	{ Name = "hooks/break-truthy-verdict-halts", Run = BreakTruthyVerdictHalts },
	{ Name = "hooks/break-receives-state", Run = BreakReceivesState },
	{ Name = "hooks/break-false-continues-patched-instruction", Run = BreakFalseContinuesPatchedInstruction },
	{ Name = "hooks/break-nil-continues", Run = BreakNilContinues },
	{ Name = "hooks/break-absent-hook-runs-original", Run = BreakAbsentHookRunsOriginal },
	{ Name = "hooks/break-every-instruction", Run = BreakEveryInstruction },
	{ Name = "hooks/break-keeps-original-op-name", Run = BreakKeepsOriginalOpName },
	{ Name = "hooks/break-hook-sees-mid-program-state", Run = BreakHookSeesMidProgramState },
	{ Name = "hooks/break-on-call-instruction", Run = BreakOnCallInstruction },
	{ Name = "hooks/break-halt-before-call-skips-it", Run = BreakHaltBeforeCallSkipsIt },
	{ Name = "hooks/panic-receives-raw-message", Run = PanicReceivesRawMessage },
	{ Name = "hooks/panic-message-forwarded-as-wrapper", Run = PanicMessageForwardedAsWrapper },
	{ Name = "hooks/panic-receives-debugging", Run = PanicReceivesDebugging },
	{ Name = "hooks/panic-debugging-pc-matches-wrapper", Run = PanicDebuggingPcMatchesWrapper },
	{ Name = "hooks/panic-line-from-debugging", Run = PanicLineFromDebugging },
	{ Name = "hooks/panic-receives-stack-proto-module-upvals", Run = PanicReceivesStackProtoModuleUpvals },
	{ Name = "hooks/panic-not-called-on-success", Run = PanicNotCalledOnSuccess },
	{ Name = "hooks/panic-table-message-is-raw", Run = PanicTableMessageIsRaw },
	{ Name = "hooks/panic-table-message-with-proxy-errors", Run = PanicTableMessageWithProxyErrors },
	{ Name = "hooks/panic-called-per-wrapper-level", Run = PanicCalledPerWrapperLevel },
	{ Name = "hooks/panic-not-called-without-error-handling", Run = PanicNotCalledWithoutErrorHandling },
	{ Name = "hooks/panic-hook-error-replaces-wrapper", Run = PanicHookErrorReplacesWrapper },
	{ Name = "hooks/panic-runtime-error-message", Run = PanicRuntimeErrorMessage },
	{ Name = "hooks/all-absent", Run = HooksAllAbsent },
	{ Name = "hooks/only-step-set", Run = HooksOnlyStepSet },
	{ Name = "hooks/only-interrupt-set", Run = HooksOnlyInterruptSet },
	{ Name = "hooks/only-panic-set-never-fires", Run = HooksOnlyPanicSetNeverFires },
	{ Name = "hooks/added-after-load-affect-next-call", Run = HooksAddedAfterLoadAffectNextCall },
	{ Name = "hooks/table-replacement-is-ignored", Run = HooksTableReplacementIsIgnored },
	{ Name = "hooks/removed-after-load-stop-firing", Run = HooksRemovedAfterLoadStopFiring },
	{ Name = "hooks/independent-per-load", Run = HooksIndependentPerLoad },
	{ Name = "hooks/all-together", Run = HooksAllTogether },
}

return Tests
