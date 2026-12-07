--!optimize 2
--!strict

--[[
	Coroutine cases: lifecycle, status transitions, value passing, yielding through calls, protected calls, metamethods, and iterators.
]]

const Types = require("../Types")

const Cases: { Types.Case } = {
	{
		Name = "coroutines/create-resume-yield-basic",
		Source = [=[
			local thread = coroutine.create(function(a, b)
				local c = coroutine.yield(a + b)
				local d = coroutine.yield(c * 2)
				return "done", d
			end)
			local r1 = table.pack(coroutine.resume(thread, 1, 2))
			local r2 = table.pack(coroutine.resume(thread, 10))
			local r3 = table.pack(coroutine.resume(thread, "last"))
			return r1.n, r1[1], r1[2], r2.n, r2[2], r3.n, r3[2], r3[3]
		]=],
	},
	{
		Name = "coroutines/status-transitions",
		Source = [=[
			local thread
			local statusInside
			thread = coroutine.create(function()
				statusInside = coroutine.status(thread)
				coroutine.yield()
			end)
			local before = coroutine.status(thread)
			coroutine.resume(thread)
			local suspended = coroutine.status(thread)
			coroutine.resume(thread)
			local dead = coroutine.status(thread)
			return before, statusInside, suspended, dead
		]=],
	},
	{
		Name = "coroutines/status-normal",
		Source = [=[
			local outer, inner
			local observed = {}
			inner = coroutine.create(function()
				observed[#observed + 1] = coroutine.status(outer)
				observed[#observed + 1] = coroutine.status(inner)
			end)
			outer = coroutine.create(function()
				coroutine.resume(inner)
				observed[#observed + 1] = coroutine.status(inner)
			end)
			coroutine.resume(outer)
			return table.concat(observed, ","), coroutine.status(outer)
		]=],
	},
	{
		Name = "coroutines/resume-forms-and-type",
		Source = [=[
			local thread = coroutine.create(function() end)
			local wrapped = coroutine.wrap(function() end)
			return type(thread), typeof(thread), type(wrapped), coroutine.resume(thread), coroutine.status(thread)
		]=],
	},
	{
		Name = "coroutines/resume-dead",
		Source = [=[
			local thread = coroutine.create(function()
				return 1
			end)
			local first = table.pack(coroutine.resume(thread))
			local second = table.pack(coroutine.resume(thread))
			local third = table.pack(coroutine.resume(thread))
			return first.n, first[1], first[2], second.n, second[1], second[2], third[2]
		]=],
	},
	{
		Name = "coroutines/resume-running-and-normal",
		Source = [=[
			local self, inner
			local results = {}
			self = coroutine.create(function()
				local ok, err = coroutine.resume(self)
				results[#results + 1] = tostring(ok) .. ":" .. tostring(err)
				inner = coroutine.create(function()
					local ok2, err2 = coroutine.resume(self)
					results[#results + 1] = tostring(ok2) .. ":" .. tostring(err2)
				end)
				coroutine.resume(inner)
			end)
			coroutine.resume(self)
			return table.concat(results, "|")
		]=],
	},
	{
		Name = "coroutines/resume-non-thread-errors",
		Source = [=[
			local a, b = pcall(coroutine.resume, 5)
			local c, d = pcall(coroutine.resume)
			local e, f = pcall(coroutine.create, 5)
			local g, h = pcall(coroutine.create)
			local i, j = pcall(coroutine.wrap, "x")
			local k, l = pcall(coroutine.status, nil)
			return a, b, c, d, e, f, g, h, i, j, k, l
		]=],
	},
	{
		Name = "coroutines/passing-values-both-ways",
		Source = [=[
			local thread = coroutine.create(function(...)
				local received = { ... }
				local a, b, c = coroutine.yield(#received, ...)
				local d = coroutine.yield(a, b, c)
				return d
			end)
			local r1 = table.pack(coroutine.resume(thread, "x", "y"))
			local r2 = table.pack(coroutine.resume(thread, 1, nil, 3))
			local r3 = table.pack(coroutine.resume(thread, "end"))
			return r1.n, r1[2], r1[3], r1[4], r2.n, r2[2], r2[3], r2[4], r3.n, r3[2]
		]=],
	},
	{
		Name = "coroutines/yield-and-resume-without-values",
		Source = [=[
			local thread = coroutine.create(function()
				local received = select("#", coroutine.yield())
				local more = select("#", coroutine.yield())
				return received, more
			end)
			local r1 = table.pack(coroutine.resume(thread))
			local r2 = table.pack(coroutine.resume(thread))
			local r3 = table.pack(coroutine.resume(thread, nil, nil))
			return r1.n, r2.n, r3.n, r3[2], r3[3]
		]=],
	},
	{
		Name = "coroutines/many-values-through-yield",
		Source = [=[
			local thread = coroutine.create(function(...)
				local back = { coroutine.yield(...) }
				return #back, select("#", ...)
			end)
			local values = {}
			for i = 1, 60 do
				values[i] = i
			end
			local r1 = table.pack(coroutine.resume(thread, table.unpack(values)))
			local r2 = table.pack(coroutine.resume(thread, table.unpack(values, 1, 40)))
			return r1.n, r1[61], r2.n, r2[2], r2[3]
		]=],
	},
	{
		Name = "coroutines/wrap-basic-and-generators",
		Source = [=[
			local counter = coroutine.wrap(function()
				for i = 1, 3 do
					coroutine.yield(i)
				end
				return "finished"
			end)
			return counter(), counter(), counter(), counter()
		]=],
	},
	{
		Name = "coroutines/wrap-dead-error",
		Source = [=[
			local wrapped = coroutine.wrap(function()
				return "once"
			end)
			local first = wrapped()
			local ok, err = pcall(wrapped)
			return first, ok, err
		]=],
	},
	{
		Name = "coroutines/wrap-passes-arguments",
		Source = [=[
			local wrapped = coroutine.wrap(function(a)
				local b = coroutine.yield(a * 2)
				local c = coroutine.yield(b * 2)
				return a + b + c
			end)
			return wrapped(1), wrapped(10), wrapped(100)
		]=],
	},
	{
		Name = "coroutines/wrap-nested",
		Source = [=[
			local outer = coroutine.wrap(function()
				local inner = coroutine.wrap(function()
					coroutine.yield("inner1")
					coroutine.yield("inner2")
				end)
				coroutine.yield("outer:" .. inner())
				coroutine.yield("outer:" .. inner())
			end)
			return outer(), outer()
		]=],
	},
	{
		Name = "coroutines/isyieldable-and-running",
		Source = [=[
			local mainYieldable = coroutine.isyieldable()
			local mainRunningCount = select("#", coroutine.running())
			local insideYieldable, insideRunning
			local thread = coroutine.create(function()
				insideYieldable = coroutine.isyieldable()
				insideRunning = coroutine.running()
			end)
			coroutine.resume(thread)
			return mainYieldable, mainRunningCount, insideYieldable, insideRunning == thread, type(insideRunning)
		]=],
	},
	{
		Name = "coroutines/running-inside-matches-created-thread",
		Source = [=[
			local threads = {}
			local matched = {}
			for i = 1, 3 do
				threads[i] = coroutine.create(function()
					matched[i] = coroutine.running() == threads[i]
					coroutine.yield()
				end)
				coroutine.resume(threads[i])
			end
			return matched[1], matched[2], matched[3], threads[1] == threads[2]
		]=],
	},
	{
		Name = "coroutines/close-suspended",
		Source = [=[
			local reached = false
			local thread = coroutine.create(function()
				coroutine.yield(1)
				reached = true
			end)
			coroutine.resume(thread)
			local ok, err = coroutine.close(thread)
			return ok, err, coroutine.status(thread), reached, coroutine.resume(thread)
		]=],
	},
	{
		Name = "coroutines/close-unstarted-and-dead",
		Source = [=[
			local fresh = coroutine.create(function() end)
			local finished = coroutine.create(function() end)
			coroutine.resume(finished)
			return coroutine.close(fresh), coroutine.status(fresh), coroutine.close(finished), coroutine.status(finished)
		]=],
	},
	{
		Name = "coroutines/close-errored-coroutine",
		Source = [=[
			local thread = coroutine.create(function()
				error("failure", 0)
			end)
			coroutine.resume(thread)
			local ok, err = coroutine.close(thread)
			return ok, err, coroutine.status(thread)
		]=],
	},
	{
		Name = "coroutines/close-running-errors",
		Source = [=[
			local thread
			thread = coroutine.create(function()
				return pcall(coroutine.close, thread)
			end)
			return coroutine.resume(thread)
		]=],
	},
	{
		Name = "coroutines/yield-through-nested-calls",
		Source = [=[
			local function level3(x)
				local back = coroutine.yield(x)
				return back + 1
			end
			local function level2(x)
				return level3(x * 2) + 10
			end
			local function level1(x)
				local r = level2(x + 1)
				return r + 100
			end
			local thread = coroutine.create(level1)
			local _, first = coroutine.resume(thread, 1)
			local _, last = coroutine.resume(thread, 5)
			return first, last, coroutine.status(thread)
		]=],
	},
	{
		Name = "coroutines/yield-in-recursion",
		Source = [=[
			local function walk(tree)
				if tree then
					walk(tree.left)
					coroutine.yield(tree.value)
					walk(tree.right)
				end
			end
			local tree = { value = 4, left = { value = 2, left = { value = 1 }, right = { value = 3 } }, right = { value = 6, left = { value = 5 }, right = { value = 7 } } }
			local out = {}
			for value in coroutine.wrap(function()
				walk(tree)
			end) do
				out[#out + 1] = value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "coroutines/yield-inside-pcall",
		Source = [=[
			local thread = coroutine.create(function()
				local ok, value = pcall(function()
					local received = coroutine.yield("from pcall")
					return received .. "!"
				end)
				local ok2, err = pcall(function()
					coroutine.yield("second")
					error("after resume", 0)
				end)
				return ok, value, ok2, err
			end)
			local _, y1 = coroutine.resume(thread)
			local _, y2 = coroutine.resume(thread, "hello")
			local results = table.pack(coroutine.resume(thread))
			return y1, y2, results.n, results[2], results[3], results[4], results[5]
		]=],
	},
	{
		Name = "coroutines/pcall-wrapping-yield-directly",
		Source = [=[
			local thread = coroutine.create(function()
				local ok, a, b = pcall(coroutine.yield, "direct")
				return ok, a, b
			end)
			local _, first = coroutine.resume(thread)
			local results = table.pack(coroutine.resume(thread, "x", "y"))
			return first, results.n, results[2], results[3], results[4]
		]=],
	},
	{
		Name = "coroutines/xpcall-with-yield-and-handler",
		Source = [=[
			local thread = coroutine.create(function()
				return xpcall(function()
					coroutine.yield("pause")
					error("boom", 0)
				end, function(message)
					return "handled " .. message
				end)
			end)
			local _, first = coroutine.resume(thread)
			local results = table.pack(coroutine.resume(thread))
			return first, results.n, results[2], results[3]
		]=],
	},
	{
		Name = "coroutines/yield-across-sort-comparator-errors",
		Source = [=[
			local thread = coroutine.create(function()
				local ok, err = pcall(table.sort, { 3, 2, 1 }, function(a, b)
					coroutine.yield()
					return a < b
				end)
				return ok, type(err)
			end)
			local results = table.pack(coroutine.resume(thread))
			return results.n, results[1], results[2], results[3]
		]=],
	},
	{
		Name = "coroutines/yield-inside-metamethods",
		Source = [=[
			local mt = {
				__index = function(_, key)
					return coroutine.yield("index " .. key)
				end,
				__add = function(a, b)
					return coroutine.yield("add")
				end,
				__call = function(self, x)
					return coroutine.yield("call " .. x)
				end,
				__concat = function()
					return coroutine.yield("concat")
				end,
				__eq = function()
					return coroutine.yield("eq")
				end,
				__lt = function()
					return coroutine.yield("lt")
				end,
				__len = function()
					return coroutine.yield("len")
				end,
			}
			local a, b = setmetatable({}, mt), setmetatable({}, mt)
			local thread = coroutine.create(function()
				local r1 = a.name
				local r2 = a + 1
				local r3 = a(5)
				local r4 = a .. "s"
				local r5 = a == b
				local r6 = a < b
				local r7 = #a
				return r1, r2, r3, r4, r5, r6, r7
			end)
			local log = {}
			local ok, value = coroutine.resume(thread)
			local feed = 0
			while coroutine.status(thread) == "suspended" do
				log[#log + 1] = tostring(value)
				feed += 1
				ok, value = coroutine.resume(thread, feed)
			end
			return table.concat(log, ","), ok, value
		]=],
	},
	{
		Name = "coroutines/yield-inside-newindex-metamethod",
		Source = [=[
			local store = {}
			local t = setmetatable({}, {
				__newindex = function(_, key, value)
					store[key] = coroutine.yield("set " .. key)
				end,
			})
			local thread = coroutine.create(function()
				t.a = 1
				t.b = 2
				return "done"
			end)
			local _, y1 = coroutine.resume(thread)
			local _, y2 = coroutine.resume(thread, "A")
			local _, final = coroutine.resume(thread, "B")
			return y1, y2, final, store.a, store.b
		]=],
	},
	{
		Name = "coroutines/yield-inside-iterator",
		Source = [=[
			local thread = coroutine.create(function()
				local function iterator(_, control)
					local fed = coroutine.yield("iterating " .. control)
					if control < 3 then
						return control + 1, fed
					end
				end
				local collected = {}
				for index, fed in iterator, nil, 0 do
					collected[#collected + 1] = index .. "=" .. tostring(fed)
				end
				return table.concat(collected, ",")
			end)
			local log = {}
			local ok, value = coroutine.resume(thread)
			while coroutine.status(thread) == "suspended" do
				log[#log + 1] = value
				ok, value = coroutine.resume(thread, "v" .. #log)
			end
			return table.concat(log, ";"), value
		]=],
	},
	{
		Name = "coroutines/generator-fibonacci",
		Source = [=[
			local function fibonacci(limit)
				return coroutine.wrap(function()
					local a, b = 0, 1
					for _ = 1, limit do
						coroutine.yield(a)
						a, b = b, a + b
					end
				end)
			end
			local out = {}
			for value in fibonacci(15) do
				out[#out + 1] = value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "coroutines/permutation-generator",
		Source = [=[
			local function permute(items, count)
				count = count or #items
				if count <= 1 then
					coroutine.yield(items)
				else
					for i = 1, count do
						items[count], items[i] = items[i], items[count]
						permute(items, count - 1)
						items[count], items[i] = items[i], items[count]
					end
				end
			end
			local results = {}
			for permutation in coroutine.wrap(function()
				permute({ "a", "b", "c" })
			end) do
				results[#results + 1] = table.concat(permutation)
			end
			table.sort(results)
			return table.concat(results, ","), #results
		]=],
	},
	{
		Name = "coroutines/producer-consumer-pipeline",
		Source = [=[
			local function producer()
				return coroutine.create(function()
					for i = 1, 5 do
						coroutine.yield(i)
					end
				end)
			end
			local function filter(source)
				return coroutine.create(function()
					while true do
						local ok, value = coroutine.resume(source)
						if not value then
							return
						end
						if value % 2 == 1 then
							coroutine.yield(value * 10)
						end
					end
				end)
			end
			local pipeline = filter(producer())
			local out = {}
			while true do
				local ok, value = coroutine.resume(pipeline)
				if not value then
					break
				end
				out[#out + 1] = value
			end
			return table.concat(out, ","), coroutine.status(pipeline)
		]=],
	},
	{
		Name = "coroutines/round-robin-scheduler",
		Source = [=[
			local log = {}
			local tasks = {}
			for id = 1, 3 do
				tasks[id] = coroutine.create(function()
					for step = 1, id do
						log[#log + 1] = id .. ":" .. step
						coroutine.yield()
					end
				end)
			end
			local alive = true
			while alive do
				alive = false
				for _, task in ipairs(tasks) do
					if coroutine.status(task) == "suspended" then
						coroutine.resume(task)
						alive = true
					end
				end
			end
			return table.concat(log, ","), coroutine.status(tasks[1]), coroutine.status(tasks[3])
		]=],
	},
	{
		Name = "coroutines/many-coroutines-alive-together",
		Source = [=[
			local threads = {}
			for i = 1, 100 do
				threads[i] = coroutine.create(function(start)
					local value = start
					while true do
						value += i
						value = coroutine.yield(value)
					end
				end)
			end
			local sum = 0
			for round = 1, 3 do
				for i = 1, 100 do
					local _, value = coroutine.resume(threads[i], round)
					sum += value
				end
			end
			return sum
		]=],
	},
	{
		Name = "coroutines/nested-resume-depth",
		Source = [=[
			local function nest(depth)
				if depth == 0 then
					return 0
				end
				local thread = coroutine.create(nest)
				local ok, value = coroutine.resume(thread, depth - 1)
				return value + 1
			end
			return nest(30)
		]=],
	},
	{
		Name = "coroutines/error-in-coroutine-resume-result",
		Source = [=[
			local thread = coroutine.create(function()
				coroutine.yield("before")
				error({ code = 3 })
			end)
			local ok1, v1 = coroutine.resume(thread)
			local ok2, v2 = coroutine.resume(thread)
			return ok1, v1, ok2, type(v2), v2.code, coroutine.status(thread)
		]=],
	},
	{
		Name = "coroutines/error-with-string-in-coroutine",
		Source = [=[
			local thread = coroutine.create(function()
				local x = nil
				return x + 1
			end)
			local ok, err = coroutine.resume(thread)
			return ok, err, coroutine.status(thread)
		]=],
	},
	{
		Name = "coroutines/wrap-error-propagation-through-pcall",
		Source = [=[
			local wrapped = coroutine.wrap(function()
				coroutine.yield("a")
				error("failed after yield", 0)
			end)
			local first = wrapped()
			local ok, err = pcall(wrapped)
			local ok2, err2 = pcall(wrapped)
			return first, ok, err, ok2, err2
		]=],
	},
	{
		Name = "coroutines/wrap-error-from-runtime-error",
		Source = [=[
			local wrapped = coroutine.wrap(function()
				local t = nil
				return t.field
			end)
			return pcall(wrapped)
		]=],
	},
	{
		Name = "coroutines/coroutine-with-closures-and-upvalues",
		Source = [=[
			local function makeCounter()
				local count = 0
				return coroutine.wrap(function()
					while true do
						count += 1
						coroutine.yield(count)
					end
				end), function()
					return count
				end
			end
			local next, peek = makeCounter()
			next()
			next()
			return next(), peek()
		]=],
	},
	{
		Name = "coroutines/coroutine-captures-loop-variables",
		Source = [=[
			local threads = {}
			for i = 1, 3 do
				threads[i] = coroutine.wrap(function()
					coroutine.yield(i)
					coroutine.yield(i * 10)
				end)
			end
			return threads[1](), threads[2](), threads[3](), threads[1](), threads[3]()
		]=],
	},
	{
		Name = "coroutines/coroutine-as-iterator-with-state",
		Source = [=[
			local function chunks(text, size)
				return coroutine.wrap(function()
					for position = 1, #text, size do
						coroutine.yield(position, text:sub(position, position + size - 1))
					end
				end)
			end
			local out = {}
			for position, chunk in chunks("abcdefgh", 3) do
				out[#out + 1] = position .. ":" .. chunk
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "coroutines/resume-from-inside-pcall-and-error-handling",
		Source = [=[
			local thread = coroutine.create(function(x)
				if x == "fail" then
					error("requested failure", 0)
				end
				return "ok " .. x
			end)
			local ok, a, b = pcall(coroutine.resume, thread, "fail")
			local second = table.pack(pcall(coroutine.resume, coroutine.create(function(x) return x end), "fine"))
			return ok, a, b, second.n, second[1], second[2], second[3]
		]=],
	},
	{
		Name = "coroutines/resume-passes-initial-arguments-only-once",
		Source = [=[
			local thread = coroutine.create(function(a, b)
				local c = coroutine.yield(a, b)
				return a, b, c
			end)
			local r1 = table.pack(coroutine.resume(thread, 1, 2))
			local r2 = table.pack(coroutine.resume(thread, 99, 98))
			return r1.n, r1[2], r1[3], r2.n, r2[2], r2[3], r2[4]
		]=],
	},
	{
		Name = "coroutines/vararg-function-as-coroutine-body",
		Source = [=[
			local thread = coroutine.create(function(...)
				local count = select("#", ...)
				local reply = coroutine.yield(count, ...)
				return count, reply
			end)
			local r1 = table.pack(coroutine.resume(thread, nil, nil, 3))
			local r2 = table.pack(coroutine.resume(thread, "r"))
			return r1.n, r1[2], r1[5], r2.n, r2[2], r2[3]
		]=],
	},
	{
		Name = "coroutines/builtin-function-as-coroutine-body",
		Source = [=[
			local thread = coroutine.create(math.max)
			local r1 = table.pack(coroutine.resume(thread, 3, 9, 4))
			local failing = coroutine.create(string.rep)
			local r2 = table.pack(coroutine.resume(failing))
			return r1.n, r1[1], r1[2], coroutine.status(thread), r2[1], r2[2], coroutine.status(failing)
		]=],
	},
	{
		Name = "coroutines/yield-in-loop-with-break-and-closures",
		Source = [=[
			local captured = {}
			local thread = coroutine.wrap(function()
				for i = 1, 10 do
					local v = i * 2
					captured[i] = function()
						return v
					end
					if coroutine.yield(i) == "stop" then
						break
					end
				end
				return "stopped"
			end)
			local a = thread()
			local b = thread("go")
			local c = thread("stop")
			return a, b, c, captured[1](), captured[2](), captured[3](), captured[4]
		]=],
	},
	{
		Name = "coroutines/table-sort-comparator-error-inside-coroutine",
		Source = [=[
			local thread = coroutine.create(function()
				local t = { 3, 1, 2 }
				table.sort(t, function(a, b)
					return a > b
				end)
				return table.concat(t, ",")
			end)
			return coroutine.resume(thread)
		]=],
	},
	{
		Name = "coroutines/uncaught-resume-dead-wrap-line",
		Source = [=[
			local wrapped = coroutine.wrap(function() end)
			wrapped()

			wrapped()
		]=],
	},
	{
		Name = "coroutines/yield-from-deeply-nested-pcall",
		Source = [=[
			local thread = coroutine.create(function()
				local ok1, v1 = pcall(function()
					local ok2, v2 = pcall(function()
						local ok3, v3 = pcall(function()
							local received = coroutine.yield("deep")
							error("failed " .. received, 0)
						end)
						return ok3, v3
					end)
					return ok2, v2
				end)
				return ok1, v1
			end)
			local _, y = coroutine.resume(thread)
			local results = table.pack(coroutine.resume(thread, "now"))
			return y, results.n, results[2], results[3], results[4]
		]=],
	},
	{
		Name = "coroutines/wrap-generators-nested-three-deep",
		Source = [=[
			local function numbers(n)
				return coroutine.wrap(function()
					for i = 1, n do
						coroutine.yield(i)
					end
				end)
			end
			local function squares(source)
				return coroutine.wrap(function()
					for value in source do
						coroutine.yield(value * value)
					end
				end)
			end
			local function evens(source)
				return coroutine.wrap(function()
					for value in source do
						if value % 2 == 0 then
							coroutine.yield(value)
						end
					end
				end)
			end
			local out = {}
			for value in evens(squares(numbers(10))) do
				out[#out + 1] = value
			end
			return table.concat(out, ",")
		]=],
	},
	{
		Name = "coroutines/isyieldable-in-pcall-and-metamethod",
		Source = [=[
			local t = setmetatable({}, {
				__index = function()
					return coroutine.isyieldable()
				end,
			})
			local thread = coroutine.create(function()
				local inPcall
				pcall(function()
					inPcall = coroutine.isyieldable()
				end)
				local inSort
				table.sort({ 2, 1 }, function(a, b)
					inSort = coroutine.isyieldable()
					return a < b
				end)
				return inPcall, t.x, inSort
			end)
			return coroutine.resume(thread)
		]=],
	},
	{
		Name = "coroutines/resume-with-error-object-mid-yield-in-pcall",
		Source = [=[
			local payload = { id = 5 }
			local thread = coroutine.create(function()
				local ok, err = pcall(function()
					coroutine.yield(1)
					error(payload)
				end)
				return ok, err == payload
			end)
			coroutine.resume(thread)
			return coroutine.resume(thread)
		]=],
	},
	{
		Name = "coroutines/coroutine-calling-function-defined-outside-with-upvalues",
		Source = [=[
			local log = {}
			local function record(value)
				log[#log + 1] = value
			end
			local threads = {}
			for i = 1, 3 do
				threads[i] = coroutine.create(function()
					record("start " .. i)
					coroutine.yield()
					record("end " .. i)
				end)
			end
			for i = 1, 3 do
				coroutine.resume(threads[i])
			end
			for i = 3, 1, -1 do
				coroutine.resume(threads[i])
			end
			return table.concat(log, ",")
		]=],
	},
	{
		Name = "coroutines/yield-in-expression-contexts",
		Source = [=[
			local thread = coroutine.create(function()
				local sum = coroutine.yield("a") + coroutine.yield("b")
				local text = "x" .. coroutine.yield("c") .. "y"
				local t = { coroutine.yield("d"), coroutine.yield("e") }
				local cond = coroutine.yield("f") and "yes" or "no"
				return sum, text, #t, t[1], t[2], cond
			end)
			local log = {}
			local ok, value = coroutine.resume(thread)
			local feeds = { 10, 20, "mid", "one", "two", false }
			local index = 0
			while coroutine.status(thread) == "suspended" do
				log[#log + 1] = tostring(value)
				index += 1
				ok, value = coroutine.resume(thread, feeds[index])
			end
			local results = table.pack(coroutine.resume(thread))
			return table.concat(log, ","), ok, value
		]=],
	},
	{
		Name = "coroutines/yield-inside-numeric-and-generic-for-bodies",
		Source = [=[
			local thread = coroutine.wrap(function()
				for i = 1, 3 do
					coroutine.yield("n" .. i)
				end
				for index, value in ipairs({ "a", "b" }) do
					coroutine.yield("g" .. index .. value)
				end
				for key, value in pairs({ only = 1 }) do
					coroutine.yield("p" .. key .. value)
				end
				local i = 0
				while i < 2 do
					i += 1
					coroutine.yield("w" .. i)
				end
				repeat
					i -= 1
					coroutine.yield("r" .. i)
				until i == 0
				return "done"
			end)
			local out = {}
			for _ = 1, 11 do
				out[#out + 1] = thread()
			end
			return table.concat(out, ",")
		]=],
	},
}

return Cases
