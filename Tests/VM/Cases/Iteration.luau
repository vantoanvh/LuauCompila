--!optimize 2
--!strict

--[[
	Numeric and generic loops, iterator protocols, and loop control flow.

	Design Notes
		Hash-part traversal order is never observed directly; results are aggregated or restricted to array parts.
]]

const Types = require("../Types")

const LoopNames: { string } = {}
const LoopValues: { string } = {}

for Index = 1, 50 do
	table.insert(LoopNames, `a{Index}`)
	table.insert(LoopValues, `{Index * 3}`)
end

const Branches: { string } = {}

for Index = 1, 250 do
	table.insert(Branches, `elseif x == {Index} then result = {Index * 2}`)
end

const BranchChain = `local x = ... local result = 0 if x == 0 then result = -1 {table.concat(Branches, " ")} else result = -2 end return result`

const FiftyVariableLoop = `local function iter(state, control) if control < 2 then return control + 1, {table.concat(LoopValues, ", ", 2)} end end local total, rounds = 0, 0 for {table.concat(LoopNames, ", ")} in iter, nil, 0 do rounds += 1 total += a50 + a2 + a1 end return rounds, total, a1`

const Cases: { Types.Case } = {
	{
		Name = "iteration/for-ascending",
		Source = [=[
			local out = {}
			for i = 1, 5 do
				out[#out + 1] = i
			end
			return table.concat(out, ","), #out
		]=],
	},
	{
		Name = "iteration/for-descending",
		Source = [=[
			local out = {}
			for i = 5, 1, -1 do
				out[#out + 1] = i
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/for-step-two",
		Source = [=[
			local out = {}
			for i = 1, 10, 2 do
				out[#out + 1] = i
			end
			for i = 10, 1, -3 do
				out[#out + 1] = i
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/for-zero-iterations",
		Source = [=[
			local count = 0
			for i = 1, 0 do
				count += 1
			end
			for i = 10, 1 do
				count += 1
			end
			for i = 1, 10, -1 do
				count += 1
			end
			for i = 1, -1, 1 do
				count += 1
			end
			return count
		]=],
	},
	{
		Name = "iteration/for-single-iteration",
		Source = [=[
			local seen = {}
			for i = 3, 3 do
				seen[#seen + 1] = i
			end
			for i = 1, 10, 100 do
				seen[#seen + 1] = i
			end
			for i = 5, 1, -100 do
				seen[#seen + 1] = i
			end
			return table.concat(seen, ",")
		]=],
	},
	{
		Name = "iteration/for-float-steps",
		Source = [=[
			local out = {}
			for i = 0, 1, 0.25 do
				out[#out + 1] = i
			end
			for i = 1, 0, -0.5 do
				out[#out + 1] = i
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/for-float-accumulation",
		Source = [=[
			local count, last = 0, 0
			for i = 0, 1, 0.1 do
				count += 1
				last = i
			end
			return count, last
		]=],
	},
	{
		Name = "iteration/for-float-bounds",
		Source = [=[
			local out = {}
			for i = 1.5, 4.2 do
				out[#out + 1] = i
			end
			for i = -0.5, 2 do
				out[#out + 1] = i
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/for-step-zero",
		Source = [=[
			return pcall(function()
				for i = 1, 10, 0 do
					return i
				end
			end)
		]=],
	},
	{
		Name = "iteration/for-negative-zero-step",
		Source = [=[
			local step = -0.0
			return pcall(function()
				for i = 1, 3, step do
					return i
				end
				return "done"
			end)
		]=],
	},
	{
		Name = "iteration/for-nan-limit",
		Source = [=[
			local nan = 0 / 0
			local count = 0
			for i = 1, nan do
				count += 1
			end
			for i = 1, nan, -1 do
				count += 1
			end
			return count
		]=],
	},
	{
		Name = "iteration/for-nan-start-and-step",
		Source = [=[
			local nan = 0 / 0
			local count = 0
			for i = nan, 10 do
				count += 1
			end
			for i = 1, 10, nan do
				count += 1
			end
			for i = nan, 10, -1 do
				count += 1
			end
			return count
		]=],
	},
	{
		Name = "iteration/for-infinite-limit-break",
		Source = [=[
			local last = 0
			for i = 1, math.huge do
				last = i
				if i >= 7 then
					break
				end
			end
			local negative = 0
			for i = -1, -math.huge, -1 do
				negative = i
				if i <= -7 then
					break
				end
			end
			return last, negative
		]=],
	},
	{
		Name = "iteration/for-infinite-start",
		Source = [=[
			local seen = {}
			for i = -math.huge, 0 do
				seen[#seen + 1] = i
				if #seen >= 3 then
					break
				end
			end
			return seen[1], seen[2], seen[3], #seen
		]=],
	},
	{
		Name = "iteration/for-huge-step",
		Source = [=[
			local count = 0
			for i = 1, 1e308, 1e307 do
				count += 1
			end
			for i = 0, 1e308, 1e308 do
				count += 100
			end
			return count
		]=],
	},
	{
		Name = "iteration/for-large-values-precision",
		Source = [=[
			local seen = {}
			for i = 2 ^ 53 - 2, 2 ^ 53 + 2 do
				seen[#seen + 1] = i
				if #seen >= 6 then
					break
				end
			end
			return #seen, seen[1], seen[3]
		]=],
	},
	{
		Name = "iteration/for-string-coercible-bounds",
		Source = [=[
			local out = {}
			for i = "1", "3" do
				out[#out + 1] = i
			end
			for i = 1, "2", "1" do
				out[#out + 1] = i
			end
			return table.concat(out, ","), type(out[1])
		]=],
	},
	{
		Name = "iteration/for-invalid-initial",
		Source = [=[
			local bad = {}
			return pcall(function()
				for i = bad, 3 do
					return i
				end
			end)
		]=],
	},
	{
		Name = "iteration/for-invalid-limit",
		Source = [=[
			local bad = nil
			return pcall(function()
				for i = 1, bad do
					return i
				end
			end)
		]=],
	},
	{
		Name = "iteration/for-invalid-step",
		Source = [=[
			local bad = true
			return pcall(function()
				for i = 1, 3, bad do
					return i
				end
			end)
		]=],
	},
	{
		Name = "iteration/for-invalid-string-bound",
		Source = [=[
			return pcall(function()
				for i = "a", 3 do
					return i
				end
			end)
		]=],
	},
	{
		Name = "iteration/for-modify-loop-variable",
		Source = [=[
			local out = {}
			for i = 1, 4 do
				out[#out + 1] = i
				i = i * 10
				out[#out + 1] = i
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/for-bounds-evaluated-once",
		Source = [=[
			local limit, step = 3, 1
			local count = 0
			for i = 1, limit, step do
				limit = 100
				step = 5
				count += 1
			end
			local calls = 0
			local function bound()
				calls += 1
				return 3
			end
			for i = 1, bound() do
			end
			return count, calls
		]=],
	},
	{
		Name = "iteration/for-variable-scope",
		Source = [=[
			local i = "outer"
			for i = 1, 3 do
			end
			local captured = {}
			for j = 1, 3 do
				captured[j] = function()
					return j
				end
			end
			return i, captured[1](), captured[2](), captured[3]()
		]=],
	},
	{
		Name = "iteration/for-nested-with-break-continue",
		Source = [=[
			local out = {}
			for i = 1, 4 do
				if i == 2 then
					continue
				end
				for j = 1, 4 do
					if j == 3 then
						break
					end
					out[#out + 1] = i * 10 + j
				end
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/for-large-count",
		Source = [=[
			local sum = 0
			for i = 1, 5000 do
				sum += i
			end
			return sum
		]=],
	},
	{
		Name = "iteration/for-bounds-from-expressions",
		Arguments = { 2, 6 },
		Source = [=[
			local from, to = ...
			local out = {}
			for i = from * 2, to + 1, from - 1 do
				out[#out + 1] = i
			end
			for i = #out, 1, -2 do
				out[#out + 1] = i
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/pairs-array",
		Source = [=[
			local out = {}
			for key, value in pairs({ 10, 20, 30 }) do
				out[#out + 1] = key .. "=" .. value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/pairs-hash-aggregate",
		Source = [=[
			local t = { a = 1, b = 2, c = 3, d = 4 }
			local sum, count, keys = 0, 0, {}
			for key, value in pairs(t) do
				sum += value
				count += 1
				keys[#keys + 1] = key
			end
			table.sort(keys)
			return sum, count, table.concat(keys)
		]=],
	},
	{
		Name = "iteration/pairs-mixed-array-and-hash",
		Source = [=[
			local t = { 1, 2, 3, x = "a", y = "b" }
			local arrayPart, hashCount = {}, 0
			for key, value in pairs(t) do
				if type(key) == "number" then
					arrayPart[key] = value
				else
					hashCount += 1
				end
			end
			return table.concat(arrayPart, ","), hashCount
		]=],
	},
	{
		Name = "iteration/pairs-empty",
		Source = [=[
			local count = 0
			for _ in pairs({}) do
				count += 1
			end
			return count
		]=],
	},
	{
		Name = "iteration/pairs-one-variable",
		Source = [=[
			local keys = {}
			for key in pairs({ 5, 6, 7 }) do
				keys[#keys + 1] = key
			end
			return table.concat(keys, ",")
		]=],
	},
	{
		Name = "iteration/pairs-three-variables",
		Source = [=[
			local out = {}
			for key, value, extra in pairs({ 5, 6 }) do
				out[#out + 1] = tostring(key) .. tostring(value) .. tostring(extra)
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/pairs-nonstandard-variable-counts",
		Source = [=[
			local count = 0
			for a, b, c, d, e in next, { 1, 2, 3 } do
				if c == nil and d == nil and e == nil then
					count += 1
				end
			end
			return count
		]=],
	},
	{
		Name = "iteration/pairs-assign-nil-during-traversal",
		Source = [=[
			local t = { a = 1, b = 2, c = 3, d = 4, 10, 20, 30 }
			local seen = 0
			for key in pairs(t) do
				t[key] = nil
				seen += 1
			end
			return seen, next(t)
		]=],
	},
	{
		Name = "iteration/pairs-update-existing-during-traversal",
		Source = [=[
			local t = { a = 1, b = 2, c = 3, 4, 5 }
			for key, value in pairs(t) do
				t[key] = value * 2
			end
			return t.a, t.b, t.c, t[1], t[2]
		]=],
	},
	{
		Name = "iteration/pairs-break-and-continue",
		Source = [=[
			local out = {}
			for key, value in pairs({ 1, 2, 3, 4, 5, 6 }) do
				if value % 2 == 0 then
					continue
				end
				if value > 4 then
					break
				end
				out[#out + 1] = value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/ipairs-array",
		Source = [=[
			local out = {}
			for index, value in ipairs({ "a", "b", "c" }) do
				out[#out + 1] = index .. value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/ipairs-stops-at-nil",
		Source = [=[
			local t = { 1, 2, nil, 4 }
			local count = 0
			for _ in ipairs(t) do
				count += 1
			end
			local u = { 1, 2, 3 }
			u[2] = nil
			local countAfterHole = 0
			for _ in ipairs(u) do
				countAfterHole += 1
			end
			return count, countAfterHole
		]=],
	},
	{
		Name = "iteration/ipairs-hash-built-sequence",
		Source = [=[
			local t = {}
			t[3] = "c"
			t[2] = "b"
			t[1] = "a"
			local out = {}
			for index, value in ipairs(t) do
				out[#out + 1] = value
			end
			return table.concat(out), #out
		]=],
	},
	{
		Name = "iteration/ipairs-one-and-three-variables",
		Source = [=[
			local indices, extras = {}, 0
			for index in ipairs({ 5, 6, 7 }) do
				indices[#indices + 1] = index
			end
			for index, value, extra in ipairs({ 5, 6 }) do
				if extra == nil then
					extras += 1
				end
			end
			return table.concat(indices, ","), extras
		]=],
	},
	{
		Name = "iteration/ipairs-ignores-index-metamethod",
		Source = [=[
			local proxy = setmetatable({}, {
				__index = function(_, index)
					if index <= 3 then
						return index * 10
					end
					return nil
				end,
			})
			local count = 0
			for _ in ipairs(proxy) do
				count += 1
			end
			return count, proxy[2]
		]=],
	},
	{
		Name = "iteration/ipairs-append-during-traversal",
		Source = [=[
			local t = { 1, 2, 3 }
			local count = 0
			for index, value in ipairs(t) do
				count += 1
				if index <= 3 then
					t[#t + 1] = value * 10
				end
			end
			return count, #t
		]=],
	},
	{
		Name = "iteration/ipairs-argument-errors",
		Source = [=[
			local ok1, e1 = pcall(ipairs)
			local ok2, e2 = pcall(ipairs, nil)
			local ok3, e3 = pcall(function()
				for _ in ipairs(5) do
				end
			end)
			local ok4, e4 = pcall(pairs, nil)
			return ok1, e1, ok2, e2, ok3, e3, ok4, e4
		]=],
	},
	{
		Name = "iteration/pairs-non-table-iteration-errors",
		Source = [=[
			local function try(value)
				return pcall(function()
					for _ in pairs(value) do
					end
				end)
			end
			local a, b = try(nil)
			local c, d = try(5)
			local e, f = try("str")
			return a, b, c, d, e, f
		]=],
	},
	{
		Name = "iteration/next-generic-forms",
		Source = [=[
			local t = { 10, 20, 30 }
			local out = {}
			for key, value in next, t do
				out[#out + 1] = key + value
			end
			for key, value in next, t, 1 do
				out[#out + 1] = key * 100 + value
			end
			for key, value in next, t, nil do
				out[#out + 1] = -key
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/next-with-invalid-start-key",
		Source = [=[
			return pcall(function()
				for key in next, { 1, 2, 3 }, "nope" do
					return key
				end
			end)
		]=],
	},
	{
		Name = "iteration/bare-table-iteration",
		Source = [=[
			local out = {}
			for index, value in { "x", "y", "z" } do
				out[#out + 1] = index .. value
			end
			local sum = 0
			for _, value in { a = 1, b = 2, c = 3 } do
				sum += value
			end
			return table.concat(out, ","), sum
		]=],
	},
	{
		Name = "iteration/bare-table-variable",
		Source = [=[
			local t = { 4, 5, 6 }
			local total = 0
			for key, value in t do
				total += key * value
			end
			local count = 0
			for _ in t do
				count += 1
			end
			return total, count
		]=],
	},
	{
		Name = "iteration/iterate-over-non-iterable",
		Source = [=[
			local function try(value)
				return pcall(function()
					for _ in value do
					end
				end)
			end
			local a, b = try(nil)
			local c, d = try(5)
			local e, f = try("string")
			local g, h = try(true)
			return a, b, c, d, e, f, g, h
		]=],
	},
	{
		Name = "iteration/iterate-over-table-with-plain-metatable",
		Source = [=[
			local t = setmetatable({ 1, 2, 3 }, { __index = { 4, 5, 6 } })
			local count = 0
			for _ in t do
				count += 1
			end
			return count
		]=],
	},
	{
		Name = "iteration/iter-metamethod",
		Source = [=[
			local t = setmetatable({}, {
				__iter = function(self)
					local index = 0
					return function()
						index += 1
						if index <= 3 then
							return index, index * index
						end
					end
				end,
			})
			local out = {}
			for key, value in t do
				out[#out + 1] = key .. ":" .. value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/iter-metamethod-state-and-control",
		Source = [=[
			local t = setmetatable({ limit = 4 }, {
				__iter = function(self)
					return function(state, control)
						if control < state.limit then
							return control + 1
						end
					end, self, 0
				end,
			})
			local out = {}
			for value in t do
				out[#out + 1] = value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/iter-metamethod-non-function",
		Source = [=[
			local t = setmetatable({}, {
				__iter = function()
					return 5
				end,
			})
			return pcall(function()
				for _ in t do
				end
			end)
		]=],
	},
	{
		Name = "iteration/iter-metamethod-ignored-by-pairs",
		Source = [=[
			local t = setmetatable({ 1, 2, 3 }, {
				__iter = function()
					return function()
						return nil
					end
				end,
			})
			local viaPairs, viaBare = 0, 0
			for _ in pairs(t) do
				viaPairs += 1
			end
			for _ in t do
				viaBare += 1
			end
			return viaPairs, viaBare
		]=],
	},
	{
		Name = "iteration/iter-metamethod-error",
		Source = [=[
			local t = setmetatable({}, {
				__iter = function()
					error("iter failed", 0)
				end,
			})
			return pcall(function()
				for _ in t do
				end
			end)
		]=],
	},
	{
		Name = "iteration/iter-metamethod-on-proxy",
		Source = [=[
			local proxy = newproxy(true)
			getmetatable(proxy).__iter = function()
				local index = 0
				return function()
					index += 1
					if index <= 2 then
						return index
					end
				end
			end
			local out = {}
			for value in proxy do
				out[#out + 1] = value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/stateless-iterator",
		Source = [=[
			local function step(limit, current)
				if current < limit then
					return current + 1, current * 2
				end
			end
			local out = {}
			for index, doubled in step, 4, 0 do
				out[#out + 1] = index .. ":" .. doubled
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/stateful-closure-iterator",
		Source = [=[
			local function range(count)
				local current = 0
				return function()
					current += 1
					if current <= count then
						return current
					end
				end
			end
			local total = 0
			for value in range(5) do
				total += value
			end
			return total
		]=],
	},
	{
		Name = "iteration/iterator-ends-on-nil-first-value-only",
		Source = [=[
			local calls = 0
			local function iterator()
				calls += 1
				if calls == 1 then
					return 1, "one"
				elseif calls == 2 then
					return 2, nil
				elseif calls == 3 then
					return nil, "ignored"
				end
				return 99
			end
			local out = {}
			for key, value in iterator do
				out[#out + 1] = tostring(key) .. tostring(value)
			end
			return table.concat(out, ","), calls
		]=],
	},
	{
		Name = "iteration/iterator-control-value-updates",
		Source = [=[
			local controls = {}
			local function iterator(state, control)
				controls[#controls + 1] = tostring(control)
				if control == nil then
					return "a"
				elseif control == "a" then
					return "b"
				end
			end
			for value in iterator do
			end
			return table.concat(controls, ",")
		]=],
	},
	{
		Name = "iteration/iterator-receives-state-and-control",
		Source = [=[
			local record = {}
			local function iterator(...)
				record[#record + 1] = select("#", ...)
				local state, control = ...
				if control < 2 then
					return control + 1
				end
			end
			for value in iterator, "state", 0 do
			end
			return table.concat(record, ",")
		]=],
	},
	{
		Name = "iteration/iterator-many-values",
		Source = FiftyVariableLoop,
	},
	{
		Name = "iteration/iterator-fewer-values-than-variables",
		Source = [=[
			local function iterator(_, control)
				if control < 2 then
					return control + 1
				end
			end
			local out = {}
			for a, b, c, d in iterator, nil, 0 do
				out[#out + 1] = tostring(a) .. tostring(b) .. tostring(c) .. tostring(d)
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/iterator-multret-expression-list",
		Source = [=[
			local function triple()
				return function(_, control)
					if control < 3 then
						return control + 1
					end
				end, "state", 0
			end
			local sum = 0
			for value in triple() do
				sum += value
			end
			return sum
		]=],
	},
	{
		Name = "iteration/iterator-explist-truncation",
		Source = [=[
			local function iterator(_, control)
				if control < 2 then
					return control + 1
				end
			end
			local count = 0
			for value in iterator, nil, 0, "extra", "values" do
				count += 1
			end
			return count
		]=],
	},
	{
		Name = "iteration/iterator-from-coroutine-wrap",
		Source = [=[
			local generator = coroutine.wrap(function()
				for index = 1, 4 do
					coroutine.yield(index, index * index)
				end
			end)
			local out = {}
			for key, value in generator do
				out[#out + 1] = key .. ":" .. value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/iterator-yields-across-loop",
		Source = [=[
			local thread = coroutine.create(function()
				local function iterator(_, control)
					local received = coroutine.yield(control)
					if control < 3 then
						return control + 1, received
					end
				end
				local total = 0
				for index, received in iterator, nil, 0 do
					total += received
				end
				return total
			end)
			local log = {}
			local ok, value = coroutine.resume(thread)
			log[#log + 1] = tostring(value)
			local feed = 10
			while coroutine.status(thread) == "suspended" do
				ok, value = coroutine.resume(thread, feed)
				feed += 10
				log[#log + 1] = tostring(value)
			end
			return table.concat(log, ",")
		]=],
	},
	{
		Name = "iteration/iterator-error-propagates",
		Source = [=[
			local function iterator(_, control)
				if control == 2 then
					error("stop at two", 0)
				end
				return control + 1
			end
			local count = 0
			local ok, err = pcall(function()
				for _ in iterator, nil, 0 do
					count += 1
				end
			end)
			return ok, err, count
		]=],
	},
	{
		Name = "iteration/generic-for-closures-capture-fresh-variables",
		Source = [=[
			local functions = {}
			for index, value in ipairs({ "a", "b", "c" }) do
				functions[index] = function()
					return index .. value
				end
			end
			return functions[1](), functions[2](), functions[3]()
		]=],
	},
	{
		Name = "iteration/generic-for-modify-variables",
		Source = [=[
			local out = {}
			for key, value in ipairs({ 1, 2, 3 }) do
				key = key * 100
				value = value + 0.5
				out[#out + 1] = key + value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/generic-for-nested",
		Source = [=[
			local grid = { { 1, 2 }, { 3, 4 }, { 5, 6 } }
			local sum, count = 0, 0
			for rowIndex, row in ipairs(grid) do
				for columnIndex, value in ipairs(row) do
					sum += rowIndex * columnIndex * value
					count += 1
				end
			end
			return sum, count
		]=],
	},
	{
		Name = "iteration/generic-for-break-with-closure",
		Source = [=[
			local captured
			for index, value in ipairs({ 1, 2, 3, 4 }) do
				captured = function()
					return value
				end
				if value == 3 then
					break
				end
			end
			return captured()
		]=],
	},
	{
		Name = "iteration/generic-for-return-from-inside",
		Source = [=[
			local function find(t, target)
				for index, value in ipairs(t) do
					if value == target then
						return index
					end
				end
				return nil
			end
			local function findPairs(t, target)
				for key, value in pairs(t) do
					if value == target then
						return key
					end
				end
				return -1
			end
			return find({ 5, 6, 7 }, 7), find({ 5, 6, 7 }, 8), findPairs({ x = 1, y = 2 }, 2), findPairs({}, 1)
		]=],
	},
	{
		Name = "iteration/while-basic",
		Source = [=[
			local n, steps = 27, 0
			while n ~= 1 do
				if n % 2 == 0 then
					n = n // 2
				else
					n = 3 * n + 1
				end
				steps += 1
			end
			return steps
		]=],
	},
	{
		Name = "iteration/while-break-continue",
		Source = [=[
			local i, out = 0, {}
			while true do
				i += 1
				if i % 2 == 0 then
					continue
				end
				if i > 9 then
					break
				end
				out[#out + 1] = i
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/while-compound-conditions",
		Source = [=[
			local a, b, count = 0, 10, 0
			while a < 5 and b > 5 or count < 2 do
				a += 1
				b -= 1
				count += 1
			end
			return a, b, count
		]=],
	},
	{
		Name = "iteration/while-false-never-runs",
		Source = [=[
			local ran = false
			while false do
				ran = true
			end
			while nil do
				ran = true
			end
			return ran
		]=],
	},
	{
		Name = "iteration/while-closures-per-iteration",
		Source = [=[
			local functions, i = {}, 0
			while i < 3 do
				i += 1
				local captured = i * 10
				functions[i] = function()
					captured += 1
					return captured
				end
			end
			return functions[1](), functions[1](), functions[2](), functions[3]()
		]=],
	},
	{
		Name = "iteration/repeat-basic",
		Source = [=[
			local i, out = 0, {}
			repeat
				i += 1
				out[#out + 1] = i
			until i >= 4
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/repeat-runs-at-least-once",
		Source = [=[
			local count = 0
			repeat
				count += 1
			until true
			return count
		]=],
	},
	{
		Name = "iteration/repeat-local-visible-in-condition",
		Source = [=[
			local i, last = 0, nil
			repeat
				i += 1
				local doubled = i * 2
				last = doubled
			until doubled >= 8
			return i, last
		]=],
	},
	{
		Name = "iteration/repeat-continue",
		Source = [=[
			local i, out = 0, {}
			repeat
				i += 1
				if i == 2 then
					continue
				end
				out[#out + 1] = i
			until i >= 4
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/repeat-closure-captures-condition-local",
		Source = [=[
			local functions, i = {}, 0
			repeat
				i += 1
				local value = i
				functions[i] = function()
					return value
				end
			until value >= 3
			return functions[1](), functions[2](), functions[3]()
		]=],
	},
	{
		Name = "iteration/break-out-of-nested-while",
		Source = [=[
			local out = {}
			local i = 0
			while i < 3 do
				i += 1
				local j = 0
				while true do
					j += 1
					if j > i then
						break
					end
					out[#out + 1] = i * 10 + j
				end
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/mixed-loop-kinds",
		Source = [=[
			local total = 0
			for i = 1, 3 do
				local j = 0
				repeat
					j += 1
					for _, value in ipairs({ i, j }) do
						total += value
					end
				until j >= i
			end
			return total
		]=],
	},
	{
		Name = "iteration/loop-string-error-message",
		Source = [=[
			return pcall(function()
				local s = "abc"
				for k, v in s do
				end
			end)
		]=],
	},
	{
		Name = "iteration/loop-error-line-uncaught",
		Source = [=[
			local t = { 1, 2, 3 }
			for i = 1, 3 do
				local value = t[i]
				if i == 3 then
					local missing = nil
					return missing.field
				end
			end
		]=],
	},
	{
		Name = "iteration/for-step-error-line-uncaught",
		Source = [=[
			local step = 0
			local x = 1

			for i = 1, 10, step do
				x += i
			end
			return x
		]=],
	},
	{
		Name = "iteration/ipairs-large-array",
		Source = [=[
			local t = {}
			for i = 1, 600 do
				t[i] = i
			end
			local sum, count, last = 0, 0, 0
			for index, value in ipairs(t) do
				sum += value
				count += 1
				last = index
			end
			return sum, count, last
		]=],
	},
	{
		Name = "iteration/pairs-large-mixed-aggregate",
		Source = [=[
			local t = {}
			for i = 1, 400 do
				t[i] = i
				t["k" .. i] = i * 2
			end
			local arraySum, hashSum, count = 0, 0, 0
			for key, value in pairs(t) do
				count += 1
				if type(key) == "number" then
					arraySum += value
				else
					hashSum += value
				end
			end
			return arraySum, hashSum, count
		]=],
	},
	{
		Name = "iteration/pairs-array-with-holes",
		Source = [=[
			local t = { 1, 2, 3, 4, 5, 6 }
			t[2] = nil
			t[5] = nil
			local keys = {}
			for key in pairs(t) do
				keys[#keys + 1] = key
			end
			table.sort(keys)
			local viaNext = {}
			local key = next(t)
			while key ~= nil do
				viaNext[#viaNext + 1] = key
				key = next(t, key)
			end
			table.sort(viaNext)
			return table.concat(keys, ","), table.concat(viaNext, ",")
		]=],
	},
	{
		Name = "iteration/pairs-after-clear-and-refill",
		Source = [=[
			local t = { 1, 2, 3, a = 1, b = 2 }
			table.clear(t)
			local emptyCount = 0
			for _ in pairs(t) do
				emptyCount += 1
			end
			t[1] = "x"
			t.z = "y"
			local seen = {}
			for key, value in pairs(t) do
				seen[#seen + 1] = tostring(key) .. value
			end
			table.sort(seen)
			return emptyCount, table.concat(seen, ",")
		]=],
	},
	{
		Name = "iteration/generic-for-iterator-returns-table-values",
		Source = [=[
			local function entries()
				local list = { { id = 1 }, { id = 2 }, { id = 3 } }
				local index = 0
				return function()
					index += 1
					return list[index], index
				end
			end
			local ids = {}
			for entry, index in entries() do
				ids[#ids + 1] = entry.id * index
			end
			return table.concat(ids, ",")
		]=],
	},
	{
		Name = "iteration/numeric-for-with-large-register-pressure",
		Source = [=[
			local a1, a2, a3, a4, a5, a6, a7, a8, a9, a10 = 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
			local total = 0
			for i = a1, a10 do
				for j = i, a10, a2 do
					for k = j, a10, a3 do
						total += i * j * k
					end
				end
			end
			return total
		]=],
	},
	{
		Name = "iteration/for-loop-variable-types-after-coercion",
		Source = [=[
			local types = {}
			for i = "1", "2" do
				types[#types + 1] = type(i)
			end
			for i = 1, 2, "1" do
				types[#types + 1] = type(i)
			end
			return table.concat(types, ",")
		]=],
	},
	{
		Name = "iteration/generic-for-over-function-returning-closures",
		Source = [=[
			local function counter(limit)
				local n = 0
				return function()
					n += 1
					if n <= limit then
						return function()
							return n
						end
					end
				end
			end
			local out = {}
			for getter in counter(3) do
				out[#out + 1] = getter()
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/loops-with-pcall-and-error-inside-body",
		Source = [=[
			local log = {}
			for i = 1, 4 do
				local ok, err = pcall(function()
					for j = 1, 3 do
						if i * j == 6 then
							error("hit " .. i .. "," .. j, 0)
						end
					end
				end)
				log[#log + 1] = ok and "ok" or err
			end
			return table.concat(log, "|")
		]=],
	},
	{
		Name = "iteration/early-return-from-nested-loops-with-closures",
		Source = [=[
			local function search(grid, target)
				local captured
				for row = 1, #grid do
					for column = 1, #grid[row] do
						local value = grid[row][column]
						captured = function()
							return row, column
						end
						if value == target then
							return captured
						end
					end
				end
				return captured
			end
			local found = search({ { 1, 2 }, { 3, 4 } }, 3)
			local missing = search({ { 1, 2 }, { 3, 4 } }, 9)
			return found(), missing()
		]=],
	},
	{
		Name = "iteration/long-elseif-chain-first",
		Arguments = { 0 },
		Source = BranchChain,
	},
	{
		Name = "iteration/long-elseif-chain-middle",
		Arguments = { 125 },
		Source = BranchChain,
	},
	{
		Name = "iteration/long-elseif-chain-last",
		Arguments = { 250 },
		Source = BranchChain,
	},
	{
		Name = "iteration/long-elseif-chain-none",
		Arguments = { 999 },
		Source = BranchChain,
	},
	{
		Name = "iteration/ten-nested-loops",
		Source = [=[
			local count = 0
			for a = 1, 2 do
				for b = 1, 2 do
					for c = 1, 2 do
						for d = 1, 2 do
							for e = 1, 2 do
								for f = 1, 2 do
									for g = 1, 2 do
										for h = 1, 2 do
											for i = 1, 2 do
												for j = 1, 2 do
													count += a + j
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
			return count
		]=],
	},
	{
		Name = "iteration/nested-loop-kinds-with-continue-in-each",
		Source = [=[
			local out = {}
			for i = 1, 3 do
				if i == 2 then
					continue
				end
				local j = 0
				while j < 3 do
					j += 1
					if j == 2 then
						continue
					end
					local k = 0
					repeat
						k += 1
						if k == 1 then
							continue
						end
						for key, value in ipairs({ "x", "y", "z" }) do
							if key == 2 then
								continue
							end
							out[#out + 1] = i .. j .. k .. value
						end
					until k >= 2
				end
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/iterate-over-callable-table-as-table",
		Source = [=[
			local t = setmetatable({ 10, 20, 30 }, {
				__call = function()
					return nil
				end,
			})
			local out = {}
			for key, value in t do
				out[#out + 1] = key .. "=" .. value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/iterate-over-callable-proxy-errors-or-calls",
		Source = [=[
			local proxy = newproxy(true)
			local calls = 0
			getmetatable(proxy).__call = function()
				calls += 1
				return nil
			end
			return pcall(function()
				for _ in proxy do
				end
				return calls
			end)
		]=],
	},
	{
		Name = "iteration/iterate-over-function-with-extra-state-arguments",
		Source = [=[
			local function iterator(state, control)
				return nil
			end
			local ran = 0
			for value in iterator, "state", "control" do
				ran += 1
			end
			local function counter(limit, current)
				current += 1
				if current <= limit then
					return current, current * current
				end
			end
			local out = {}
			for index, square in counter, 3, 0 do
				out[#out + 1] = index .. ":" .. square
			end
			return ran, table.concat(out, ",")
		]=],
	},
	{
		Name = "iteration/uncaught-error-level-two-at-main-chunk",
		Source = [=[
			local x = 1

			error("level two at top", 2)
		]=],
	},
}

return Cases
