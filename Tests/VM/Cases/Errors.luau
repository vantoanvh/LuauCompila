--!optimize 2
--!strict

--[[
	Runtime error messages and error lines for every failing operation, plus error propagation through pcall, xpcall, metamethods, and coroutines.

	Design Notes
		Caught messages lose their position prefix during normalization, so lines are checked by cases that end in an uncaught error.
		Uncaught error cases keep the failing statement in the main chunk because the harness reads the outermost wrapper line from Fiu errors.
]]

const Types = require("../Types")

const Cases: { Types.Case } = {
	{
		Name = "errors/index-nil-forms",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local nilLocal, tbl = nil, {}
			return try(function()
				return nilLocal.x
			end), try(function()
				return nilLocal[1]
			end), try(function()
				return nilLocal["key"]
			end), try(function()
				local k = "dyn"
				return nilLocal[k]
			end), try(function()
				return tbl.a.b
			end), try(function()
				return undefinedGlobal.x
			end), try(function()
				return tbl.a[1]
			end)
		]=],
	},
	{
		Name = "errors/index-non-table-types",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local number, boolean, fn = 1, true, function() end
			return try(function()
				return number.x
			end), try(function()
				return boolean.x
			end), try(function()
				return fn.x
			end), try(function()
				return number[1]
			end), try(function()
				return boolean[true]
			end), try(function()
				return fn[{}]
			end)
		]=],
	},
	{
		Name = "errors/newindex-non-table-types",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local nothing, number, boolean = nil, 1, true
			return try(function()
				nothing.x = 1
			end), try(function()
				number[1] = 1
			end), try(function()
				boolean.field = 1
			end), try(function()
				local k = "dyn"
				nothing[k] = 1
			end)
		]=],
	},
	{
		Name = "errors/call-non-function-forms",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local nothing, number, text, tbl = nil, 1, "s", {}
			return try(function()
				nothing()
			end), try(function()
				number()
			end), try(function()
				text()
			end), try(function()
				tbl()
			end), try(function()
				tbl.field()
			end), try(function()
				tbl:method()
			end), try(function()
				undefinedFunction()
			end), try(function()
				(nil)()
			end)
		]=],
	},
	{
		Name = "errors/arithmetic-on-non-numbers",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local nothing, tbl, text, boolean, fn = nil, {}, "abc", true, function() end
			return try(function()
				return nothing + 1
			end), try(function()
				return 1 + nothing
			end), try(function()
				return tbl - 1
			end), try(function()
				return text * 2
			end), try(function()
				return boolean / 2
			end), try(function()
				return fn % 2
			end), try(function()
				return nothing ^ 2
			end), try(function()
				return tbl // 2
			end)
		]=],
	},
	{
		Name = "errors/arithmetic-register-and-constant-forms",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local x, y = nil, {}
			return try(function()
				return x + x
			end), try(function()
				return x + y
			end), try(function()
				return 5 - x
			end), try(function()
				return x - 5
			end), try(function()
				return 2 * y
			end), try(function()
				return y * 2
			end), try(function()
				return 2 / x
			end), try(function()
				return x / 2
			end), try(function()
				return 3 % y
			end), try(function()
				return y % 3
			end), try(function()
				return 2 ^ x
			end), try(function()
				return x ^ 2
			end), try(function()
				return 7 // y
			end), try(function()
				return y // 7
			end)
		]=],
	},
	{
		Name = "errors/arithmetic-on-strings",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return ok, err
			end
			local a, b = try(function()
				return "abc" + 1
			end)
			local c, d = try(function()
				return "10" + 5
			end)
			local e, f = try(function()
				return "0x10" * 2
			end)
			local g, h = try(function()
				return "1e1" - 1
			end)
			local i, j = try(function()
				return {} + "1"
			end)
			local k, l = try(function()
				return "5" // "2"
			end)
			local m, n = try(function()
				return "" + 1
			end)
			return a, b, c, d, e, f, g, h, i, j, k, l, m, n
		]=],
	},
	{
		Name = "errors/unary-minus-errors",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return ok, err
			end
			local nothing, tbl, text = nil, {}, "abc"
			local a, b = try(function()
				return -nothing
			end)
			local c, d = try(function()
				return -tbl
			end)
			local e, f = try(function()
				return -text
			end)
			local g, h = try(function()
				return -"5"
			end)
			return a, b, c, d, e, f, g, h
		]=],
	},
	{
		Name = "errors/division-by-zero-values",
		Source = [=[
			local zero = 0
			return 1 / zero, -1 / zero, 0 / zero ~= 0 / zero, 1 // zero, -1 // zero, 5 % zero ~= 5 % zero, 5 // 0.5, -5 % 3, 5 % -3, 5.5 % 2
		]=],
	},
	{
		Name = "errors/compare-mismatched-types",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local nothing, tbl, text = nil, {}, "s"
			return try(function()
				return 1 < text
			end), try(function()
				return text < 1
			end), try(function()
				return nothing < 1
			end), try(function()
				return 1 <= nothing
			end), try(function()
				return tbl < tbl
			end), try(function()
				return tbl <= {}
			end), try(function()
				return true < false
			end), try(function()
				return tbl > 1
			end), try(function()
				return nothing >= nothing
			end)
		]=],
	},
	{
		Name = "errors/compare-register-and-constant-forms",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local x = "text"
			return try(function()
				return x < 5
			end), try(function()
				return 5 < x
			end), try(function()
				return x <= 5
			end), try(function()
				return 5 <= x
			end), try(function()
				return x > 5
			end), try(function()
				return 5 >= x
			end)
		]=],
	},
	{
		Name = "errors/equality-never-errors",
		Source = [=[
			local tbl = {}
			return 1 == "1", tbl == 1, nil == false, tbl ~= {}, print == nil, "a" == "a", 0 == -0, 1 == 1.0
		]=],
	},
	{
		Name = "errors/concat-errors",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local nothing, tbl, boolean = nil, {}, true
			return try(function()
				return "a" .. nothing
			end), try(function()
				return nothing .. "a"
			end), try(function()
				return "a" .. tbl
			end), try(function()
				return boolean .. "a"
			end), try(function()
				return 1 .. nothing
			end), try(function()
				return "a" .. "b" .. nothing .. "c"
			end), try(function()
				return "a" .. 1 .. 2.5 .. "b"
			end)
		]=],
	},
	{
		Name = "errors/length-errors",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local nothing, number, boolean, fn = nil, 1, true, function() end
			return try(function()
				return #nothing
			end), try(function()
				return #number
			end), try(function()
				return #boolean
			end), try(function()
				return #fn
			end)
		]=],
	},
	{
		Name = "errors/for-loop-errors",
		Source = [=[
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			local nothing, tbl = nil, {}
			return try(function()
				for i = nothing, 1 do
				end
			end), try(function()
				for i = 1, tbl do
				end
			end), try(function()
				for i = 1, 2, "x" do
				end
			end), try(function()
				for i = 1, 2, 0 do
				end
			end), try(function()
				for k in nothing do
				end
			end), try(function()
				for k in 5 do
				end
			end)
		]=],
	},
	{
		Name = "errors/library-argument-errors",
		Source = [=[
			local function try(f, ...)
				local ok, err = pcall(f, ...)
				return err
			end
			return try(math.floor, {}), try(math.floor), try(string.rep, "x", {}), try(string.rep), try(setmetatable, 1, {}), try(setmetatable, {}, 1), try(tostring), try(tonumber), try(table.concat, 5), try(string.sub), try(("x").bad)
		]=],
	},
	{
		Name = "errors/error-string-values",
		Source = [=[
			local ok1, e1 = pcall(error, "plain")
			local ok2, e2 = pcall(error, "no position", 0)
			local ok3, e3 = pcall(function()
				error("with position")
			end)
			local ok4, e4 = pcall(function()
				error("with position again", 1)
			end)
			local ok5, e5 = pcall(function()
				error("")
			end)
			local ok6, e6 = pcall(function()
				error("multi\nline")
			end)
			return ok1, e1, ok2, e2, ok3, e3, ok4, e4, ok5, e5, ok6, e6
		]=],
	},
	{
		Name = "errors/error-non-string-values",
		Source = [=[
			local tbl = { code = 1 }
			local ok1, e1 = pcall(error, tbl)
			local ok2, e2 = pcall(error, nil)
			local ok3, e3 = pcall(error, 7)
			local ok4, e4 = pcall(error, false)
			local ok5, e5 = pcall(function()
				error(7.5, 2)
			end)
			local ok6, e6 = pcall(error, tbl, 2)
			return ok1, e1 == tbl, ok2, e2, ok3, e3, ok4, e4, ok5, e5, ok6, e6 == tbl
		]=],
	},
	{
		Name = "errors/error-levels-from-nested-calls",
		Source = [=[
			local function raise(level)
				error("raised", level)
			end
			local function middle(level)
				raise(level)
			end
			local function outer(level)
				middle(level)
			end
			local results = {}
			for level = 0, 4 do
				local ok, err = pcall(outer, level)
				results[#results + 1] = tostring(err)
			end
			return table.concat(results, " | ")
		]=],
	},
	{
		Name = "errors/error-table-with-tostring",
		Source = [=[
			local err = setmetatable({}, {
				__tostring = function()
					return "custom error"
				end,
			})
			local ok, caught = pcall(error, err)
			return ok, caught == err, tostring(caught)
		]=],
	},
	{
		Name = "errors/assert-messages",
		Source = [=[
			local ok1, e1 = pcall(assert, false)
			local ok2, e2 = pcall(assert, nil)
			local ok3, e3 = pcall(assert, false, "with message")
			local ok4, e4 = pcall(assert, nil, 5)
			local ok5, e5 = pcall(function()
				assert(1 == 2, "comparison failed")
			end)
			local ok6, e6 = pcall(function()
				assert(false, "")
			end)
			return ok1, e1, ok2, e2, ok3, e3, ok4, e4, ok5, e5, ok6, e6
		]=],
	},
	{
		Name = "errors/assert-passes-all-values",
		Source = [=[
			return assert(1, "message", nil), select("#", assert(true, nil, nil)), assert("value")
		]=],
	},
	{
		Name = "errors/pcall-returns-and-state",
		Source = [=[
			local state = 0
			local function risky(shouldFail)
				state += 1
				if shouldFail then
					error("fail " .. state, 0)
				end
				return "ok " .. state
			end
			return pcall(risky, false), pcall(risky, true), pcall(risky, false), state
		]=],
	},
	{
		Name = "errors/nested-pcall-layers",
		Source = [=[
			local log = {}
			local ok, err = pcall(function()
				local ok2, err2 = pcall(function()
					local ok3, err3 = pcall(function()
						error("deepest", 0)
					end)
					log[#log + 1] = "3:" .. tostring(err3)
					error("middle", 0)
				end)
				log[#log + 1] = "2:" .. tostring(err2)
				error("outer", 0)
			end)
			log[#log + 1] = "1:" .. tostring(err)
			return table.concat(log, ",")
		]=],
	},
	{
		Name = "errors/rethrow-with-and-without-level",
		Source = [=[
			local ok, err = pcall(function()
				local innerOk, innerErr = pcall(function()
					error("original")
				end)
				error(innerErr)
			end)
			local ok2, err2 = pcall(function()
				local innerOk, innerErr = pcall(function()
					error("original")
				end)
				error(innerErr, 0)
			end)
			return err, err2
		]=],
	},
	{
		Name = "errors/error-in-index-metamethod",
		Source = [=[
			local t = setmetatable({}, {
				__index = function(_, key)
					error("no field " .. key, 0)
				end,
			})
			local ok, err = pcall(function()
				return t.missing
			end)
			local ok2, err2 = pcall(function()
				return t.other
			end)
			return ok, err, ok2, err2
		]=],
	},
	{
		Name = "errors/error-in-newindex-metamethod",
		Source = [=[
			local t = setmetatable({}, {
				__newindex = function(_, key, value)
					error("read only: " .. key, 0)
				end,
			})
			return pcall(function()
				t.x = 1
			end)
		]=],
	},
	{
		Name = "errors/error-in-arithmetic-metamethod",
		Source = [=[
			local mt = {
				__add = function()
					error("cannot add", 0)
				end,
				__unm = function()
					error("cannot negate", 0)
				end,
				__concat = function()
					error("cannot concat", 0)
				end,
				__len = function()
					error("no length", 0)
				end,
				__lt = function()
					error("no less than", 0)
				end,
				__call = function()
					error("no call", 0)
				end,
			}
			local t = setmetatable({}, mt)
			local function try(f)
				local ok, err = pcall(f)
				return err
			end
			return try(function()
				return t + 1
			end), try(function()
				return -t
			end), try(function()
				return t .. "x"
			end), try(function()
				return #t
			end), try(function()
				return t < t
			end), try(function()
				return t()
			end)
		]=],
	},
	{
		Name = "errors/error-in-tostring-metamethod",
		Source = [=[
			local t = setmetatable({}, {
				__tostring = function()
					error("tostring failed", 0)
				end,
			})
			local t2 = setmetatable({}, {
				__tostring = function()
					return 5
				end,
			})
			local ok1, e1 = pcall(tostring, t)
			local ok2, e2 = pcall(tostring, t2)
			return ok1, e1, ok2, e2
		]=],
	},
	{
		Name = "errors/error-in-eq-metamethod",
		Source = [=[
			local mt = {
				__eq = function()
					error("eq failed", 0)
				end,
			}
			local a, b = setmetatable({}, mt), setmetatable({}, mt)
			return pcall(function()
				return a == b
			end)
		]=],
	},
	{
		Name = "errors/xpcall-handler-receives-original-message",
		Source = [=[
			local messages = {}
			local function handler(message)
				messages[#messages + 1] = tostring(message)
				return message
			end
			local a, b = xpcall(function()
				error("string error", 0)
			end, handler)
			local c, d = xpcall(function()
				local t = nil
				return t.field
			end, handler)
			local e, f = xpcall(function()
				return 1 + nil
			end, handler)
			local g, h = xpcall(function()
				error(nil)
			end, handler)
			return a, b, c, d, e, f, g, h, table.concat(messages, " | ")
		]=],
	},
	{
		Name = "errors/xpcall-handler-return-value-replaces-error",
		Source = [=[
			local ok, result = xpcall(function()
				error("original", 0)
			end, function(message)
				return { wrapped = message }
			end)
			return ok, result.wrapped
		]=],
	},
	{
		Name = "errors/xpcall-handler-not-called-on-success",
		Source = [=[
			local called = false
			local ok, a, b = xpcall(function()
				return 1, 2
			end, function()
				called = true
			end)
			return ok, a, b, called
		]=],
	},
	{
		Name = "errors/xpcall-error-in-metamethod",
		Source = [=[
			local t = setmetatable({}, {
				__index = function(_, key)
					error("index " .. key, 0)
				end,
			})
			return xpcall(function()
				return t.name
			end, function(message)
				return "handled " .. message
			end)
		]=],
	},
	{
		Name = "errors/error-inside-coroutine",
		Source = [=[
			local thread = coroutine.create(function()
				coroutine.yield(1)
				error("inside coroutine", 0)
			end)
			local ok1, v1 = coroutine.resume(thread)
			local ok2, v2 = coroutine.resume(thread)
			local ok3, v3 = coroutine.resume(thread)
			return ok1, v1, ok2, v2, ok3, v3, coroutine.status(thread)
		]=],
	},
	{
		Name = "errors/runtime-error-inside-coroutine",
		Source = [=[
			local thread = coroutine.create(function()
				local t = nil
				return t.field
			end)
			local ok, err = coroutine.resume(thread)
			return ok, err, coroutine.status(thread)
		]=],
	},
	{
		Name = "errors/coroutine-wrap-error-propagates",
		Source = [=[
			local wrapped = coroutine.wrap(function()
				error("wrapped failure", 0)
			end)
			local ok, err = pcall(wrapped)
			local ok2, err2 = pcall(wrapped)
			return ok, err, ok2, err2
		]=],
	},
	{
		Name = "errors/coroutine-error-table-identity",
		Source = [=[
			local payload = { code = 9 }
			local thread = coroutine.create(function()
				error(payload)
			end)
			local ok, err = coroutine.resume(thread)
			local ok2, err2 = pcall(coroutine.wrap(function()
				error(payload)
			end))
			return ok, err == payload, ok2, err2 == payload
		]=],
	},
	{
		Name = "errors/pcall-inside-coroutine-catches",
		Source = [=[
			local thread = coroutine.create(function()
				local ok, err = pcall(function()
					coroutine.yield("yielded inside pcall")
					error("after yield", 0)
				end)
				coroutine.yield(tostring(ok) .. ":" .. err)
				return "finished"
			end)
			local r1 = select(2, coroutine.resume(thread))
			local r2 = select(2, coroutine.resume(thread))
			local r3 = select(2, coroutine.resume(thread))
			return r1, r2, r3
		]=],
	},
	{
		Name = "errors/error-after-caught-error-in-loop",
		Source = [=[
			local log = {}
			for i = 1, 5 do
				local ok, err = pcall(function()
					if i % 2 == 0 then
						error("even " .. i, 0)
					end
					return i
				end)
				log[#log + 1] = tostring(err)
			end
			return table.concat(log, ",")
		]=],
	},
	{
		Name = "errors/uncaught-index-nil-line",
		Source = [=[
			local config = {
				name = "x",
			}

			local value = config.name
			local missing = config.nested.value
			return value, missing
		]=],
	},
	{
		Name = "errors/uncaught-call-nil-line",
		Source = [=[
			local t = {}
			local a = 1


			t.run(a)
		]=],
	},
	{
		Name = "errors/uncaught-arithmetic-line",
		Source = [=[
			local a = 1
			local b

			local c = a + 1
			local d = c * b
			return d
		]=],
	},
	{
		Name = "errors/uncaught-compare-line",
		Source = [=[
			local a = 1
			local b = "2"

			if a < b then
				return true
			end
			return false
		]=],
	},
	{
		Name = "errors/uncaught-concat-line",
		Source = [=[
			local name = "world"
			local greeting = "hello " .. name

			local broken = greeting .. nil
			return broken
		]=],
	},
	{
		Name = "errors/uncaught-length-line",
		Source = [=[
			local list = { 1, 2, 3 }
			local n = #list
			local m = #n
			return m
		]=],
	},
	{
		Name = "errors/uncaught-for-limit-line",
		Source = [=[
			local limit = nil

			for i = 1, limit do
				local x = i
			end
		]=],
	},
	{
		Name = "errors/uncaught-for-iterate-line",
		Source = [=[
			local count = 0

			for index, value in 5 do
				count += 1
			end
			return count
		]=],
	},
	{
		Name = "errors/uncaught-error-call-line",
		Source = [=[
			local value = 5

			if value > 3 then
				error("value too large: " .. value)
			end
		]=],
	},
	{
		Name = "errors/uncaught-error-level-zero",
		Source = [=[
			local x = 1

			error("no position here", 0)
		]=],
	},
	{
		Name = "errors/uncaught-error-number-value",
		Source = [=[
			local x = 1

			error(404)
		]=],
	},
	{
		Name = "errors/uncaught-error-nil-value",
		Source = [=[
			local x = 1

			error(nil)
		]=],
	},
	{
		Name = "errors/uncaught-assert-message-line",
		Source = [=[
			local x = 1

			assert(x == 2, "x must be two")
		]=],
	},
	{
		Name = "errors/uncaught-assert-no-message",
		Source = [=[
			local x = 1

			assert(false)
		]=],
	},
	{
		Name = "errors/uncaught-multiline-expression-line",
		Source = [=[
			local a = 1
			local b = nil
			local c = a
				+ 2
				+ b
			return c
		]=],
	},
	{
		Name = "errors/uncaught-multiline-call-arguments-line",
		Source = [=[
			local function add(a, b)
				return a + b
			end
			local t = {}
			local r = add(
				1,
				t.missing.field
			)
			return r
		]=],
	},
	{
		Name = "errors/uncaught-error-in-builtin-argument-line",
		Source = [=[
			local x = 1

			local y = math.floor({})
			return y
		]=],
	},
	{
		Name = "errors/uncaught-setmetatable-line",
		Source = [=[
			local x = 1

			setmetatable(5, {})
		]=],
	},
	{
		Name = "errors/uncaught-nested-function-line",
		Source = [=[
			local function inner()
				local t = nil
				return t.value
			end

			local function outer()
				return inner() + 1
			end

			local result = outer()
			return result
		]=],
	},
	{
		Name = "errors/uncaught-error-from-metamethod-line",
		Source = [=[
			local t = setmetatable({}, {
				__index = function(_, key)
					error("missing " .. key)
				end,
			})

			local x = t.field
			return x
		]=],
	},
	{
		Name = "errors/uncaught-error-in-coroutine-wrap",
		Source = [=[
			local generator = coroutine.wrap(function()
				coroutine.yield(1)
				error("generator failed")
			end)

			local a = generator()
			local b = generator()
			return a, b
		]=],
	},
	{
		Name = "errors/uncaught-table-index-key-error-line",
		Source = [=[
			local t = {}
			local key = 0 / 0

			t[key] = 1
		]=],
	},
	{
		Name = "errors/uncaught-readonly-write-line",
		Source = [=[
			local t = table.freeze({ 1, 2 })

			t[1] = 5
		]=],
	},
	{
		Name = "errors/uncaught-stack-of-calls-in-pcall-then-error",
		Source = [=[
			local ok, err = pcall(function()
				error("handled", 0)
			end)

			local t = nil
			return t.after
		]=],
	},
}

return Cases
