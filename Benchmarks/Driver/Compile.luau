--!optimize 2
--!strict

--[[
	Checks one compiler's output against upstream's, or times it; prints one line per result for the runner.
	Runs under the `luau` command line.
]]

const Compilers = require("./Compilers")

const SampleCount = 3
const MinimumSampleSeconds = 0.05

--// `Expected` holds upstream's bytecode per source, or false where upstream rejects the source
export type Checked = { Sources: { string }, Expected: { string | boolean } }

export type Timed = { Name: string, Sources: { string } }

const function Time(Compile: Compilers.Compile, Sources: { string }, Repeats: number): number
	const Started = os.clock()

	for _ = 1, Repeats do
		for _, Source in Sources do
			Compile(Source)
		end
	end

	return os.clock() - Started
end

const function Check(Load: () -> Compilers.Compile, Inputs: { Checked })
	const Compile = Load()

	for InputIndex, Input in Inputs do
		for SourceIndex, Source in Input.Sources do
			const Expected = Input.Expected[SourceIndex]
			const Succeeded, Output = pcall(Compile, Source)
			local Status = ""
			local Message = ""

			if not Succeeded then
				Status = if Expected == false then "rejected" else "error"
				Message = string.match(tostring(Output), "^[^\r\n]*") :: string
			elseif Expected == false then
				Status = "accepted"
			else
				Status = if Output == Expected then "identical" else "differs"
			end

			print(`CHECK\t{InputIndex}\t{SourceIndex}\t{Status}\t{Message}`)
		end
	end
end

--// the load time is requiring the compiler, instantiating it and compiling a trivial script
const function Measure(Load: () -> Compilers.Compile, Inputs: { Timed })
	const Started = os.clock()
	const Compile = Load()

	Compile("return 1")
	print(`LOAD\t{(os.clock() - Started) * 1000}`)

	for _, Input in Inputs do
		const Succeeded, Message = pcall(function()
			local Repeats = 1

			Time(Compile, Input.Sources, 1)

			while Time(Compile, Input.Sources, Repeats) < MinimumSampleSeconds do
				Repeats *= 2
			end

			const Samples: { number } = {}

			for Index = 1, SampleCount do
				Samples[Index] = Time(Compile, Input.Sources, Repeats) / Repeats
			end

			table.sort(Samples)
			print(`ROW\t{Input.Name}\t{string.format("%.9f", Samples[(SampleCount + 1) // 2] * 1000)}`)
		end)

		if not Succeeded then
			print(`FAIL\t{Input.Name}\t{string.match(tostring(Message), "^[^\r\n]*")}`)
		end
	end
end

return {
	Check = Check,
	Measure = Measure,
}
