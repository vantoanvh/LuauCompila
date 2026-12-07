--!optimize 2
--!nocheck

--[[
	Test entry point: `lute run Tests/VM/Run.luau [name-filter] [--workers N]` from the repository root.

	Every case runs on the stock Luau VM as the reference, then on each engine under each configuration (engine settings and
	Source/Compiler options); return values, error messages, and error lines must match. Engine API tests run too, then
	opcode coverage of the compiler output across the compile profiles is reported.
	Class cases take their reference from the stock Luau command line instead (Engines.RunStock) and skip engines without classes.

	Paradigm
		The coordinator process spawns one worker process per shard (`--shard I N`); a worker takes every Nth case and API test,
		prints its failures, then a `@@RESULT` line and a `@@USED` line that the coordinator merges. `--workers 1` uses a single worker.

	Side Effects
		Prints failures and a summary; exits with code 1 when any check fails or a worker crashes.
]]

const Process = require("@lute/process")
const System = require("@lute/system")
const Task = require("@lute/task")
const Api = require("./Api")
const Cases = require("./Cases")
const Compile = require("./Compiler")
const Describe = require("./Describe")
const Engines = require("./Engines")
const NewEnvironment = require("./Environment")
const Opcodes = require("./Opcodes")
const Types = require("./Types")
const Disassemble = require("../../Tools/Disassemble")

type Packed = { n: number, [number]: unknown }

local Filter: string? = nil
local Workers = math.min(#System.cpus(), 24)
local Shard = 0

do
	local Index = 2

	while Index <= #Process.args do
		const Argument = Process.args[Index]

		if Argument == "--shard" then
			Shard = tonumber(Process.args[Index + 1]) :: number
			Workers = tonumber(Process.args[Index + 2]) :: number
			Index += 3
		elseif Argument == "--workers" then
			Workers = tonumber(Process.args[Index + 1]) :: number
			Index += 2
		else
			Filter = Argument
			Index += 1
		end
	end
end

-- Opcodes the compiler never emits for plain Luau or that need runtime features outside the supported set.
const HugeSource = 100000

const Excluded: { [string]: string } = {
	NOP = "never emitted by the compiler",
	BREAK = "needs a debugger hook",
	COVERAGE = "Source/Compiler has no coverage option",
	NATIVECALL = "runtime-only pseudo-instruction",
	GETUDATAKS = "runtime-only rewrite of GETTABLEKS",
	SETUDATAKS = "runtime-only rewrite of SETTABLEKS",
	NAMECALLUDATA = "runtime-only rewrite of NAMECALL",
}

const function Selected(Name: string): boolean
	return Filter == nil or string.find(Name, Filter :: string, 1, true) ~= nil
end

const function Execute(Engine: Engines.Engine, Config: Engines.Configuration, Case: Types.Case): Packed
	const Loaded, Entry = pcall(Engine.Load, Case.Source, NewEnvironment(), Config, Case.Classes == true)

	if not Loaded then
		return table.pack(false :: unknown, `load failed: {Entry}`)
	end

	return table.pack(pcall(Entry :: (...unknown) -> ...unknown, table.unpack(Case.Arguments or {})))
end

const function Outcome(Engine: Engines.Engine, Result: Packed): (string, number?)
	if Result[1] then
		return `ok {Describe.Results(table.pack(table.unpack(Result, 2, Result.n)), Engine.Normalize)}`, nil
	end

	const Message, Line = Engine.ParseError(Result[2])

	return `error {Message}`, Line
end

-- Assigns every case to a shard, largest source first, always to the least loaded shard, so huge generated cases spread out.
const function AssignShards(Count: number): { number }
	const Order: { number } = {}
	const Loads: { number } = table.create(Count, 0)
	const Assigned: { number } = {}

	for Index = 1, #Cases do
		Order[Index] = Index
	end

	table.sort(Order, function(Left: number, Right: number): boolean
		return #Cases[Left].Source > #Cases[Right].Source
	end)

	for _, Index in Order do
		local Lightest = 1

		for Slice = 2, Count do
			if Loads[Slice] < Loads[Lightest] then
				Lightest = Slice
			end
		end

		Loads[Lightest] += 1 + #Cases[Index].Source // 200
		Assigned[Index] = Lightest
	end

	return Assigned
end

-- Runs one shard in this process and prints failures, @@RESULT, and @@USED.
const function RunShard(Slice: number, Count: number)
	const Failures: { string } = {}
	const Assigned = AssignShards(Count)
	local Checks = 0

	for Index, Case in Cases do
		if Assigned[Index] ~= Slice or not Selected(Case.Name) then
			continue
		end

		assert(not (Case.Classes and Case.Arguments), `class case {Case.Name} cannot take arguments`)

		local ExpectedText: string, ExpectedLine: number?

		if Case.Classes then
			ExpectedText, ExpectedLine = Engines.RunStock(Case.Name, Case.Source)
		else
			ExpectedText, ExpectedLine = Outcome(Engines.Reference, Execute(Engines.Reference, Engines.Configurations[1], Case))
		end

		for _, Subject in Engines.Subjects do
			for _, Config in Engines.Configurations do
				if (Case.DefaultCompileOnly and Config.Compile ~= nil) or (Case.Classes and not Subject.Classes) or not Subject.Supports(Config) then
					continue
				end

				const Actual = Execute(Subject, Config, Case)
				const ActualText, ActualLine = Outcome(Subject, Actual)
				const LineMismatch = Config.Compile == nil and ExpectedLine ~= nil and ActualLine ~= nil and ExpectedLine ~= ActualLine

				Checks += 1

				if ActualText ~= ExpectedText or LineMismatch then
					table.insert(Failures, `FAIL {Case.Name} [{Subject.Name}/{Config.Name}]\n  luau: {ExpectedText} (line {ExpectedLine})\n  {Subject.Name}: {ActualText} (line {ActualLine})`)
				end
			end
		end
	end

	for Index, Test in Api do
		if Index % Count + 1 ~= Slice or not Selected(Test.Name) then
			continue
		end

		const Success, Problem = pcall(Test.Run)

		Checks += 1

		if not Success then
			table.insert(Failures, `FAIL api/{Test.Name}\n  {Problem}`)
		end
	end

	const Used: { [string]: boolean } = {}

	for Index, Case in Cases do
		if Assigned[Index] ~= Slice or not Selected(Case.Name) then
			continue
		end

		--// huge generated sources emit the same opcodes under every profile, so one profile is enough for them
		for ConfigIndex, Config in Engines.Configurations do
			if ConfigIndex > 1 and #Case.Source > HugeSource then
				break
			end

			const Listing = Disassemble(buffer.fromstring(Compile(Case.Source, Config.Compile, Case.Classes)))

			for Name in string.gmatch(Listing, "\n  %d+ %[[^%]]*%] ([%u%d_]+) A=") do
				Used[Name] = true
			end
		end
	end

	const UsedNames: { string } = {}

	for Name in Used do
		table.insert(UsedNames, Name)
	end

	for _, Failure in Failures do
		print(Failure)
	end

	print(`@@RESULT {Checks} {#Failures}`)
	print(`@@USED {table.concat(UsedNames, " ")}`)
end

-- Spawns the workers, then merges their failures, check counts, and opcode usage.
const function Coordinate()
	const Outputs: { Process.ProcessResult? } = {}
	local Pending = Workers

	for Slice = 1, Workers do
		Task.spawn(function()
			const Arguments: { string } = { Process.execPath(), Process.args[1], "--shard", tostring(Slice), tostring(Workers) }

			if Filter ~= nil then
				table.insert(Arguments, Filter)
			end

			Outputs[Slice] = Process.run(Arguments)
			Pending -= 1
		end)
	end

	while Pending > 0 do
		Task.wait(0.05)
	end

	local Checks = 0
	local FailureCount = 0
	local Crashed = false
	const Used: { [string]: boolean } = {}

	for Slice = 1, Workers do
		const Output = Outputs[Slice] :: Process.ProcessResult
		local Reported = false

		for Line in string.gmatch(Output.stdout, "[^\r\n]+") do
			const ShardChecks, ShardFailures = string.match(Line, "^@@RESULT (%d+) (%d+)$")

			if ShardChecks ~= nil then
				Checks += tonumber(ShardChecks) :: number
				FailureCount += tonumber(ShardFailures) :: number
				Reported = true
			elseif string.sub(Line, 1, 7) == "@@USED " then
				for Name in string.gmatch(string.sub(Line, 8), "%S+") do
					Used[Name] = true
				end
			else
				print(Line)
			end
		end

		if not Reported then
			Crashed = true
			print(`worker {Slice} crashed:\n{Output.stderr}`)
		end
	end

	const Missing: { string } = {}
	local Total = 0

	for _, Name in Opcodes do
		if Excluded[Name] == nil then
			Total += 1

			if not Used[Name] then
				table.insert(Missing, Name)
			end
		end
	end

	print(`{Checks} checks, {FailureCount} failures`)
	print(`opcode coverage {Total - #Missing}/{Total}{if #Missing > 0 then `, missing: {table.concat(Missing, " ")}` else ""}`)

	if FailureCount > 0 or Crashed then
		Process.exit(1)
	end
end

if Shard > 0 then
	RunShard(Shard, Workers)
else
	Coordinate()
end
