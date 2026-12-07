--!optimize 2
--!strict

--[[
	Shared benchmark types.

	Design Notes
		Source is a chunk whose main body does all setup and returns the function that gets timed; the timed function takes Iterations
		and returns a deterministic checksum that every engine must reproduce.
]]

export type Workload = {
	Name: string,
	Source: string,
	Iterations: number,
}

return {}
