--!optimize 2
--!strict

--[[
	Gives a module compiled by `spider-cli` the shape LuauCeption's wrapper expects: a function from imports to
	plain exported functions. Setup appends a call of this to each generated LuauCeption module.

	Invariants
		Spider represents a WebAssembly function as a table `{ code, ...captures }`, called as `code(table, ...)`.
		The indirect function table is copied once: the module never changes it after instantiation.
]]

type Host = (...unknown) -> ...unknown

type Object = { (...unknown) -> ...unknown }

type Imports = { [string]: { [string]: Host } }

type Instantiate = (Import: (Namespace: string, Identifier: string) -> Object) -> { [string]: unknown }

const function Wrap(Wrapped: Object): Host
	return function(...: unknown): ...unknown
		return Wrapped[1](Wrapped, ...)
	end
end

const function Adapt(Instantiate: Instantiate)
	return function(Imports: Imports): { [string]: unknown }
		const Raw = Instantiate(function(Namespace: string, Identifier: string): Object
			const Import = Imports[Namespace][Identifier]

			const function Code(_: unknown, ...: unknown): ...unknown
				return Import(...)
			end

			return { Code }
		end)
		const Exports: { [string]: unknown } = {}

		for Name, Value in Raw do
			if Name == "memory" then
				Exports[Name] = (Value :: { unknown })[1]
			elseif Name == "__indirect_function_table" then
				const Functions: { [number]: Host } = {}

				for Index, Entry in Value :: { [unknown]: unknown } do
					if type(Index) == "number" then
						Functions[Index] = Wrap(Entry :: Object)
					end
				end

				Exports[Name] = Functions
			elseif type(Value) == "table" and type((Value :: Object)[1]) == "function" then
				Exports[Name] = Wrap(Value :: Object)
			end
		end

		return Exports
	end
end

return Adapt
