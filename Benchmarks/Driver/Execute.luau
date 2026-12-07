--!optimize 2
--!strict

--[[
	Times one workload on one virtual machine and prints a single `ROW` or `FAIL` line for the runner.
	Runs under the `luau` command line, one process per measurement.

	Invariants
		The first call is the warm-up; its result is what the runner compares with the stock VM's.
]]

const Describe = require("./Describe")
const Engines = require("./Engines")

const SampleCount = 3
const MinimumSampleSeconds = 0.01
const MaximumRepeats = 4096
const TimeBudgetSeconds = 1

const function Time(Entry: (number) -> unknown, Iterations: number, Repeats: number): number
	const Started = os.clock()

	for _ = 1, Repeats do
		Entry(Iterations)
	end

	return os.clock() - Started
end

--// median seconds per call; a call slower than the time budget is sampled once
const function Measure(Entry: (number) -> unknown, Iterations: number): number
	local Repeats = 1
	local Elapsed = Time(Entry, Iterations, Repeats)

	while Elapsed < MinimumSampleSeconds and Repeats < MaximumRepeats do
		Repeats *= 2
		Elapsed = Time(Entry, Iterations, Repeats)
	end

	const Samples = { Elapsed / Repeats }
	local Spent = Elapsed

	while #Samples < SampleCount and Spent < TimeBudgetSeconds do
		Elapsed = Time(Entry, Iterations, Repeats)
		Spent += Elapsed
		table.insert(Samples, Elapsed / Repeats)
	end

	table.sort(Samples)

	return (Samples[(#Samples + 1) // 2] + Samples[#Samples // 2 + 1]) / 2
end

const function Execute(Load: Engines.Load, Workload: Engines.Workload)
	const Succeeded, Message = pcall(function()
		const Entry = Load(Workload)
		const Result = Describe((Entry(Workload.Iterations)))
		const Seconds = Measure(Entry, Workload.Iterations)

		print(`ROW\t{string.format("%.9f", Seconds * 1000)}\t{Result}`)
	end)

	if not Succeeded then
		print(`FAIL\t{string.match(tostring(Message), "^[^\r\n]*")}`)
	end
end

return Execute
