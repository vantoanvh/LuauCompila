--!optimize 2
--!strict

--[[
	Smoke cases covering the core register, call, and control-flow opcodes.
]]

const Types = require("../Types")

const Cases: { Types.Case } = {
	{
		Name = "basics/arithmetic",
		Source = [[return 1 + 2 * 3, 10 / 4, 7 // 2, 7 % 3, 2 ^ 10, -5, 1 - (2 * 3)]],
	},
	{
		Name = "basics/closure-counter",
		Source = [[
			local function Counter()
				local n = 0
				return function()
					n += 1
					return n
				end
			end
			local a, b = Counter(), Counter()
			a()
			a()
			return a(), b()
		]],
	},
	{
		Name = "basics/pcall-error",
		Source = [[
			local ok, err = pcall(function()
				error("boom", 0)
			end)
			local ok2, err2 = pcall(function()
				local x = nil
				return x.y
			end)
			return ok, err, ok2, err2
		]],
	},
}

return Cases
