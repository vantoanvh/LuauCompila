--!optimize 2
--!strict

--[[
	Renders a workload result as one line of text, so results of separate processes can be compared exactly.
]]

const function Render(Value: unknown, Visited: { [unknown]: boolean }): string
	if type(Value) == "number" then
		return if Value ~= Value then "nan" else string.format("%.17g", Value)
	elseif type(Value) == "string" then
		return string.format("%q", Value)
	elseif type(Value) == "buffer" then
		return `buffer {string.format("%q", buffer.tostring(Value))}`
	elseif type(Value) == "function" or type(Value) == "thread" then
		return type(Value)
	elseif type(Value) ~= "table" then
		return tostring(Value)
	elseif Visited[Value] then
		return "<cycle>"
	end

	const Entries: { string } = {}

	Visited[Value] = true

	for Key, Item in Value :: { [unknown]: unknown } do
		table.insert(Entries, `{Render(Key, Visited)}={Render(Item, Visited)}`)
	end

	Visited[Value] = nil
	table.sort(Entries)

	return `\{{table.concat(Entries, ",")}}`
end

const function Describe(Value: unknown): string
	const Text = string.gsub(Render(Value, {}), "[\t\r\n]", { ["\t"] = "\\t", ["\r"] = "\\r", ["\n"] = "\\n" })

	return Text
end

return Describe
