--!strict
--!optimize 2

--[[
	Compares the port against the pinned reference compiler over the corpus:
	`lute run Tools/Compare.luau [path-filter] [--parse] [--classes] [--option ARG]... [--reports N] [--workers N]`
	from the repository root.

	The default mode compares `Compile` under every option set: bytecode bytes, or the thrown error.
	Each `--option` (such as `-O0`) keeps only the option sets that include it.
	`--parse` compares only syntax errors: the parser must throw the reference's first one, or nothing.
	`--classes` enables user-defined classes on both sides.

	Paradigm
		The coordinator spawns one worker process per shard (`--shard I N`); a worker takes every Nth script,
		prints its failures, then a `@@RESULT` line the coordinator sums. The coordinator prints the first
		`--reports` failures.

	Side Effects
		Writes both listings of the first differing bytecode of a script under .cache/Failures.
		Exits with code 1 when any comparison fails or a worker crashes.
]]

const Process = require("@lute/process")
const System = require("@lute/system")
const Task = require("@lute/task")
const Parse = require("../Source/Ast")
const Compile = require("../Source/Compiler")
const Corpus = require("./Corpus")
const Disassemble = require("./Disassemble")
const RunReference = require("./Reference")

const FailureDirectory = ".cache/Failures"
const ContextLines = 3
const RerunLimit = 200

type Output = { stdout: string, stderr: string }

local ParseOnly = false
local Classes = false
local Filter: string? = nil
local Workers = math.max(#System.cpus() - 2, 1)
local ReportLimit = 20
local Shard: number? = nil
const Required: { string } = {}

do
	local Index = 2

	while Index <= #Process.args do
		const Argument = Process.args[Index]

		if Argument == "--parse" then
			ParseOnly = true
			Index += 1
		elseif Argument == "--classes" then
			Classes = true
			Index += 1
		elseif Argument == "--option" then
			table.insert(Required, Process.args[Index + 1])
			Index += 2
		elseif Argument == "--reports" then
			ReportLimit = tonumber(Process.args[Index + 1]) :: number
			Index += 2
		elseif Argument == "--workers" then
			Workers = tonumber(Process.args[Index + 1]) :: number
			Index += 2
		elseif Argument == "--shard" then
			Shard = tonumber(Process.args[Index + 1])
			Workers = tonumber(Process.args[Index + 2]) :: number
			Index += 3
		else
			Filter = Argument
			Index += 1
		end
	end
end

const Settings: { Corpus.Setting } = {}

for _, Setting in Corpus.GetSettings(Classes) do
	local Kept = true

	for _, Argument in Required do
		if table.find(Setting.Arguments, Argument) == nil then
			Kept = false
		end
	end

	if Kept then
		table.insert(Settings, Setting)
	end
end

assert(#Settings > 0, "no option set includes every --option")

--// the first differing listing line with its neighbours
const function DescribeDifference(Path: string, Expected: string, Actual: string): string
	const ExpectedListing = Disassemble(buffer.fromstring(Expected))
	const Succeeded, ActualListing = pcall(Disassemble, buffer.fromstring(Actual))
	const Name = string.gsub(Path, "[/\\]", "_")

	Corpus.MakeDirectory(FailureDirectory)
	Corpus.WriteFile(`{FailureDirectory}/{Name}.expected.txt`, ExpectedListing)
	Corpus.WriteFile(`{FailureDirectory}/{Name}.actual.txt`, tostring(ActualListing))

	if not Succeeded then
		return `  output is not readable bytecode: {ActualListing}`
	end

	const ExpectedLines = string.split(ExpectedListing, "\n")
	const ActualLines = string.split(ActualListing :: string, "\n")

	for Index = 1, math.max(#ExpectedLines, #ActualLines) do
		if ExpectedLines[Index] ~= ActualLines[Index] then
			const Report: { string } = {}

			for Context = math.max(Index - ContextLines, 1), Index - 1 do
				table.insert(Report, `    {ExpectedLines[Context]}`)
			end

			table.insert(Report, `  - {ExpectedLines[Index] or "<end>"}`)
			table.insert(Report, `  + {ActualLines[Index] or "<end>"}`)

			return table.concat(Report, "\n")
		end
	end

	return `  listings match; bytes differ ({#Expected} expected, {#Actual} actual)`
end

--// returns a failure report, or nil when the parser agrees with the reference
const function CompareParse(Path: string): string?
	const Source = Corpus.ReadScript(Path)
	const Reference = RunReference(Path, Corpus.ReadFile(Path), if Classes then { "--only-parse", Corpus.ClassesFlag } else { "--only-parse" })
	const Succeeded, Thrown = pcall(Parse, Source, Classes)
	const Expected = if Reference.Succeeded then "no error" else Reference.Output
	const Actual = if Succeeded then "no error" else tostring(Thrown)

	if Expected == Actual then
		return nil
	end

	return `FAIL {Path}\n  expected: {Expected}\n  actual:   {Actual}`
end

--// upstream orders the assignments of several exported functions, or classes, by memory address, so its
--// output differs between runs; any output it produces counts
const function MatchesAnotherRun(Path: string, Contents: string, Arguments: { string }, Actual: string): boolean
	const Functions = select(2, string.gsub(Contents, "export%s+function", ""))
	const ClassCount = select(2, string.gsub(Contents, "export%s+class", "")) + select(2, string.gsub(Contents, "export%s+open%s+class", ""))

	if Functions < 2 and ClassCount < 2 then
		return false
	end

	for _ = 1, RerunLimit do
		const Reference = RunReference(Path, Contents, Arguments, true)

		if Reference.Succeeded and Reference.Output == Actual then
			return true
		end
	end

	return false
end

--// returns a report for the first option set that differs, or nil
const function CompareCompile(Path: string): string?
	const Source = Corpus.ReadScript(Path)
	const Contents = Corpus.ReadFile(Path)

	for _, Setting in Settings do
		const Arguments = { "--binary" }

		table.move(Setting.Arguments, 1, #Setting.Arguments, 2, Arguments)

		const Reference = RunReference(Path, Contents, Arguments)
		const Succeeded, Result = pcall(Compile, Source, Setting.Options)
		const Actual = if Succeeded then buffer.tostring(Result :: buffer) else tostring(Result)

		if Succeeded ~= Reference.Succeeded or Actual ~= Reference.Output then
			if Succeeded and Reference.Succeeded and MatchesAnotherRun(Path, Contents, Arguments, Actual) then
				continue
			end

			const Header = `FAIL {Path} [{table.concat(Setting.Arguments, " ")}]`

			if Succeeded and Reference.Succeeded then
				return `{Header}\n{DescribeDifference(Path, Reference.Output, Actual)}`
			end

			const Expected = if Reference.Succeeded then "bytecode" else Reference.Output

			return `{Header}\n  expected: {Expected}\n  actual:   {if Succeeded then "bytecode" else Actual}`
		end
	end

	return nil
end

if Shard then
	const Paths = Corpus.List(Filter)
	local Checked = 0
	local Failed = 0

	for Index = Shard, #Paths, Workers do
		const Report = if ParseOnly then CompareParse(Paths[Index]) else CompareCompile(Paths[Index])

		Checked += 1

		if Report then
			Failed += 1
			print(Report)
		end
	end

	print(`@@RESULT {Checked} {Failed}`)
else
	const Outputs: { Output } = {}
	local Pending = Workers

	for Slice = 1, Workers do
		Task.spawn(function()
			const Arguments = { Process.execPath(), "run", "Tools/Compare.luau", "--shard", tostring(Slice), tostring(Workers) }

			if ParseOnly then
				table.insert(Arguments, "--parse")
			end

			if Classes then
				table.insert(Arguments, "--classes")
			end

			for _, Argument in Required do
				table.insert(Arguments, "--option")
				table.insert(Arguments, Argument)
			end

			if Filter then
				table.insert(Arguments, Filter)
			end

			Outputs[Slice] = Process.run(Arguments)
			Pending -= 1
		end)
	end

	while Pending > 0 do
		Task.wait(0.05)
	end

	local Checked = 0
	local Failed = 0
	local Reported = 0
	local Crashed = false

	for _, Output in Outputs do
		const Report, SliceChecked, SliceFailed = string.match(Output.stdout, "^(.-)@@RESULT (%d+) (%d+)")

		if Report then
			for _, Failure in string.split(Report :: string, "\nFAIL ") do
				if Failure ~= "" and Reported < ReportLimit then
					Reported += 1
					print(`FAIL {(string.gsub((string.gsub(Failure, "^FAIL ", "")), "\r?\n$", ""))}`)
				end
			end

			Checked += tonumber(SliceChecked) :: number
			Failed += tonumber(SliceFailed) :: number
		else
			Crashed = true
			print(Output.stdout)
			print(Output.stderr)
		end
	end

	print(`{Checked - Failed} of {Checked} scripts match`)

	if Crashed or Failed > 0 or Checked == 0 then
		Process.exit(1)
	end
end
