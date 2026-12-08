--!strict
--!optimize 2

--[[
	Runs the pinned reference compiler and caches its answers.

	Invariants
		Must run with the repository root as the working directory.
		An answer is either the output bytes or the first error in the form `Compile` throws.

	Side Effects
		Writes answers under .cache/Reference, keyed by compiler binary, arguments and script contents.
]]

const Process = require("@lute/process")
const Crypto = require("@lute/crypto")
const Fs = require("@lute/fs")
const Corpus = require("./Corpus")

export type Answer = { Succeeded: boolean, Output: string }

const CompilerPath = if Fs.exists("Reference/build/luau-compile.exe") then "Reference/build/luau-compile.exe" else "Reference/build/luau-compile"
const CacheDirectory = ".cache/Reference"

local CompilerStamp: string? = nil

const function GetKey(Arguments: { string }, Contents: string): string
	local Stamp = CompilerStamp

	if Stamp == nil then
		const Metadata = Fs.stat(CompilerPath)

		Stamp = `{Metadata.size}:{Metadata.modified.seconds}`
		CompilerStamp = Stamp
		Corpus.MakeDirectory(CacheDirectory)
	end

	const Digest = Crypto.digest(Crypto.hash.sha1, `{Stamp}\n{table.concat(Arguments, " ")}\n{Contents}`)
	const Parts: { string } = {}

	for Offset = 0, buffer.len(Digest) - 4, 4 do
		table.insert(Parts, string.format("%08x", buffer.readu32(Digest, Offset)))
	end

	return table.concat(Parts)
end

--// the first of the errors the compiler prints; a message may itself span lines
const function ParseError(Printed: string): string
	const Text = string.gsub(Printed, "\r\n", "\n")
	const Position, MessageStart, Line, Column, ErrorKind = string.find(Text, "%((%d+),(%d+)%): (%a+Error): ")

	assert(Position, `unexpected reference compiler output: {Printed}`)

	const Name = string.sub(Text, 1, Position - 1)
	const Following = string.find(Text, `\n{Name}(`, MessageStart :: number, true)
	const MessageStop = if Following then Following - 1 else #Text - 1

	return `({Line},{Column}): {ErrorKind}: {string.sub(Text, (MessageStart :: number) + 1, MessageStop)}`
end

--// `Arguments` select the mode and options; `Contents` are the script's bytes, used for the cache key.
--// `Rerun` asks the compiler again and replaces the cached answer.
const function Run(Path: string, Contents: string, Arguments: { string }, Rerun: boolean?): Answer
	const CachePath = `{CacheDirectory}/{GetKey(Arguments, Contents)}`

	if not Rerun and Fs.exists(CachePath) then
		const Stored = Corpus.ReadFile(CachePath)
		const State, Length, Offset = string.match(Stored, "^([01])(%d+):()")

		--// an entry another worker is still writing has the wrong length and is recomputed
		if State and #Stored - (tonumber(Offset) :: number) + 1 == tonumber(Length) then
			return { Succeeded = State == "1", Output = string.sub(Stored, tonumber(Offset) :: number) }
		end
	end

	const Command = { CompilerPath }

	table.move(Arguments, 1, #Arguments, 2, Command)
	table.insert(Command, Path)

	const Result = Process.run(Command)

	assert(Result.exitcode == 0 or Result.exitcode == 1, `reference compiler failed on {Path} with exit code {Result.exitcode}`)

	const Answer = { Succeeded = Result.ok, Output = if Result.ok then Result.stdout else ParseError(Result.stderr) }

	Corpus.WriteFile(CachePath, `{if Answer.Succeeded then 1 else 0}{#Answer.Output}:{Answer.Output}`)

	return Answer
end

return Run
