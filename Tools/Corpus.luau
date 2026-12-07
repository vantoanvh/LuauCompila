--!strict
--!optimize 2

--[[
	Lists the fixed corpus and the option sets it is compared under, and reads scripts the way `luau-compile` does.

	Invariants
		Must run with the repository root as the working directory.
		Scripts are the pinned upstream repository's and everything under Tests/Corpus, in a stable order.
]]

const Fs = require("@lute/fs")
const Compiler = require("../Source/Compiler/Compiler")

export type Setting = { Arguments: { string }, Options: Compiler.Options }

const Roots = { "Reference/luau", "Tests/Corpus" }
--// the reference compiler's switch for what the `userDefinedClasses` option does
const ClassesFlag = "--fflags=DebugLuauUserDefinedClasses=true"

const function Collect(Directory: string, Paths: { string })
	for _, Entry in Fs.listdir(Directory) do
		const Path = `{Directory}/{Entry.name}`

		if Entry.type == "dir" then
			Collect(Path, Paths)
		elseif string.match(Entry.name, "%.luau?$") then
			table.insert(Paths, Path)
		end
	end
end

const function List(Filter: string?): { string }
	const Paths: { string } = {}

	for _, Root in Roots do
		Collect(Root, Paths)
	end

	table.sort(Paths)

	if Filter == nil then
		return Paths
	end

	const Matching: { string } = {}

	for _, Path in Paths do
		if string.find(Path, Filter, 1, true) then
			table.insert(Matching, Path)
		end
	end

	return Matching
end

const function ReadFile(Path: string): string
	const Handle = Fs.open(Path, "r")
	const Contents = Fs.read(Handle)

	Fs.close(Handle)

	return Contents
end

const function WriteFile(Path: string, Contents: string)
	const Handle = Fs.open(Path, "w")

	Fs.write(Handle, Contents)
	Fs.close(Handle)
end

--// creates a directory and its missing parents
const function MakeDirectory(Path: string)
	local Current = ""

	for Part in string.gmatch(Path, "[^/]+") do
		Current = if Current == "" then Part else `{Current}/{Part}`

		if not Fs.exists(Current) then
			--// another worker may create it first
			pcall(Fs.mkdir, Current)
		end
	end
end

--// the source `luau-compile` compiles: a shebang line is dropped, its newline kept
const function ReadScript(Path: string): string
	const Contents = ReadFile(Path)

	if #Contents > 2 and string.sub(Contents, 1, 2) == "#!" then
		const Newline = string.find(Contents, "\n", 1, true)

		return if Newline then string.sub(Contents, Newline) else ""
	end

	return Contents
end

--// every optimization, debug and type information level, then the vector options; `Classes` adds user-defined classes
-- from Compiler.h:CompileOptions
const function GetSettings(Classes: boolean): { Setting }
	const Settings: { Setting } = {}

	for OptimizationLevel = 0, 2 do
		for DebugLevel = 0, 2 do
			for TypeInfoLevel = 0, 1 do
				table.insert(Settings, {
					Arguments = { `-O{OptimizationLevel}`, `-g{DebugLevel}`, `-t{TypeInfoLevel}` },
					Options = { optimizationLevel = OptimizationLevel, debugLevel = DebugLevel, typeInfoLevel = TypeInfoLevel },
				})
			end
		end
	end

	for _, Levels in { { 1, 1, 0 }, { 2, 2, 1 } } do
		table.insert(Settings, {
			Arguments = { `-O{Levels[1]}`, `-g{Levels[2]}`, `-t{Levels[3]}`, "--vector-lib=Vector3", "--vector-ctor=new", "--vector-type=Vector3" },
			Options = { optimizationLevel = Levels[1], debugLevel = Levels[2], typeInfoLevel = Levels[3], vectorLib = "Vector3", vectorCtor = "new", vectorType = "Vector3" },
		})
	end

	if Classes then
		for _, Setting in Settings do
			table.insert(Setting.Arguments, ClassesFlag)
			Setting.Options.userDefinedClasses = true
		end
	end

	return Settings
end

return {
	ClassesFlag = ClassesFlag,
	List = List,
	ReadFile = ReadFile,
	WriteFile = WriteFile,
	MakeDirectory = MakeDirectory,
	ReadScript = ReadScript,
	GetSettings = GetSettings,
}
