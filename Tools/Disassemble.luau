--!strict
--!optimize 2

--[[
	Renders version 14 bytecode as one line per field, so two outputs can be compared by eye.
]]

const OpcodeNames = string.split("NOP BREAK LOADNIL LOADB LOADN LOADK MOVE GETGLOBAL SETGLOBAL GETUPVAL SETUPVAL CLOSEUPVALS GETIMPORT GETTABLE SETTABLE GETTABLEKS SETTABLEKS GETTABLEN SETTABLEN NEWCLOSURE NAMECALL CALL RETURN JUMP JUMPBACK JUMPIF JUMPIFNOT JUMPIFEQ JUMPIFLE JUMPIFLT JUMPIFNOTEQ JUMPIFNOTLE JUMPIFNOTLT ADD SUB MUL DIV MOD POW ADDK SUBK MULK DIVK MODK POWK AND OR ANDK ORK CONCAT NOT MINUS LENGTH NEWTABLE DUPTABLE SETLIST FORNPREP FORNLOOP FORGLOOP FORGPREP_INEXT FASTCALL3 FORGPREP_NEXT NATIVECALL GETVARARGS DUPCLOSURE PREPVARARGS LOADKX JUMPX FASTCALL COVERAGE CAPTURE SUBRK DIVRK FASTCALL1 FASTCALL2 FASTCALL2K FORGPREP JUMPXEQKNIL JUMPXEQKB JUMPXEQKN JUMPXEQKS IDIV IDIVK GETUDATAKS SETUDATAKS NAMECALLUDATA NEWCLASSMEMBER CALLFB CMPPROTO FASTPCALL NEWCLASS CONSTRUCT FINCONSTRUCT GETPRIVATEFIELD SETPRIVATEFIELD", " ")

--// opcodes followed by an AUX word
const HasAux: { [string]: boolean } = {}

for _, OpcodeName in string.split("GETGLOBAL SETGLOBAL GETIMPORT GETTABLEKS SETTABLEKS NAMECALL JUMPIFEQ JUMPIFLE JUMPIFLT JUMPIFNOTEQ JUMPIFNOTLE JUMPIFNOTLT NEWTABLE SETLIST FORGLOOP LOADKX FASTCALL2 FASTCALL2K FASTCALL3 JUMPXEQKNIL JUMPXEQKB JUMPXEQKN JUMPXEQKS GETUDATAKS SETUDATAKS NAMECALLUDATA NEWCLASSMEMBER CALLFB CMPPROTO NEWCLASS CONSTRUCT GETPRIVATEFIELD SETPRIVATEFIELD", " ") do
	HasAux[OpcodeName] = true
end

const InlinableFlag = 8

const function Disassemble(Bytecode: buffer): string
	const Lines: { string } = {}
	local Offset = 0

	const function ReadByte(): number
		const Value = buffer.readu8(Bytecode, Offset)

		Offset += 1

		return Value
	end

	const function ReadWord(): number
		const Value = buffer.readu32(Bytecode, Offset)

		Offset += 4

		return Value
	end

	const function ReadVarInt(): number
		local Result = 0
		local Scale = 1

		while true do
			const Byte = ReadByte()

			Result += (Byte % 128) * Scale
			Scale *= 128

			if Byte < 128 then
				return Result
			end
		end
	end

	const function ReadBytes(Count: number): string
		const Value = buffer.readstring(Bytecode, Offset, Count)

		Offset += Count

		return Value
	end

	const function ReadHex(Count: number): string
		return (string.gsub(ReadBytes(Count), ".", function(Character: string)
			return string.format("%02x ", string.byte(Character))
		end))
	end

	const function Add(Line: string)
		table.insert(Lines, Line)
	end

	const Version = ReadByte()

	Add(`version {Version}, types version {ReadByte()}`)

	for Index = 1, ReadVarInt() do
		Add(`string {Index}: {string.format("%q", ReadBytes(ReadVarInt()))}`)
	end

	while true do
		const Index = ReadByte()

		if Index == 0 then
			break
		end

		Add(`userdata type {Index}: string {ReadVarInt()}`)
	end

	for Function = 0, ReadVarInt() - 1 do
		const Size = ReadVarInt()
		const MaxStackSize = ReadByte()
		const Parameters = ReadByte()
		const Upvalues = ReadByte()
		const Vararg = ReadByte()
		const Flags = ReadByte()

		Add(`function {Function}: size {Size} stack {MaxStackSize} params {Parameters} upvalues {Upvalues} vararg {Vararg} flags {Flags}`)
		Add(`  type info: {ReadHex(ReadVarInt())}`)

		const InstructionCount = ReadVarInt()
		const Instructions: { string } = {}
		const Counters: { number } = {}
		local Counter = 0

		while Counter < InstructionCount do
			const Word = ReadWord()
			const OpcodeName = OpcodeNames[Word % 256 + 1] or `UNKNOWN({Word % 256})`
			const A = bit32.extract(Word, 8, 8)
			const B = bit32.extract(Word, 16, 8)
			const C = bit32.extract(Word, 24, 8)
			const D = bit32.extract(Word, 16, 16)
			local Text = `{OpcodeName} A={A} B={B} C={C} D={if D >= 32768 then D - 65536 else D}`

			table.insert(Counters, Counter)
			Counter += 1

			if HasAux[OpcodeName] then
				Text = `{Text} AUX={string.format("%08x", ReadWord())}`
				Counter += 1
			end

			table.insert(Instructions, Text)
		end

		const Constants: { string } = {}

		for Index = 0, ReadVarInt() - 1 do
			const Tag = ReadByte()
			local Text = `tag {Tag}`

			if Tag == 0 then
				Text = "nil"
			elseif Tag == 1 then
				Text = `boolean {ReadByte()}`
			elseif Tag == 2 then
				Text = `number {string.format("%.17g", buffer.readf64(Bytecode, Offset))} [{ReadHex(8)}]`
			elseif Tag == 3 then
				Text = `string {ReadVarInt()}`
			elseif Tag == 4 then
				Text = `import {string.format("%08x", ReadWord())}`
			elseif Tag == 5 or Tag == 8 then
				const Keys: { string } = {}

				for _ = 1, ReadVarInt() do
					const Key = ReadVarInt()

					table.insert(Keys, if Tag == 8 then `{Key}={string.format("%08x", ReadWord())}` else tostring(Key))
				end

				Text = `table {table.concat(Keys, " ")}`
			elseif Tag == 6 then
				Text = `closure {ReadVarInt()}`
			elseif Tag == 7 then
				Text = `vector {ReadHex(16)}`
			elseif Tag == 10 then
				const Name = ReadVarInt()
				const PrivateFields = ReadByte()
				const PrivateMethods = ReadByte()
				const Properties = ReadVarInt()
				const Methods = ReadVarInt()
				const Names: { string } = {}

				for _ = 1, Properties - PrivateFields + Methods - PrivateMethods do
					table.insert(Names, tostring(ReadVarInt()))
				end

				Text = `class {Name} private fields {PrivateFields} private methods {PrivateMethods} properties {Properties} methods {Methods}: {table.concat(Names, " ")}`
			elseif Tag == 11 then
				Text = `double vector {ReadHex(32)}`
			else
				error(`unknown constant tag {Tag} at offset {Offset}`)
			end

			table.insert(Constants, `  constant {Index}: {Text}`)
		end

		const Children: { number } = {}

		for _ = 1, ReadVarInt() do
			table.insert(Children, ReadVarInt())
		end

		const LineDefined = ReadVarInt()
		const DebugName = ReadVarInt()
		const InstructionLines: { number } = {}

		if ReadByte() == 1 then
			const Span = ReadByte()
			const Deltas: { number } = {}
			local Delta = 0

			for _ = 1, InstructionCount do
				Delta = (Delta + ReadByte()) % 256
				table.insert(Deltas, Delta)
			end

			const Baselines: { number } = {}
			local Baseline = 0

			for _ = 1, (InstructionCount - 1) // 2 ^ Span + 1 do
				Baseline = bit32.band(Baseline + ReadWord())
				table.insert(Baselines, Baseline)
			end

			for Index = 0, InstructionCount - 1 do
				table.insert(InstructionLines, Baselines[Index // 2 ^ Span + 1] + Deltas[Index + 1])
			end
		end

		for Index, Text in Instructions do
			const At = Counters[Index]

			Add(`  {At} [{InstructionLines[At + 1] or "-"}] {Text}`)
		end

		for _, Text in Constants do
			Add(Text)
		end

		Add(`  children: {table.concat(Children, " ")}`)
		Add(`  line defined {LineDefined}, name string {DebugName}`)

		if ReadByte() == 1 then
			for _ = 1, ReadVarInt() do
				const LocalName = ReadVarInt()
				const From = ReadVarInt()
				const To = ReadVarInt()

				Add(`  local string {LocalName}: pc {From}-{To} register {ReadByte()}`)
			end

			for _ = 1, ReadVarInt() do
				Add(`  upvalue string {ReadVarInt()}`)
			end
		end

		for _ = 1, ReadVarInt() do
			const SlotKind = ReadByte()

			Add(`  feedback slot kind {SlotKind}: {ReadVarInt()}`)
		end

		if bit32.btest(Flags, InlinableFlag) then
			Add(`  cost {ReadVarInt()}`)
		end
	end

	Add(`main function {ReadVarInt()}`)

	assert(Offset == buffer.len(Bytecode), `{buffer.len(Bytecode) - Offset} bytes follow the main function index`)

	return table.concat(Lines, "\n")
end

return Disassemble
