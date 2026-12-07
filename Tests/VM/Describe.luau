--!optimize 2
--!strict

--[[
	Turns arbitrary Luau values into canonical strings so results from different engines compare by equality.

	Invariants
		Tables are described structurally with sorted entries; functions and threads by type only.
		Numbers use %.17g so NaN, -0, and precision differences are visible.
		Strings pass through the engine's Normalize so error text that embeds engine-specific positions still compares equal.
]]

const function DescribeValue(Item: unknown, Visited: { [unknown]: boolean }, Normalize: (string) -> string): string
	const Kind = typeof(Item)

	if Kind == "number" then
		const Number = Item :: number

		if Number ~= Number then
			return "nan"
		end

		return string.format("%.17g", Number)
	elseif Kind == "string" then
		return string.format("%q", Normalize(Item :: string))
	elseif Kind == "table" then
		if Visited[Item] then
			return "<cycle>"
		end

		Visited[Item] = true

		const Entries: { string } = {}

		for Key, Entry in next, Item :: { [unknown]: unknown } do
			table.insert(Entries, `{DescribeValue(Key, Visited, Normalize)}={DescribeValue(Entry, Visited, Normalize)}`)
		end

		table.sort(Entries)

		Visited[Item] = nil

		return `\{{table.concat(Entries, ",")}\}`
	elseif Kind == "buffer" then
		const Contents = Item :: buffer

		return `buffer({buffer.len(Contents)}:{buffer.readstring(Contents, 0, buffer.len(Contents))})`
	elseif Kind == "function" or Kind == "thread" then
		return Kind
	end

	return tostring(Item)
end

const function Value(Item: unknown, Normalize: (string) -> string): string
	return DescribeValue(Item, {}, Normalize)
end

const function Results(Packed: { n: number, [number]: unknown }, Normalize: (string) -> string): string
	const Parts: { string } = {}

	for Index = 1, Packed.n do
		Parts[Index] = DescribeValue(Packed[Index], {}, Normalize)
	end

	return `{Packed.n}:{table.concat(Parts, ",")}`
end

return {
	Value = Value,
	Results = Results,
}
