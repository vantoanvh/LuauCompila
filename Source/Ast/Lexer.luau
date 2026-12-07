--!strict
--!optimize 2
--!native

--[[
	Scans Luau source into tokens for the parser.

	Invariants
		`Next` returns `Kind, Start, Stop, Line, EndLine, Payload`; offsets are zero-based bytes (end exclusive), lines zero-based.
		Kinds keep upstream `Lexeme::Type` numbers: the byte value for single characters, 256 and up for the rest.
		The payload is the name of names, keywords and attributes, the raw contents of strings, the text of numbers,
		the decimal codepoint of bad unicode, and empty otherwise.
		Comments never reach the parser, except an unfinished one.

	Owned State
		One source at a time, set up by `Reset`: cursor, line table, interpolation brace stack and header hot comments.
]]

--// values of `Lexeme::Type`, spelled as literals so comparisons fold
const Eof = 0
const Equal = 257
const LessEqual = 258
const GreaterEqual = 259
const NotEqual = 260
const Dot2 = 261
const Dot3 = 262
const SkinnyArrow = 263
const DoubleColon = 264
const FloorDiv = 265
const InterpStringBegin = 266
const InterpStringMid = 267
const InterpStringEnd = 268
const InterpStringSimple = 269
const AddAssign = 270
const SubAssign = 271
const MulAssign = 272
const DivAssign = 273
const FloorDivAssign = 274
const ModAssign = 275
const PowAssign = 276
const ConcatAssign = 277
const RawString = 278
const QuotedString = 279
const Number = 280
const Name = 281
const Attribute = 284
const AttributeOpen = 285
const BrokenString = 286
const BrokenComment = 287
const BrokenUnicode = 288
const BrokenInterpDoubleBrace = 289
const ReservedAnd = 291

const ReservedWords = { "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in", "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while" }

const ReservedKinds: { [string]: number } = {}

for Index, Word in ReservedWords do
	ReservedKinds[Word] = ReservedAnd + Index - 1
end

--// character classes: 1 name start, 2 digit, 4 token on its own
const Classes = buffer.create(256)

--// token kind formed by a character followed by `=`
const WithEquals = buffer.create(512)

--// 1 for the characters that continue a name; a table of its own keeps the hottest loop to one read
const NameTails = buffer.create(256)

--// 1 for the characters that need a closer look inside a quoted string
const QuoteStops = buffer.create(256)

for Character in string.gmatch("\0\n\r\\\"'", ".") do
	buffer.writeu8(QuoteStops, string.byte(Character), 1)
end

for Byte = 0, 255 do
	const Character = string.char(Byte)

	if string.match(Character, "^[A-Za-z_]") then
		buffer.writeu8(Classes, Byte, 1)
		buffer.writeu8(NameTails, Byte, 1)
	elseif string.match(Character, "^[0-9]") then
		buffer.writeu8(Classes, Byte, 2)
		buffer.writeu8(NameTails, Byte, 1)
	elseif string.find("();],#?&|", Character, 1, true) then
		buffer.writeu8(Classes, Byte, 4)
	end
end

for Character, Kind in ({ ["="] = Equal, ["<"] = LessEqual, [">"] = GreaterEqual, ["~"] = NotEqual, ["+"] = AddAssign, ["-"] = SubAssign, ["*"] = MulAssign, ["%"] = ModAssign, ["^"] = PowAssign }) :: { [string]: number } do
	buffer.writeu16(WithEquals, string.byte(Character) * 2, Kind)
end

--// zero bytes after the source let every lookahead read stay in bounds; a zero byte ends the input
local Source: buffer = buffer.create(0)
local Offset = 0
local Line = 0
local InHeader = true
local LineStarts: { number } = {}
local HotComments: { string } = {}

--// true marks a brace opened by an interpolated string
local Braces: { boolean } = {}

const function IsSpace(Byte: number): boolean
	return Byte == 32 or (Byte >= 9 and Byte <= 13)
end

const function NewLine(NextOffset: number)
	Line += 1
	LineStarts[Line + 1] = NextOffset
end

--// consumes the byte at the cursor, which may be a newline
const function ConsumeAny()
	if buffer.readu8(Source, Offset) == 10 then
		NewLine(Offset + 1)
	end

	Offset += 1
end

-- from Lexer.cpp:skipLongSeparator
const function skipLongSeparator(): number
	const Start = buffer.readu8(Source, Offset)

	Offset += 1

	local count = 0

	while buffer.readu8(Source, Offset) == 61 do
		Offset += 1
		count += 1
	end

	return if Start == buffer.readu8(Source, Offset) then count else -count - 1
end

--// consumes a long string or comment body from its second `[`; returns the contents, or nil when unfinished
-- from Lexer.cpp:readLongString
const function readLongString(sep: number): string?
	Offset += 1

	const startOffset = Offset

	while true do
		const Byte = buffer.readu8(Source, Offset)

		if Byte == 0 then
			return nil
		elseif Byte == 93 then
			if skipLongSeparator() == sep then
				Offset += 1

				return buffer.readstring(Source, startOffset, Offset - sep - 2 - startOffset)
			end
		else
			ConsumeAny()
		end
	end
end

-- from Lexer.cpp:readBackslashInString
const function readBackslashInString()
	Offset += 1

	const Byte = buffer.readu8(Source, Offset)

	if Byte == 13 then
		Offset += 1

		if buffer.readu8(Source, Offset) == 10 then
			ConsumeAny()
		end
	elseif Byte == 122 then
		Offset += 1

		while IsSpace(buffer.readu8(Source, Offset)) do
			ConsumeAny()
		end
	elseif Byte ~= 0 then
		ConsumeAny()
	end
end

-- from Lexer.cpp:readQuotedString
const function readQuotedString(Delimiter: number): (number, string)
	const Text = Source
	const startOffset = Offset + 1
	local Position = startOffset

	while true do
		local Byte = buffer.readu8(Text, Position)

		while buffer.readu8(QuoteStops, Byte) == 0 do
			Position += 1
			Byte = buffer.readu8(Text, Position)
		end

		if Byte == Delimiter then
			break
		elseif Byte == 0 or Byte == 10 or Byte == 13 then
			Offset = Position

			return BrokenString, ""
		elseif Byte == 92 then
			Offset = Position
			readBackslashInString()
			Position = Offset
		else
			Position += 1
		end
	end

	Offset = Position + 1

	return QuotedString, buffer.readstring(Text, startOffset, Position - startOffset)
end

-- from Lexer.cpp:readInterpolatedStringSection
const function readInterpolatedStringSection(formatType: number, endType: number): (number, string)
	const startOffset = Offset

	while true do
		const Byte = buffer.readu8(Source, Offset)

		if Byte == 96 then
			break
		elseif Byte == 0 or Byte == 10 or Byte == 13 then
			return BrokenString, ""
		elseif Byte == 92 then
			--// `\u{` would otherwise open an expression
			if buffer.readu8(Source, Offset + 1) == 117 and buffer.readu8(Source, Offset + 2) == 123 then
				Offset += 3
			else
				readBackslashInString()
			end
		elseif Byte == 123 then
			table.insert(Braces, true)

			if buffer.readu8(Source, Offset + 1) == 123 then
				Offset += 2

				return BrokenInterpDoubleBrace, ""
			end

			Offset += 1

			return formatType, buffer.readstring(Source, startOffset, Offset - startOffset - 1)
		else
			Offset += 1
		end
	end

	Offset += 1

	return endType, buffer.readstring(Source, startOffset, Offset - startOffset - 1)
end

-- from Lexer.cpp:readUtf8Error
const function readUtf8Error(): string
	const First = buffer.readu8(Source, Offset)
	local size = 0
	local codepoint = 0

	if First < 0xC0 then
		Offset += 1

		return ""
	elseif First < 0xE0 then
		size = 2
		codepoint = First % 32
	elseif First < 0xF0 then
		size = 3
		codepoint = First % 16
	elseif First < 0xF8 then
		size = 4
		codepoint = First % 8
	else
		Offset += 1

		return ""
	end

	Offset += 1

	for _ = 2, size do
		const Byte = buffer.readu8(Source, Offset)

		if Byte < 0x80 or Byte >= 0xC0 then
			return ""
		end

		codepoint = codepoint * 64 + Byte % 64
		Offset += 1
	end

	return if codepoint == 0 then "" else tostring(codepoint)
end

--// returns the source buffer and its line table, which grows as tokens are read
const function Reset(Text: string): (buffer, { number })
	Source = buffer.create(#Text + 8)
	buffer.writestring(Source, 0, Text)
	Offset = 0
	Line = 0
	InHeader = true
	LineStarts = { 0 }
	HotComments = {}
	Braces = {}

	return Source, LineStarts
end

--// hot comments seen before the first token, without their `!`
const function GetHotComments(): { string }
	return HotComments
end

--// true when the innermost open brace belongs to an interpolated string, nil when no brace is tracked
const function PeekBrace(): boolean?
	return Braces[#Braces]
end

-- from Lexer.cpp:next
const function Next(): (number, number, number, number, number, string)
	const Text = Source
	local Position = Offset
	local Byte = buffer.readu8(Text, Position)

	while true do
		if Byte == 32 or Byte == 9 then
			Position += 1
			Byte = buffer.readu8(Text, Position)
		elseif Byte == 10 then
			Position += 1
			NewLine(Position)
			Byte = buffer.readu8(Text, Position)
		elseif Byte >= 11 and Byte <= 13 then
			Position += 1
			Byte = buffer.readu8(Text, Position)
		elseif Byte == 45 and buffer.readu8(Text, Position + 1) == 45 then
			-- from Lexer.cpp:readCommentBody
			const startLine = Line
			const start = Position

			Position += 2

			const bodyStart = Position

			if buffer.readu8(Text, Position) == 91 then
				Offset = Position

				const sep = skipLongSeparator()

				if sep >= 0 then
					if readLongString(sep) == nil then
						InHeader = false

						return BrokenComment, start, Offset, startLine, Line, ""
					end

					Position = Offset
					Byte = buffer.readu8(Text, Position)

					continue
				end

				Position = Offset
			end

			Byte = buffer.readu8(Text, Position)

			while Byte ~= 0 and Byte ~= 10 and Byte ~= 13 do
				Position += 1
				Byte = buffer.readu8(Text, Position)
			end

			-- from Parser.cpp:nextLexeme
			if InHeader and Position > bodyStart and buffer.readu8(Text, bodyStart) == 33 then
				local Stop = Position

				while Stop > bodyStart + 1 and IsSpace(buffer.readu8(Text, Stop - 1)) do
					Stop -= 1
				end

				table.insert(HotComments, buffer.readstring(Text, bodyStart + 1, Stop - bodyStart - 1))
			end
		else
			break
		end
	end

	InHeader = false

	const Start = Position
	const StartLine = Line
	const Class = buffer.readu8(Classes, Byte)

	if Class == 1 then
		repeat
			Position += 1
			Byte = buffer.readu8(Text, Position)
		until buffer.readu8(NameTails, Byte) == 0

		Offset = Position

		const Word = buffer.readstring(Text, Start, Position - Start)

		return ReservedKinds[Word] or Name, Start, Position, StartLine, StartLine, Word
	elseif Class == 4 then
		Offset = Position + 1

		return Byte, Start, Position + 1, StartLine, StartLine, ""
	end

	const Second = buffer.readu8(Text, Position + 1)

	if Class == 2 or (Byte == 46 and buffer.readu8(Classes, Second) == 2) then
		-- from Lexer.cpp:readNumber
		repeat
			Position += 1
			Byte = buffer.readu8(Text, Position)
		until buffer.readu8(Classes, Byte) ~= 2 and Byte ~= 46 and Byte ~= 95

		if Byte == 101 or Byte == 69 then
			Position += 1
			Byte = buffer.readu8(Text, Position)

			if Byte == 43 or Byte == 45 then
				Position += 1
				Byte = buffer.readu8(Text, Position)
			end
		end

		while buffer.readu8(NameTails, Byte) ~= 0 do
			Position += 1
			Byte = buffer.readu8(Text, Position)
		end

		Offset = Position

		return Number, Start, Position, StartLine, StartLine, buffer.readstring(Text, Start, Position - Start)
	end

	local Kind = Byte
	local Length = 1
	local Payload = ""

	if Byte == 0 then
		Offset = Position

		return Eof, Start, Start, StartLine, StartLine, ""
	elseif Byte == 45 and Second == 62 then
		Kind = SkinnyArrow
		Length = 2
	elseif Second == 61 and buffer.readu16(WithEquals, Byte * 2) ~= 0 then
		Kind = buffer.readu16(WithEquals, Byte * 2)
		Length = 2
	elseif Byte == 46 then
		if Second == 46 then
			const Third = buffer.readu8(Text, Position + 2)

			if Third == 46 then
				Kind = Dot3
				Length = 3
			elseif Third == 61 then
				Kind = ConcatAssign
				Length = 3
			else
				Kind = Dot2
				Length = 2
			end
		end
	elseif Byte == 58 then
		if Second == 58 then
			Kind = DoubleColon
			Length = 2
		end
	elseif Byte == 47 then
		if Second == 61 then
			Kind = DivAssign
			Length = 2
		elseif Second == 47 then
			if buffer.readu8(Text, Position + 2) == 61 then
				Kind = FloorDivAssign
				Length = 3
			else
				Kind = FloorDiv
				Length = 2
			end
		end
	elseif Byte == 34 or Byte == 39 then
		Offset = Position
		Kind, Payload = readQuotedString(Byte)

		return Kind, Start, Offset, StartLine, Line, Payload
	elseif Byte == 123 then
		if #Braces > 0 then
			table.insert(Braces, false)
		end
	elseif Byte == 125 then
		if table.remove(Braces) then
			Offset = Position + 1
			Kind, Payload = readInterpolatedStringSection(InterpStringMid, InterpStringEnd)

			return Kind, Start, Offset, StartLine, Line, Payload
		end
	elseif Byte == 96 then
		Offset = Position + 1
		Kind, Payload = readInterpolatedStringSection(InterpStringBegin, InterpStringSimple)

		return Kind, Start, Offset, StartLine, Line, Payload
	elseif Byte == 91 then
		Offset = Position

		const sep = skipLongSeparator()

		if sep >= 0 then
			const Contents = readLongString(sep)

			if Contents == nil then
				return BrokenString, Start, Offset, StartLine, Line, ""
			end

			return RawString, Start, Offset, StartLine, Line, Contents
		elseif sep ~= -1 then
			return BrokenString, Start, Offset, StartLine, Line, ""
		end
	elseif Byte == 64 then
		if Second == 91 then
			Kind = AttributeOpen
			Length = 2
		else
			Position += 1
			Byte = Second

			if buffer.readu8(Classes, Byte) == 1 then
				repeat
					Position += 1
					Byte = buffer.readu8(Text, Position)
				until buffer.readu8(NameTails, Byte) == 0
			end

			Offset = Position

			return Attribute, Start, Position, StartLine, StartLine, buffer.readstring(Text, Start + 1, Position - Start - 1)
		end
	elseif Byte >= 128 then
		Offset = Position
		Payload = readUtf8Error()

		return BrokenUnicode, Start, Offset, StartLine, StartLine, Payload
	end

	Offset = Position + Length

	return Kind, Start, Position + Length, StartLine, StartLine, Payload
end

return { Reset = Reset, Next = Next, GetHotComments = GetHotComments, PeekBrace = PeekBrace }
