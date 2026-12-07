--!strict
--!optimize 2

--[[
	Builds the scripts under Tests/Corpus: `lute run Tools/BuildCorpus.luau` from the repository root.

	Snippets are the string literals of upstream's compiler tests that the reference parses, with or without
	user-defined classes, and every string literal of its parser tests. Broken scripts come from BrokenScripts.

	Side Effects
		Replaces the directories it builds.
]]

const Crypto = require("@lute/crypto")
const Fs = require("@lute/fs")
const BrokenScripts = require("./BrokenScripts")
const Corpus = require("./Corpus")
const RunReference = require("./Reference")

const Root = "Tests/Corpus"
const ScratchPath = ".cache/Snippet.luau"

const Escapes = {
	["n"] = "\n",
	["t"] = "\t",
	["r"] = "\r",
	["a"] = "\a",
	["b"] = "\b",
	["f"] = "\f",
	["v"] = "\v",
	["\\"] = "\\",
	["\""] = "\"",
	["'"] = "'",
	["?"] = "?",
	["\n"] = "",
}

const function GetDigest(Contents: string): string
	const Digest = Crypto.digest(Crypto.hash.sha1, Contents)
	const Parts: { string } = {}

	for Offset = 0, 5 do
		table.insert(Parts, string.format("%02x", buffer.readu8(Digest, Offset)))
	end

	return table.concat(Parts)
end

--// whether the reference compiles a script or rejects it only after parsing
const function IsCompilerInput(Literal: string, Arguments: { string }): boolean
	const Answer = RunReference(ScratchPath, Literal, Arguments)

	return Answer.Succeeded or string.find(Answer.Output, "): CompileError: ", 1, true) ~= nil
end

--// creates the directory, or empties it of the files a previous build left
const function ResetDirectory(Directory: string)
	Corpus.MakeDirectory(Directory)

	for _, Entry in Fs.listdir(Directory) do
		if Entry.type == "file" then
			Fs.remove(`{Directory}/{Entry.name}`)
		end
	end
end

--// the escape sequence after a backslash at `Offset`; returns its value and the offset after it
const function ReadEscape(Text: string, Offset: number): (string, number)
	const Character = string.sub(Text, Offset, Offset)
	const Simple = Escapes[Character]

	if Simple then
		return Simple, Offset + 1
	end

	if Character == "x" then
		const Digits = string.match(Text, "^%x+", Offset + 1) or ""

		return string.char((tonumber(Digits, 16) :: number) % 256), Offset + 1 + #Digits
	end

	if Character == "u" or Character == "U" then
		const Length = if Character == "u" then 4 else 8
		const Digits = string.sub(Text, Offset + 1, Offset + Length)

		return utf8.char(tonumber(Digits, 16) :: number), Offset + 1 + Length
	end

	const Octal = string.match(Text, "^[0-7][0-7]?[0-7]?", Offset)

	assert(Octal, `unknown escape \\{Character}`)

	return string.char(tonumber(Octal, 8) :: number), Offset + #Octal
end

--// every string literal of a C++ source, with adjacent literals concatenated
const function ExtractLiterals(Text: string): { string }
	const Literals: { string } = {}
	const Pieces: { string } = {}
	local Offset = 1
	const Length = #Text

	const function Flush()
		if #Pieces > 0 then
			table.insert(Literals, table.concat(Pieces))
			table.clear(Pieces)
		end
	end

	while Offset <= Length do
		const Pair = string.sub(Text, Offset, Offset + 1)
		const Character = string.sub(Text, Offset, Offset)

		if Pair == "//" then
			Offset = string.find(Text, "\n", Offset, true) or Length + 1
		elseif Pair == "/*" then
			const Stop = select(2, string.find(Text, "*/", Offset + 2, true))

			Offset = (Stop or Length) + 1
		elseif Pair == "R\"" and not string.match(string.sub(Text, Offset - 1, Offset - 1), "[%w_]") then
			const Delimiter, ContentStart = string.match(Text, "^([^%(]*)%(()", Offset + 2)
			const CloseStart, CloseStop = string.find(Text, `){Delimiter :: string}"`, tonumber(ContentStart) :: number, true)

			table.insert(Pieces, string.sub(Text, tonumber(ContentStart) :: number, (CloseStart :: number) - 1))
			Offset = (CloseStop :: number) + 1
		elseif Character == "\"" then
			Offset += 1

			while true do
				const Special = string.find(Text, "[\\\"]", Offset) :: number

				table.insert(Pieces, string.sub(Text, Offset, Special - 1))

				if string.sub(Text, Special, Special) == "\"" then
					Offset = Special + 1

					break
				end

				const Value, Following = ReadEscape(Text, Special + 1)

				table.insert(Pieces, Value)
				Offset = Following
			end
		elseif Character == "'" and not string.match(string.sub(Text, Offset - 1, Offset - 1), "%x") then
			--// a character literal; after a digit the quote separates digit groups instead
			Flush()
			Offset += 1

			while string.sub(Text, Offset, Offset) ~= "'" do
				Offset += if string.sub(Text, Offset, Offset) == "\\" then 2 else 1
			end

			Offset += 1
		elseif string.match(Character, "%s") then
			Offset += 1
		else
			Flush()
			Offset += 1
		end
	end

	Flush()

	return Literals
end

const function BuildSnippets(Name: string, OnlyCompilerInputs: boolean)
	const Text = string.gsub(Corpus.ReadFile(`Reference/luau/tests/{Name}.test.cpp`), "\r\n", "\n")
	const Directory = `{Root}/Snippets/{Name}`
	const Seen: { [string]: boolean } = {}
	local Count = 0

	ResetDirectory(Directory)

	for _, Literal in ExtractLiterals(Text) do
		const Digest = GetDigest(Literal)

		if Seen[Digest] or not string.match(Literal, "%S") then
			continue
		end

		Seen[Digest] = true

		if OnlyCompilerInputs then
			Corpus.WriteFile(ScratchPath, Literal)

			if not IsCompilerInput(Literal, { "--binary" }) and not IsCompilerInput(Literal, { "--binary", Corpus.ClassesFlag }) then
				continue
			end
		end

		Corpus.WriteFile(`{Directory}/{Digest}.luau`, Literal)
		Count += 1
	end

	print(`{Directory}: {Count} scripts`)
end

const function BuildBroken()
	const Directory = `{Root}/Broken`

	ResetDirectory(Directory)

	for Name, Contents in BrokenScripts do
		Corpus.WriteFile(`{Directory}/{Name}.luau`, Contents)
	end

	print(`{Directory}: written`)
end

Corpus.MakeDirectory(".cache")
BuildSnippets("Compiler", true)
BuildSnippets("Parser", false)
BuildBroken()
