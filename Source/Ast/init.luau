--!strict
--!optimize 2
--!native

--[[
	Parses Luau source into the syntax tree the compiler consumes, throwing upstream's first syntax error.

	Invariants
		Accepts and rejects exactly what the upstream parser does with its command-line defaults; the first error matches
		upstream in position and message, so there is no recovery.

	Design Notes
		Token state is scalar module locals refilled from the lexer; `Ahead*` holds the one buffered lookahead token.
		Functions that close a recursion cycle live on `Parser`.
]]

const Lexer = require("@self/Lexer")
const Syntax = require("@self/Syntax")

--// values of `Lexeme::Type`, spelled as literals so comparisons fold
const Eof = 0
const OpenParen = 40
const CloseParen = 41
const Hash = 35
const Ampersand = 38
const Comma = 44
const Minus = 45
const Dot = 46
const Colon = 58
const Semicolon = 59
const Less = 60
const Equals = 61
const Greater = 62
const Question = 63
const OpenBracket = 91
const CloseBracket = 93
const OpenBrace = 123
const Pipe = 124
const CloseBrace = 125
const Bang = 33
const Dot3 = 262
const SkinnyArrow = 263
const DoubleColon = 264
const InterpStringBegin = 266
const InterpStringMid = 267
const InterpStringEnd = 268
const InterpStringSimple = 269
const AddAssign = 270
const ConcatAssign = 277
const RawString = 278
const QuotedString = 279
const Number = 280
const Name = 281
const Attribute = 284
const AttributeOpen = 285
const BrokenString = 286
const BrokenUnicode = 288
const BrokenInterpDoubleBrace = 289
const ReservedBreak = 292
const ReservedDo = 293
const ReservedElse = 294
const ReservedElseif = 295
const ReservedEnd = 296
const ReservedFalse = 297
const ReservedFor = 298
const ReservedFunction = 299
const ReservedIf = 300
const ReservedIn = 301
const ReservedLocal = 302
const ReservedNil = 303
const ReservedNot = 304
const ReservedRepeat = 306
const ReservedReturn = 307
const ReservedThen = 308
const ReservedTrue = 309
const ReservedUntil = 310
const ReservedWhile = 311

--// node kinds, see `Syntax`
const ExprGroup = 1
const ExprConstantNil = 2
const ExprConstantBool = 3
const ExprConstantNumber = 4
const ExprConstantString = 5
const ExprLocal = 6
const ExprGlobal = 7
const ExprVarargs = 8
const ExprCall = 9
const ExprMethodCall = 10
const ExprIndexName = 11
const ExprIndexExpr = 12
const ExprFunction = 13
const ExprTable = 14
const ExprTypeAssertion = 15
const ExprIfElse = 16
const ExprInterpString = 17
const ExprInstantiate = 18
const FirstUnary = 19
const FirstBinary = 22
const StatBlock = 38
const StatIf = 39
const StatWhile = 40
const StatRepeat = 41
const StatBreak = 42
const StatContinue = 43
const StatReturn = 44
const StatExpr = 45
const StatLocal = 46
const StatFor = 47
const StatForIn = 48
const StatAssign = 49
const StatFunction = 50
const StatLocalFunction = 51
const StatTypeAlias = 52
const StatTypeFunction = 53
const FirstCompound = 54
const TypeReference = 62
const TypeTable = 63
const TypeUnion = 64
const TypeGroup = 65
const TypeFunction = 66
const TypeIntersection = 67
const TypeOptional = 68
const TypeSingletonBool = 69
const TypeSingletonString = 70
const TypeTypeof = 71
const TypeIndexer = 72
const TypePackExplicit = 73
const TypePackVariadic = 74
const TypePackGeneric = 75
const StatClass = 76

--// class declaration modifiers, see `Syntax`
const DeclareNone = 0
const DeclareLocal = 1
const DeclareConst = 2
const DeclareExport = 3

const RecursionLimit = 1000
const TypeLengthLimit = 1000
const UnaryPriority = 8
const OffsetLimit = 2 ^ 24
-- from Parser.cpp:kMaxClassPrivateProperties
const MaxClassPrivateMembers = 255

-- from Parser.cpp:kAllowedMetamethods
const AllowedMetamethods = {
	__init = true,
	__call = true,
	__concat = true,
	__unm = true,
	__add = true,
	__sub = true,
	__mul = true,
	__div = true,
	__mod = true,
	__pow = true,
	__tostring = true,
	__eq = true,
	__lt = true,
	__le = true,
	__iter = true,
	__len = true,
	__idiv = true,
}

-- from Parser.cpp:kExplicitlyDisallowedMetamethods
const DisallowedMetamethods = {
	__index = true,
	__newindex = true,
	__mode = true,
	__metatable = true,
	__type = true,
}

const TokenNames = {
	[0] = "<eof>",
	[257] = "'=='",
	[258] = "'<='",
	[259] = "'>='",
	[260] = "'~='",
	[261] = "'..'",
	[262] = "'...'",
	[263] = "'->'",
	[264] = "'::'",
	[265] = "'//'",
	[270] = "'+='",
	[271] = "'-='",
	[272] = "'*='",
	[273] = "'/='",
	[274] = "'//='",
	[275] = "'%='",
	[276] = "'^='",
	[277] = "'..='",
	[282] = "comment",
	[285] = "'@['",
	[286] = "malformed string",
	[287] = "unfinished comment",
	[289] = "'{{', which is invalid (did you mean '\\{'?)",
	[291] = "'and'",
	[292] = "'break'",
	[293] = "'do'",
	[294] = "'else'",
	[295] = "'elseif'",
	[296] = "'end'",
	[297] = "'false'",
	[298] = "'for'",
	[299] = "'function'",
	[300] = "'if'",
	[301] = "'in'",
	[302] = "'local'",
	[303] = "'nil'",
	[304] = "'not'",
	[305] = "'or'",
	[306] = "'repeat'",
	[307] = "'return'",
	[308] = "'then'",
	[309] = "'true'",
	[310] = "'until'",
	[311] = "'while'",
}

--// token kind to binary operator, see `Syntax`
const BinaryOps = {
	[43] = 0,
	[45] = 1,
	[42] = 2,
	[47] = 3,
	[265] = 4,
	[37] = 5,
	[94] = 6,
	[261] = 7,
	[260] = 8,
	[257] = 9,
	[60] = 10,
	[258] = 11,
	[62] = 12,
	[259] = 13,
	[291] = 14,
	[305] = 15,
}

const LeftPriority = { [0] = 6, 6, 7, 7, 7, 7, 10, 5, 3, 3, 3, 3, 3, 3, 2, 1 }
const RightPriority = { [0] = 6, 6, 7, 7, 7, 7, 9, 4, 3, 3, 3, 3, 3, 3, 2, 1 }

const Escapes = {
	[97] = "\a",
	[98] = "\b",
	[102] = "\f",
	[110] = "\n",
	[114] = "\r",
	[116] = "\t",
	[118] = "\v",
}

type Match = { Kind: number, Offset: number, Line: number }
type FunctionState = { vararg: boolean, loopDepth: number }

--// the functions that call each other in cycles, and the entry point
type Mutual = {
	Expr: (Limit: number) -> number,
	IfElse: () -> number,
	SimpleType: (AllowPack: boolean) -> (number, number),
	TypeSuffix: (First: number, BeginStart: number, BeginLine: number) -> number,
	SimpleTypeOrPack: () -> number,
	Type: () -> number,
	ReturnType: () -> number,
	If: () -> number,
	BlockNoScope: () -> number,
	Block: () -> number,
	Parse: (Text: string, UserDefinedClasses: boolean?) -> Syntax.Tree,
}

type Attributes = { names: { [string]: boolean }, location: vector }

local LineStarts: { number } = {}

local Kind = 0
local Start = 0
local Stop = 0
local Line = 0
local EndLine = 0
local Payload = ""

local PreviousStart = 0
local PreviousStop = 0
local PreviousLine = 0
local PreviousEndLine = 0

local HasAhead = false
local AheadKind = 0
local AheadStart = 0
local AheadStop = 0
local AheadLine = 0
local AheadEndLine = 0
local AheadPayload = ""

local Recursion = 0
local TypeFunctionDepth = 0
local HasModuleReturn = false
--// upstream's `DebugLuauUserDefinedClasses`
local Classes = false
local InClassMethodBody = false
local SuspectKind = 0
local SuspectLine = 0
local FunctionStack: { FunctionState } = {}
local LocalMap: { [string]: number? } = {}
local LocalStack: { number } = {}
local ShadowStack: { number } = {}
local ConstLocals: { [number]: boolean } = {}
--// gathered while parsing so the compiler need not walk the tree for them
local Functions: { number } = {}
local Calls: { number } = {}
local MentionsFenv = false
local ExportedNames: { [string]: boolean } = {}
local HasExports = false

--// the tree: one vector per node, indexed by node id; 0 is "no node"
local Nodes: { vector } = {}
local Locations: { vector } = {}
local NodeCount = 0
--// every child list is a count followed by its entries; list 1 is empty
local Lists: { number } = {}
local ListCount = 0
local Pending: { number } = {}
local PendingCount = 0
local Strings: { string } = {}
local Numbers: { number } = {}
local FunctionRecords: { Syntax.FunctionRecord } = {}
local Aliases: { Syntax.AliasRecord } = {}
local LocalNames: { string } = {}
local LocalLocations: { vector } = {}
local LocalAnnotations: { number } = {}
local LocalDepths: { vector } = {}
local LocalExported: { boolean } = {}
local ClassRecords: { Syntax.ClassRecord } = {}
local PrivateAccess: { [number]: boolean } = {}
local TableCalls: { [number]: boolean } = {}

const Parser: Mutual = {} :: Mutual

const function Emit(Data: vector, Location: vector): number
	NodeCount += 1
	Nodes[NodeCount] = Data
	Locations[NodeCount] = Location

	return NodeCount
end

const function Push(Entry: number)
	PendingCount += 1
	Pending[PendingCount] = Entry
end

--// moves the entries pushed since `Base` into a list
const function FinishList(Base: number): number
	const Count = PendingCount - Base

	if Count == 0 then
		return 1
	end

	const At = ListCount + 1

	Lists[At] = Count

	for Index = 1, Count do
		Lists[At + Index] = Pending[Base + Index]
	end

	ListCount = At + Count
	PendingCount = Base

	return At
end

const function AddString(Value: string): number
	table.insert(Strings, Value)

	return #Strings
end

const function NextToken()
	PreviousStart = Start
	PreviousStop = Stop
	PreviousLine = Line
	PreviousEndLine = EndLine

	if HasAhead then
		HasAhead = false
		Kind = AheadKind
		Start = AheadStart
		Stop = AheadStop
		Line = AheadLine
		EndLine = AheadEndLine
		Payload = AheadPayload
	else
		Kind, Start, Stop, Line, EndLine, Payload = Lexer.Next()
	end
end

--// the kind of the token after the current one
const function Peek(): number
	if not HasAhead then
		HasAhead = true
		AheadKind, AheadStart, AheadStop, AheadLine, AheadEndLine, AheadPayload = Lexer.Next()
	end

	return AheadKind
end

const function Raise(Offset: number, ErrorLine: number, Message: string): never
	return Syntax.Raise("SyntaxError", LineStarts, Offset, ErrorLine, Message)
end

const function RaiseAt(Location: vector, Message: string): never
	return Raise(Location.x, Location.z, Message)
end

const function RaiseHere(Message: string): never
	return Raise(Start, Line, Message)
end

const function CurrentLocation(): vector
	return vector.create(Start, Stop, Line)
end

-- from Lexer.cpp:toString
const function Describe(TokenKind: number, Data: string?): string
	if const Fixed = TokenNames[TokenKind] then
		return Fixed
	elseif TokenKind == Name then
		return if Data then `'{Data}'` else "identifier"
	elseif TokenKind == RawString or TokenKind == QuotedString then
		return if Data then `"{Data}"` else "string"
	elseif TokenKind == Number then
		return if Data then `'{Data}'` else "number"
	elseif TokenKind == InterpStringBegin then
		return if Data then `\`{Data}\{` else "the beginning of an interpolated string"
	elseif TokenKind == InterpStringMid then
		return if Data then `\}{Data}\{` else "the middle of an interpolated string"
	elseif TokenKind == InterpStringEnd then
		return if Data then `\}{Data}\`` else "the end of an interpolated string"
	elseif TokenKind == InterpStringSimple then
		return if Data then `\`{Data}\`` else "interpolated string"
	elseif TokenKind == Attribute then
		return if Data then `'{Data}'` else "attribute"
	elseif TokenKind == BrokenUnicode then
		const Codepoint = tonumber(Data)

		if Codepoint == nil then
			return "invalid UTF-8 sequence"
		end

		--// loaded here so successful parses never pay for the table
		const Confusables = require("@self/Confusables")
		const Hexadecimal = string.format("%x", Codepoint)

		if const Lookalike = Confusables[Codepoint] then
			return `Unicode character U+{Hexadecimal} (did you mean '{Lookalike}'?)`
		end

		return `Unicode character U+{Hexadecimal}`
	end

	return `'{string.char(TokenKind)}'`
end

const function DescribeCurrent(): string
	return Describe(Kind, Payload)
end

-- from Parser.cpp:expectAndConsumeFail
const function ExpectFail(Expected: number, Context: string?): never
	if Context then
		RaiseHere(`Expected {Describe(Expected)} when parsing {Context}, got {DescribeCurrent()}`)
	end

	return RaiseHere(`Expected {Describe(Expected)}, got {DescribeCurrent()}`)
end

const function Expect(Expected: number, Context: string?)
	if Kind ~= Expected then
		ExpectFail(Expected, Context)
	end

	NextToken()
end

const function CurrentMatch(): Match
	return { Kind = Kind, Offset = Start, Line = Line }
end

-- from Parser.cpp:expectMatchAndConsumeFail
const function ExpectMatchFail(Expected: number, Opening: Match, Extra: string): never
	const Where = if Line == Opening.Line then `column {Opening.Offset - LineStarts[Opening.Line + 1] + 1}` else `line {Opening.Line + 1}`

	return RaiseHere(`Expected {Describe(Expected)} (to close {Describe(Opening.Kind)} at {Where}), got {DescribeCurrent()}{Extra}`)
end

const function ExpectMatch(Expected: number, Opening: Match)
	if Kind ~= Expected then
		ExpectMatchFail(Expected, Opening, "")
	end

	NextToken()
end

-- from Parser.cpp:expectMatchEndAndConsume, expectMatchEndAndConsumeFailWithLookahead
const function ExpectMatchEnd(Expected: number, Opening: Match)
	if Kind ~= Expected then
		if SuspectKind ~= Eof and SuspectLine > Opening.Line then
			ExpectMatchFail(Expected, Opening, `; did you forget to close {Describe(SuspectKind)} at line {SuspectLine + 1}?`)
		end

		ExpectMatchFail(Expected, Opening, "")
	end

	--// closing on another line and column hints at misleading indentation, which explains a later mismatch
	if Line ~= Opening.Line and Start - LineStarts[Line + 1] ~= Opening.Offset - LineStarts[Opening.Line + 1] and SuspectLine < Opening.Line then
		SuspectKind = Opening.Kind
		SuspectLine = Opening.Line
	end

	NextToken()
end

-- from Parser.cpp:incrementRecursionCounter
const function IncrementRecursion(Context: string)
	Recursion += 1

	if Recursion > RecursionLimit then
		RaiseHere(`Exceeded allowed recursion depth; simplify your {Context} to make the code compile`)
	end
end

-- from Parser.cpp:parseName, parseNameOpt, parseIndexName
const function ParseName(Context: string?): (string, vector)
	if Kind ~= Name then
		if Context then
			RaiseHere(`Expected identifier when parsing {Context}, got {DescribeCurrent()}`)
		end

		RaiseHere(`Expected identifier, got {DescribeCurrent()}`)
	end

	const Text = Payload
	const Location = CurrentLocation()

	NextToken()

	return Text, Location
end

const function IsContextualKeyword(Word: string): boolean
	return Kind == Name and Payload == Word
end

--// a single leading underscore; `_` alone counts
-- from Parser.cpp:isPrivateFieldName
const function IsPrivateFieldName(Text: string): boolean
	return string.byte(Text, 1) == 95 and string.byte(Text, 2) ~= 95
end

--// whether the current token starts a class declaration after `local`, `const` or `export`
-- from Parser.cpp:atClassKeyword
const function AtClassKeyword(): boolean
	if Kind ~= Name then
		return false
	elseif Payload == "class" then
		return Peek() == Name
	elseif Payload == "open" then
		return Peek() == Name and AheadPayload == "class"
	end

	return false
end

-- from Parser.cpp:blockFollow
const function IsBlockFollow(): boolean
	return Kind == Eof or Kind == ReservedElse or Kind == ReservedElseif or Kind == ReservedEnd or Kind == ReservedUntil
end

-- from Parser.cpp:shouldParseTypePack
const function ShouldParseTypePack(): boolean
	return Kind == Dot3 or (Kind == Name and Peek() == Dot3)
end

const function IsTypeFollow(): boolean
	return Kind == Pipe or Kind == Question or Kind == Ampersand
end

-- from Parser.cpp:pushLocal
const function PushLocal(Binding: number)
	const Frame = FunctionStack[#FunctionStack]
	const LocalName = LocalNames[Binding]

	LocalDepths[Binding] = vector.create(#FunctionStack - 1, Frame.loopDepth, 0)
	table.insert(ShadowStack, LocalMap[LocalName] or 0)
	table.insert(LocalStack, Binding)
	LocalMap[LocalName] = Binding
end

-- from Parser.cpp:restoreLocals
const function RestoreLocals(Count: number)
	for Index = #LocalStack, Count + 1, -1 do
		const Shadow = ShadowStack[Index]

		LocalMap[LocalNames[LocalStack[Index]]] = if Shadow ~= 0 then Shadow else nil
		LocalStack[Index] = nil
		ShadowStack[Index] = nil
	end
end

-- from Ast.h:AstLocal
const function NewLocal(LocalName: string, Location: vector, Annotation: number, IsConst: boolean): number
	table.insert(LocalNames, LocalName)

	const Binding = #LocalNames

	LocalLocations[Binding] = Location
	LocalAnnotations[Binding] = Annotation
	LocalDepths[Binding] = vector.zero
	LocalExported[Binding] = false

	if IsConst then
		ConstLocals[Binding] = true
	end

	return Binding
end

const function EnterLoop()
	FunctionStack[#FunctionStack].loopDepth += 1
end

const function LeaveLoop()
	FunctionStack[#FunctionStack].loopDepth -= 1
end

-- from Lexer.cpp:toUtf8, fixupQuotedString
const function UnescapeString(Data: string): string?
	if not string.find(Data, "\\", 1, true) then
		return Data
	end

	const Size = #Data
	const Parts: { string } = {}
	local Index = 1

	while Index <= Size do
		const Slash = string.find(Data, "\\", Index, true)

		if Slash == nil then
			table.insert(Parts, string.sub(Data, Index))

			break
		end

		if Slash > Index then
			table.insert(Parts, string.sub(Data, Index, Slash - 1))
		end

		if Slash == Size then
			return nil
		end

		const Escape = string.byte(Data, Slash + 1)

		Index = Slash + 2

		if Escape == 10 then
			table.insert(Parts, "\n")
		elseif Escape == 13 then
			table.insert(Parts, "\n")

			if string.byte(Data, Index) == 10 then
				Index += 1
			end
		elseif Escape == 120 then
			const Digits = string.match(Data, "^%x%x", Index)

			if Digits == nil then
				return nil
			end

			table.insert(Parts, string.char(tonumber(Digits, 16) :: number))
			Index += 2
		elseif Escape == 122 then
			Index = (string.find(Data, "[^ \t\r\n\v\f]", Index) or Size + 1)
		elseif Escape == 117 then
			if Index + 2 > Size or string.byte(Data, Index) ~= 123 or string.byte(Data, Index + 1) == 125 then
				return nil
			end

			Index += 1

			local Codepoint = 0

			for _ = 1, 16 do
				const Digit = tonumber(string.sub(Data, Index, Index), 16)

				if Digit == nil then
					break
				end

				--// upstream accumulates in 32 bits, so long escapes wrap
				Codepoint = (Codepoint * 16 + Digit) % 0x100000000
				Index += 1
			end

			if string.byte(Data, Index) ~= 125 or Codepoint >= 0x110000 then
				return nil
			end

			Index += 1

			table.insert(Parts, utf8.char(Codepoint))
		elseif Escape >= 48 and Escape <= 57 then
			const Digits = string.match(Data, "^%d%d?%d?", Slash + 1) :: string
			const Code = tonumber(Digits) :: number

			if Code > 255 then
				return nil
			end

			table.insert(Parts, string.char(Code))
			Index = Slash + 1 + #Digits
		else
			table.insert(Parts, Escapes[Escape] or string.char(Escape))
		end
	end

	return table.concat(Parts)
end

-- from Lexer.cpp:fixupMultilineString
const function NormalizeLongString(Data: string): string
	local Contents = Data

	if string.byte(Contents, 1) == 10 then
		Contents = string.sub(Contents, 2)
	elseif string.byte(Contents, 1) == 13 and string.byte(Contents, 2) == 10 then
		Contents = string.sub(Contents, 3)
	end

	if string.find(Contents, "\r", 1, true) then
		Contents = string.gsub(Contents, "\r\n", "\n")
	end

	return Contents
end

--// consumes the current string token; returns nil when an escape is malformed
-- from Parser.cpp:parseCharArray
const function ParseCharArray(): string?
	const Value = if Kind == RawString then NormalizeLongString(Payload) else UnescapeString(Payload)

	NextToken()

	return Value
end

-- from Parser.cpp:parseString
const function ParseString(): number
	const Location = CurrentLocation()
	const Value = ParseCharArray()

	if Value == nil then
		RaiseAt(Location, "String literal contains malformed escape sequence")
	end

	return Emit(vector.create(ExprConstantString, AddString(Value :: string), 0), Location)
end

--// `strtoull` over a whole digit string: rounds once to the nearest double and saturates past 64 bits
const function ParseInteger(Digits: string, Base: number): number?
	const Pattern = if Base == 2 then "^[01]+$" else "^%x+$"

	if not string.find(Digits, Pattern) then
		return nil
	end

	const Significant = string.match(Digits, "^0*(.*)$") :: string
	const PerHalf = if Base == 2 then 32 else 8

	if #Significant > PerHalf * 2 then
		return 2 ^ 64
	end

	const Split = math.max(#Significant - PerHalf, 0)
	const High = if Split > 0 then tonumber(string.sub(Significant, 1, Split), Base) :: number else 0
	const Low = if #Significant > 0 then tonumber(string.sub(Significant, Split + 1), Base) :: number else 0

	return High * 0x100000000 + Low
end

-- from Parser.cpp:parseNumber, parseDouble, parseInteger
const function ParseNumber(): number
	const Location = CurrentLocation()
	const Text = if string.find(Payload, "_", 1, true) then string.gsub(Payload, "_", "") else Payload
	const Prefix = if #Text > 2 then string.sub(Text, 1, 2) else ""
	local Value: number? = nil

	if Prefix == "0b" or Prefix == "0B" then
		Value = ParseInteger(string.sub(Text, 3), 2)
	elseif Prefix == "0x" or Prefix == "0X" then
		Value = ParseInteger(string.sub(Text, 3), 16)
	else
		Value = tonumber(Text)
	end

	NextToken()

	if Value == nil then
		RaiseAt(Location, "Malformed number")
	end

	table.insert(Numbers, Value :: number)

	return Emit(vector.create(ExprConstantNumber, #Numbers, 0), Location)
end

-- from Parser.cpp:parseNameExpr
const function ParseNameExpr(Context: string): number
	const Text, Location = ParseName(Context)

	if const Binding = LocalMap[Text] then
		const Depth = LocalDepths[Binding].x

		if Depth < TypeFunctionDepth then
			RaiseHere(`Type function cannot reference outer local '{Text}'`)
		end

		return Emit(vector.create(ExprLocal, Binding, if Depth ~= #FunctionStack - 1 then 1 else 0), Location)
	end

	if Text == "getfenv" or Text == "setfenv" then
		MentionsFenv = true
	end

	return Emit(vector.create(ExprGlobal, AddString(Text), 0), Location)
end

-- from Parser.cpp:parseBinding, parseOptionalType
const function ParseBinding(IsConst: boolean): number
	const Text, Location = ParseName("variable name")
	local Annotation = 0

	if Kind == Colon then
		NextToken()
		Annotation = Parser.Type()
	end

	return NewLocal(Text, Location, Annotation, IsConst)
end

-- from Parser.cpp:parseVariadicArgumentTypePack
const function ParseVariadicArgumentTypePack(): number
	if Kind == Name and Peek() == Dot3 then
		const Location = select(2, ParseName("generic name"))
		const PackStop = Stop

		Expect(Dot3, "generic type pack annotation")

		return Emit(vector.create(TypePackGeneric, 0, 0), vector.create(Location.x, PackStop, Location.z))
	end

	const Annotation = Parser.Type()

	return Emit(vector.create(TypePackVariadic, 0, 0), Locations[Annotation])
end

-- from Parser.cpp:parseTypePack
const function ParseTypePack(): number
	if Kind == Dot3 then
		const PackStart = Start
		const PackLine = Line

		NextToken()

		const Annotation = Parser.Type()

		return Emit(vector.create(TypePackVariadic, 0, 0), vector.create(PackStart, Locations[Annotation].y, PackLine))
	end

	return ParseVariadicArgumentTypePack()
end

--// pushes the bindings; returns whether the list ends in `...`
-- from Parser.cpp:parseBindingList
const function ParseBindingList(AllowDot3: boolean, IsConst: boolean): boolean
	while true do
		if Kind == Dot3 and AllowDot3 then
			NextToken()

			if Kind == Colon then
				NextToken()
				ParseVariadicArgumentTypePack()
			end

			return true
		end

		Push(ParseBinding(IsConst))

		if Kind ~= Comma then
			return false
		end

		NextToken()
	end
end

--// pushes the types; returns the tail pack or 0, and whether any entry was named
-- from Parser.cpp:parseTypeList
const function ParseTypeList(): (number, boolean)
	local Named = false

	while true do
		if ShouldParseTypePack() then
			return ParseTypePack(), Named
		end

		if Kind == Name and Peek() == Colon then
			Named = true
			NextToken()
			Expect(Colon)
		end

		Push(Parser.Type())

		if Kind ~= Comma then
			return 0, Named
		end

		NextToken()

		if Kind == CloseParen then
			RaiseHere("Expected type after ',' but got ')' instead")
		end
	end
end

--// type arguments are parsed for their errors only
-- from Parser.cpp:parseTypeParams
const function ParseTypeParams()
	if Kind ~= Less then
		return
	end

	const Opening = CurrentMatch()
	local Count = 0

	NextToken()

	while true do
		if ShouldParseTypePack() then
			ParseTypePack()
		elseif Kind == OpenParen then
			const GroupStart = Start
			const GroupLine = Line
			const Inner, Pack = Parser.SimpleType(true)

			if Pack == 0 then
				Parser.TypeSuffix(Inner, GroupStart, GroupLine)
			elseif Nodes[Pack].x == TypePackExplicit then
				const Explicit = Nodes[Pack]
				const Members = Explicit.y

				--// a one-type pack followed by `|`, `&` or `?` was a parenthesized type
				if Explicit.z == 0 and Lists[Members] == 1 and IsTypeFollow() then
					const Group = Emit(vector.create(TypeGroup, Lists[Members + 1], 0), vector.create(GroupStart, PreviousStop, GroupLine))

					Parser.TypeSuffix(Group, GroupStart, GroupLine)
				end
			end
		elseif Kind == Greater and Count == 0 then
			break
		else
			Parser.Type()
		end

		Count += 1

		if Kind ~= Comma then
			break
		end

		NextToken()
	end

	ExpectMatch(Greater, Opening)
end

--// returns the generic type names and how many generics and generic packs were declared; defaults are parsed for errors only
-- from Parser.cpp:parseGenericTypeList
const function ParseGenericTypeList(WithDefaults: boolean): ({ string }, number)
	const Names: { string } = {}
	local Count = 0

	if Kind ~= Less then
		return Names, Count
	end

	const Opening = CurrentMatch()
	local SeenPack = false
	local SeenDefault = false

	NextToken()

	while true do
		const Text = ParseName()

		Count += 1

		if Kind == Dot3 or SeenPack then
			SeenPack = true

			if Kind ~= Dot3 then
				RaiseHere("Generic types come before generic type packs")
			end

			NextToken()

			if WithDefaults and Kind == Equals then
				SeenDefault = true
				NextToken()

				if ShouldParseTypePack() then
					ParseTypePack()
				else
					const Default = Parser.SimpleTypeOrPack()

					if Default ~= 0 then
						RaiseAt(Locations[Default], "Expected type pack after '=', got type")
					end
				end
			elseif SeenDefault then
				RaiseHere("Expected default type pack after type pack name")
			end
		else
			if WithDefaults and Kind == Equals then
				SeenDefault = true
				NextToken()
				Parser.Type()
			elseif SeenDefault then
				RaiseHere("Expected default type after type name")
			end

			table.insert(Names, Text)
		end

		if Kind ~= Comma then
			break
		end

		NextToken()

		if Kind == Greater then
			RaiseHere("Expected type after ',' but got '>' instead")
		end
	end

	ExpectMatch(Greater, Opening)

	return Names, Count
end

-- from Parser.cpp:parseTableIndexer
const function ParseTableIndexer(Opening: Match): number
	const IndexType = Parser.Type()

	ExpectMatch(CloseBracket, Opening)
	Expect(Colon, "table field")

	const ResultType = Parser.Type()

	return Emit(vector.create(TypeIndexer, IndexType, ResultType), vector.create(Opening.Offset, Locations[ResultType].y, Opening.Line))
end

--// properties are listed as (name, type) pairs
-- from Parser.cpp:parseTableType
const function ParseTableType(): number
	IncrementRecursion("type annotation")

	const Base = PendingCount
	local Indexer = 0
	const TableStart = Start
	const TableLine = Line
	const Opening = CurrentMatch()

	Expect(OpenBrace, "table type")

	while Kind ~= CloseBrace do
		if Kind == Name and Peek() ~= Colon and (Payload == "read" or Payload == "write") then
			NextToken()
		end

		if Kind == OpenBracket then
			const Bracket = CurrentMatch()

			NextToken()

			if (Kind == RawString or Kind == QuotedString) and Peek() == CloseBracket then
				const PropName = ParseCharArray()

				ExpectMatch(CloseBracket, Bracket)
				Expect(Colon, "table field")

				const PropType = Parser.Type()

				if PropName == nil or string.find(PropName, "\0", 1, true) then
					Raise(Bracket.Offset, Bracket.Line, "String literal contains malformed escape sequence or \\0")
				end

				Push(AddString(PropName :: string))
				Push(PropType)
			elseif Indexer ~= 0 then
				const Duplicate = ParseTableIndexer(Bracket)

				RaiseAt(Locations[Duplicate], "Cannot have more than one table indexer")
			else
				Indexer = ParseTableIndexer(Bracket)
			end
		elseif PendingCount == Base and Indexer == 0 and not (Kind == Name and Peek() == Colon) then
			--// `{T}` is `{[number]: T}`
			const ResultType = Parser.Type()
			const IndexType = Emit(vector.create(TypeReference, AddString("number"), 0), vector.create(TableStart, TableStart, TableLine))

			Indexer = Emit(vector.create(TypeIndexer, IndexType, ResultType), Locations[ResultType])

			break
		else
			const PropName = ParseName("table field")

			Expect(Colon, "table field")

			const PropType = Parser.Type()

			Push(AddString(PropName))
			Push(PropType)
		end

		if Kind == Comma or Kind == Semicolon then
			NextToken()
		elseif Kind ~= CloseBrace then
			break
		end
	end

	const TableStop = Stop

	ExpectMatch(CloseBrace, Opening)

	return Emit(vector.create(TypeTable, FinishList(Base), Indexer), vector.create(TableStart, TableStop, TableLine))
end

--// `HasHead` is whether generics or parameters were written
-- from Parser.cpp:parseFunctionTypeTail
const function ParseFunctionTypeTail(BeginStart: number, BeginLine: number, HasHead: boolean): number
	IncrementRecursion("type annotation")

	if Kind == Colon then
		RaiseHere("Return types in function type annotations are written after '->' instead of ':'")
	elseif Kind ~= SkinnyArrow and not HasHead then
		Raise(BeginStart, BeginLine, "Expected '->' after '()' when parsing function type; did you mean 'nil'?")
	else
		Expect(SkinnyArrow, "function type")
	end

	const ReturnType = Parser.ReturnType()

	return Emit(vector.create(TypeFunction, 0, 0), vector.create(BeginStart, Locations[ReturnType].y, BeginLine))
end

-- from Parser.cpp:parseFunctionType
const function ParseFunctionType(AllowPack: boolean): (number, number)
	IncrementRecursion("type annotation")

	local ForceFunction = Kind == Less
	const BeginStart = Start
	const BeginStop = Stop
	const BeginLine = Line
	const GenericCount = select(2, ParseGenericTypeList(false))
	const ParameterStart = CurrentMatch()

	Expect(OpenParen, "function parameters")

	const Base = PendingCount
	local Tail = 0
	local Named = false

	if Kind ~= CloseParen then
		Tail, Named = ParseTypeList()
	end

	const Parameters = FinishList(Base)
	const ParameterCount = Lists[Parameters]
	const CloseStop = Stop

	ExpectMatch(CloseParen, ParameterStart)

	if Named then
		ForceFunction = true
	end

	const HasReturnIntroducer = Kind == SkinnyArrow or Kind == Colon

	if ParameterCount == 1 and Tail == 0 and not ForceFunction and not HasReturnIntroducer then
		if AllowPack then
			return 0, Emit(vector.create(TypePackExplicit, Parameters, 0), vector.create(BeginStart, BeginStop, BeginLine))
		end

		return Emit(vector.create(TypeGroup, Lists[Parameters + 1], 0), vector.create(ParameterStart.Offset, CloseStop, ParameterStart.Line)), 0
	end

	if not ForceFunction and not HasReturnIntroducer and AllowPack then
		return 0, Emit(vector.create(TypePackExplicit, Parameters, Tail), vector.create(BeginStart, BeginStop, BeginLine))
	end

	return ParseFunctionTypeTail(BeginStart, BeginLine, GenericCount > 0 or ParameterCount > 0), 0
end

-- from Parser.cpp:parseInterpString
const function ParseInterpString(): number
	const Sections: { number } = {}
	const Expressions: { number } = {}
	const BeginStart = Start
	const BeginLine = Line
	local LastStop = 0
	local LastStart = 0
	local LastLine = 0

	while true do
		const Section = Kind
		const Value = UnescapeString(Payload)

		LastStart = Start
		LastStop = Stop
		LastLine = Line

		if Value == nil then
			Raise(BeginStart, BeginLine, "Interpolated string literal contains malformed escape sequence")
		end

		NextToken()
		table.insert(Sections, AddString(Value :: string))

		if Section == InterpStringEnd or Section == InterpStringSimple then
			break
		end

		if Kind == InterpStringMid or Kind == InterpStringEnd then
			Raise(LastStart, LastLine, "Malformed interpolated string, expected expression inside '{}'")
		elseif Kind == BrokenString then
			Raise(LastStart, LastLine, "Malformed interpolated string; did you forget to add a '`'?")
		end

		table.insert(Expressions, Parser.Expr(0))

		if Kind == BrokenInterpDoubleBrace then
			Raise(LastStart, LastLine, "Double braces are not permitted within interpolated strings; did you mean '\\{'?")
		elseif Kind == BrokenString or Kind == Eof then
			if Kind == BrokenString then
				NextToken()
			end

			const Brace = Lexer.PeekBrace()

			if Brace then
				Raise(PreviousStart, PreviousLine, "Malformed interpolated string; did you forget to add a '}'?")
			elseif Brace == nil then
				Raise(PreviousStart, PreviousLine, "Malformed interpolated string; did you forget to add a '`'?")
			end

			LastStop = PreviousStop

			break
		elseif Kind ~= InterpStringBegin and Kind ~= InterpStringMid and Kind ~= InterpStringEnd then
			Raise(LastStart, LastLine, `Malformed interpolated string, got {DescribeCurrent()}`)
		end
	end

	const SectionBase = PendingCount

	for _, Section in Sections do
		Push(Section)
	end

	const SectionList = FinishList(SectionBase)
	const ExpressionBase = PendingCount

	for _, Expression in Expressions do
		Push(Expression)
	end

	return Emit(vector.create(ExprInterpString, SectionList, FinishList(ExpressionBase)), vector.create(BeginStart, LastStop, BeginLine))
end

--// items are listed as (item kind, key or 0, value) triples
-- from Parser.cpp:parseTableConstructor
const function ParseTableConstructor(): number
	const Base = PendingCount
	const TableStart = Start
	const TableLine = Line
	const Opening = CurrentMatch()

	Expect(OpenBrace, "table literal")

	while Kind ~= CloseBrace do
		if Kind == OpenBracket then
			const Bracket = CurrentMatch()

			NextToken()

			const Key = Parser.Expr(0)

			ExpectMatch(CloseBracket, Bracket)
			Expect(Equals, "table field")

			const Value = Parser.Expr(0)

			Push(2)
			Push(Key)
			Push(Value)
		elseif Kind == Name and Peek() == Equals then
			const FieldName, Location = ParseName("table field")

			Expect(Equals, "table field")

			const Key = Emit(vector.create(ExprConstantString, AddString(FieldName), 0), Location)
			const Value = Parser.Expr(0)
			const Data = Nodes[Value]

			if Data.x == ExprFunction then
				FunctionRecords[Data.z].debugname = FieldName
			end

			Push(1)
			Push(Key)
			Push(Value)
		else
			const Value = Parser.Expr(0)

			Push(0)
			Push(0)
			Push(Value)
		end

		if Kind == Comma or Kind == Semicolon then
			NextToken()
		elseif Kind == OpenBracket or Kind == Name then
			RaiseHere("Expected ',' after table constructor element")
		elseif Kind ~= CloseBrace then
			break
		end
	end

	const TableStop = Stop

	ExpectMatch(CloseBrace, Opening)

	return Emit(vector.create(ExprTable, FinishList(Base), 0), vector.create(TableStart, TableStop, TableLine))
end

--// pushes the expressions
-- from Parser.cpp:parseExprList
const function ParseExprList()
	Push(Parser.Expr(0))

	while Kind == Comma do
		NextToken()

		if Kind == CloseParen then
			RaiseHere("Expected expression after ',' but got ')' instead")
		end

		Push(Parser.Expr(0))
	end
end

--// returns the arguments and the offset after the `)`, table or string
-- from Parser.cpp:parseFunctionArgs, parseCallList
const function ParseCallList(): (number, number)
	const Base = PendingCount

	if Kind == OpenParen then
		const Opening = CurrentMatch()

		NextToken()

		if Kind ~= CloseParen then
			ParseExprList()
		end

		const CloseStop = Stop

		ExpectMatch(CloseParen, Opening)

		return FinishList(Base), CloseStop
	end

	const Argument = if Kind == OpenBrace then ParseTableConstructor() else ParseString()

	Push(Argument)

	return FinishList(Base), Locations[Argument].y
end

--// `FunctionEndLine` is the line `Function` ends on
-- from Parser.cpp:parseFunctionArgs, reportFunctionArgsError, reportAmbiguousCallError
const function ParseFunctionArgs(Function: number, FunctionEndLine: number, IsMethod: boolean): number
	if Kind == OpenParen then
		if FunctionEndLine ~= Line then
			RaiseHere("Ambiguous syntax: this looks like an argument list for a function call, but could also be a start of new statement; use ';' to separate statements")
		end
	elseif Kind ~= OpenBrace and Kind ~= RawString and Kind ~= QuotedString then
		if IsMethod and Line ~= FunctionEndLine then
			RaiseAt(Locations[Function], "Expected function call arguments after '('")
		end

		RaiseAt(Locations[Function], `Expected '(', '\{' or <string> when parsing function call, got {DescribeCurrent()}`)
	end

	const TableCall = Classes and Kind == OpenBrace and not IsMethod
	const Arguments, ArgumentsStop = ParseCallList()
	const Location = Locations[Function]
	const Call = Emit(vector.create(if IsMethod then ExprMethodCall else ExprCall, Function, Arguments), vector.create(Location.x, ArgumentsStop, Location.z))

	table.insert(Calls, Call)

	if TableCall then
		TableCalls[Call] = true
	end

	return Call
end

--// returns the end offset of the closing `>>`
-- from Parser.cpp:parseTypeInstantiationExpr
const function ParseTypeInstantiation(): number
	const Opening = CurrentMatch()

	NextToken()
	ParseTypeParams()

	const CloseStop = Stop

	ExpectMatch(Greater, Opening)

	return CloseStop
end

-- from Parser.cpp:parseMethodCall
const function ParseMethodCall(ExprStart: number, ExprLine: number, Expression: number): number
	NextToken()

	const Index, IndexLocation = ParseName("method name")
	const IndexEndLine = PreviousEndLine
	const Method = Emit(vector.create(ExprIndexName, Expression, AddString(Index)), vector.create(ExprStart, IndexLocation.y, ExprLine))

	Emit(IndexLocation, vector.zero)

	if InClassMethodBody and IsPrivateFieldName(Index) then
		PrivateAccess[Method] = true
	end

	if Kind == Less and Peek() == Less then
		ParseTypeInstantiation()
	end

	return ParseFunctionArgs(Method, IndexEndLine, true)
end

-- from Parser.cpp:parsePrefixExpr
const function ParsePrefixExpr(): number
	if Kind ~= OpenParen then
		return ParseNameExpr("expression")
	end

	const GroupStart = Start
	const GroupLine = Line
	const Opening = CurrentMatch()

	NextToken()

	const Inner = Parser.Expr(0)
	const GroupStop = Stop

	if Kind ~= CloseParen then
		ExpectMatchFail(CloseParen, Opening, if Kind == Equals then "; did you mean to use '{' when defining a table?" else "")
	end

	NextToken()

	return Emit(vector.create(ExprGroup, Inner, 0), vector.create(GroupStart, GroupStop, GroupLine))
end

-- from Parser.cpp:parsePrimaryExpr, parseIndexExpr, parseExplicitTypeInstantiationExpr
const function ParsePrimaryExpr(): number
	const ExprStart = Start
	const ExprLine = Line
	local Expression = ParsePrefixExpr()
	const OldRecursion = Recursion

	while true do
		if Kind == Dot then
			NextToken()

			const Index, IndexLocation = ParseName()

			Expression = Emit(vector.create(ExprIndexName, Expression, AddString(Index)), vector.create(ExprStart, IndexLocation.y, ExprLine))
			Emit(IndexLocation, vector.zero)

			if InClassMethodBody and IsPrivateFieldName(Index) then
				PrivateAccess[Expression] = true
			end
		elseif Kind == OpenBracket then
			const Opening = CurrentMatch()

			NextToken()

			const Index = Parser.Expr(0)
			const CloseStop = Stop

			ExpectMatch(CloseBracket, Opening)
			Expression = Emit(vector.create(ExprIndexExpr, Expression, Index), vector.create(ExprStart, CloseStop, ExprLine))
		elseif Kind == Colon then
			Expression = ParseMethodCall(ExprStart, ExprLine, Expression)
		elseif Kind == OpenParen or Kind == OpenBrace or Kind == RawString or Kind == QuotedString then
			Expression = ParseFunctionArgs(Expression, PreviousEndLine, false)
		elseif Kind == Less and Peek() == Less then
			const CloseStop = ParseTypeInstantiation()

			Expression = Emit(vector.create(ExprInstantiate, Expression, 0), vector.create(ExprStart, CloseStop, ExprLine))
		else
			break
		end

		--// not recursion here, but the tree it builds is
		IncrementRecursion("expression")
	end

	Recursion = OldRecursion

	return Expression
end

-- from Parser.cpp:deprecatedArgsValidator
const function ValidateDeprecatedArguments(NameLocation: vector, Arguments: number)
	const Count = Lists[Arguments]

	if Count == 0 then
		return
	elseif Count > 1 then
		RaiseAt(NameLocation, "@deprecated can be parametrized only by 1 argument")
	end

	const First = Lists[Arguments + 1]

	if Nodes[First].x ~= ExprTable then
		RaiseAt(Locations[First], "Unknown argument type for @deprecated")
	end

	const Items = Nodes[First].y

	for At = Items + 1, Items + Lists[Items], 3 do
		const Key = Lists[At + 1]
		const Value = Lists[At + 2]

		if Lists[At] ~= 1 then
			RaiseAt(Locations[Value], "Only constants keys 'use' and 'reason' are allowed for @deprecated attribute")
		end

		const KeyText = Strings[Nodes[Key].y]

		if KeyText ~= "use" and KeyText ~= "reason" then
			RaiseAt(Locations[Key], `Unknown argument '{KeyText}' for @deprecated. Only string constants for 'use' and 'reason' are allowed`)
		elseif Nodes[Value].x ~= ExprConstantString then
			RaiseAt(Locations[Value], `Only constant string allowed as value for '{KeyText}'`)
		end
	end
end

-- from Parser.cpp:validateAttribute
const function AddAttribute(Found: Attributes, AttributeName: string, NameLocation: vector, Arguments: number)
	if AttributeName ~= "checked" and AttributeName ~= "native" and AttributeName ~= "deprecated" and AttributeName ~= "noinline" then
		if AttributeName == "" then
			RaiseAt(NameLocation, "Attribute name is missing")
		end

		RaiseAt(NameLocation, `Invalid attribute '@{AttributeName}'`)
	end

	if Found.names[AttributeName] then
		RaiseAt(NameLocation, `Cannot duplicate attribute '@{AttributeName}'`)
	end

	if AttributeName == "deprecated" then
		ValidateDeprecatedArguments(NameLocation, Arguments)
	end

	Found.names[AttributeName] = true
end

-- from Parser.cpp:isConstantLiteral, isLiteralTable (Ast.cpp)
const function IsLiteral(Expression: number): boolean
	const Data = Nodes[Expression]
	const ExprKind = Data.x

	if ExprKind == ExprTable then
		const Items = Data.y

		for At = Items + 1, Items + Lists[Items], 3 do
			if Lists[At] == 2 or not IsLiteral(Lists[At + 2]) then
				return false
			end
		end

		return true
	end

	return ExprKind >= ExprConstantNil and ExprKind <= ExprConstantString
end

-- from Parser.cpp:parseAttrList
const function ParseAttributeList(Found: Attributes)
	const Opening = CurrentMatch()

	NextToken()

	if Kind == CloseBracket then
		Raise(Opening.Offset, Opening.Line, "Attribute list cannot be empty")
	end

	while true do
		const AttributeName, NameLocation = ParseName("attribute name")
		local Arguments = 1

		if Kind == RawString or Kind == QuotedString or Kind == OpenBrace or Kind == OpenParen then
			--// upstream places the error after the opening `(` or `{`, or at the string
			const IsString = Kind == RawString or Kind == QuotedString
			const ArgumentsStart = if IsString then Start else Stop
			const ArgumentsLine = if IsString then Line else EndLine

			Arguments = ParseCallList()

			for At = Arguments + 1, Arguments + Lists[Arguments] do
				if not IsLiteral(Lists[At]) then
					Raise(ArgumentsStart, ArgumentsLine, "Only literals can be passed as arguments for attributes")
				end
			end
		end

		if next(Found.names) == nil then
			Found.location = NameLocation
		end

		AddAttribute(Found, AttributeName, NameLocation, Arguments)

		if Kind ~= Comma then
			break
		end

		NextToken()
	end

	ExpectMatch(CloseBracket, Opening)
end

--// `location` of the result is that of the first attribute
-- from Parser.cpp:parseAttributes, parseAttribute
const function ParseAttributes(): Attributes
	const Found = { names = {}, location = vector.zero } :: Attributes

	while Kind == Attribute or Kind == AttributeOpen do
		if Kind == AttributeOpen then
			ParseAttributeList(Found)
		else
			const Location = CurrentLocation()

			if next(Found.names) == nil then
				Found.location = Location
			end

			AddAttribute(Found, Payload, Location, 1)
			NextToken()
		end
	end

	return Found
end

--// `Opening` is the token `end` closes; `BeginLocation` is the `function` keyword, replaced by the first attribute
-- from Parser.cpp:parseFunctionBody, prepareFunctionArguments
const function ParseFunctionBody(HasSelf: boolean, Opening: Match, BeginLocation: vector, DebugName: string?, FunctionLocal: number?, Found: Attributes?): number
	const Begin = if Found then Found.location else BeginLocation
	const Generics = ParseGenericTypeList(false)
	const Parenthesis = CurrentMatch()
	const BindingBase = PendingCount
	local Vararg = false

	Expect(OpenParen, "function")

	if Kind ~= CloseParen then
		Vararg = ParseBindingList(true, false)
	end

	const Bindings = FinishList(BindingBase)

	ExpectMatch(CloseParen, Parenthesis)

	local ReturnAnnotation = 0

	if Kind == Colon or Kind == SkinnyArrow then
		if Kind == SkinnyArrow then
			RaiseHere("Function return type annotations are written after ':' instead of '->'")
		end

		NextToken()

		const OldRecursion = Recursion

		ReturnAnnotation = Parser.ReturnType()

		if Kind == Comma then
			RaiseHere("Expected a statement, got ','; did you forget to wrap the list of return types in parentheses?")
		end

		Recursion = OldRecursion
	end

	if FunctionLocal then
		PushLocal(FunctionLocal)
	end

	const LocalCount = #LocalStack
	local Self = 0

	table.insert(FunctionStack, { vararg = Vararg, loopDepth = 0 })

	if HasSelf then
		const SelfLocal = NewLocal("self", Begin, 0, false)

		PushLocal(SelfLocal)
		Self = SelfLocal
	end

	for At = Bindings + 1, Bindings + Lists[Bindings] do
		PushLocal(Lists[At])
	end

	const Body = Parser.Block()

	table.remove(FunctionStack)
	RestoreLocals(LocalCount)

	const EndStop = Stop

	ExpectMatchEnd(ReservedEnd, Opening)

	table.insert(FunctionRecords, {
		native = Found ~= nil and Found.names.native == true,
		noInline = Found ~= nil and Found.names.noinline == true,
		generics = Generics,
		self = Self,
		args = Bindings,
		returnAnnotation = ReturnAnnotation,
		vararg = Vararg,
		body = Body,
		functionDepth = #FunctionStack,
		debugname = DebugName,
	})

	const Result = Emit(vector.create(ExprFunction, Body, #FunctionRecords), vector.create(Begin.x, EndStop, Begin.z))

	--// the bodies of type functions are never compiled
	if TypeFunctionDepth == 0 then
		table.insert(Functions, Result)
	end

	return Result
end

-- from Parser.cpp:parseAttributedFunction, parseSimpleExpr
const function ParseAttributedFunction(): number
	const BeginStart = Start
	const BeginLine = Line
	const Found = ParseAttributes()

	if Kind ~= ReservedFunction then
		Raise(BeginStart, BeginLine, `Expected 'function' declaration after attribute, but got {DescribeCurrent()} instead`)
	end

	const Opening = CurrentMatch()
	const Keyword = CurrentLocation()

	NextToken()

	return ParseFunctionBody(false, Opening, Keyword, nil, nil, Found)
end

-- from Parser.cpp:parseSimpleExpr
const function ParseSimpleExpr(): number
	if Kind == Name or Kind == OpenParen then
		return ParsePrimaryExpr()
	elseif Kind == Number then
		return ParseNumber()
	elseif Kind == QuotedString or Kind == RawString or Kind == InterpStringSimple then
		return ParseString()
	elseif Kind == OpenBrace then
		return ParseTableConstructor()
	elseif Kind == ReservedNil then
		const Location = CurrentLocation()

		NextToken()

		return Emit(vector.create(ExprConstantNil, 0, 0), Location)
	elseif Kind == ReservedTrue or Kind == ReservedFalse then
		const Location = CurrentLocation()
		const Value = Kind == ReservedTrue

		NextToken()

		return Emit(vector.create(ExprConstantBool, if Value then 1 else 0, 0), Location)
	elseif Kind == ReservedFunction then
		const Opening = CurrentMatch()
		const Keyword = CurrentLocation()

		NextToken()

		return ParseFunctionBody(false, Opening, Keyword, nil, nil, nil)
	elseif Kind == ReservedIf then
		return Parser.IfElse()
	elseif Kind == InterpStringBegin then
		return ParseInterpString()
	elseif Kind == Attribute or Kind == AttributeOpen then
		return ParseAttributedFunction()
	elseif Kind == BrokenString then
		RaiseHere("Malformed string; did you forget to finish it?")
	elseif Kind == BrokenInterpDoubleBrace then
		RaiseHere("Double braces are not permitted within interpolated strings; did you mean '\\{'?")
	elseif Kind == Dot3 then
		if not FunctionStack[#FunctionStack].vararg then
			RaiseHere("Cannot use '...' outside of a vararg function")
		end

		const Location = CurrentLocation()

		NextToken()

		return Emit(vector.create(ExprVarargs, 0, 0), Location)
	end

	return ParsePrimaryExpr()
end

-- from Parser.cpp:parseAssertionExpr
const function ParseAssertionExpr(): number
	const ExprStart = Start
	const ExprLine = Line
	const Expression = ParseSimpleExpr()

	if Kind ~= DoubleColon then
		return Expression
	end

	NextToken()

	const Annotation = Parser.Type()

	return Emit(vector.create(ExprTypeAssertion, Expression, Annotation), vector.create(ExprStart, Locations[Annotation].y, ExprLine))
end

--// raises for operators borrowed from other languages
-- from Parser.cpp:checkBinaryConfusables
const function CheckBinaryConfusables(Limit: number)
	if Kind ~= Ampersand and Kind ~= Pipe and Kind ~= Bang then
		return
	end

	const NextKind = Peek()

	if Stop ~= AheadStart then
		return
	elseif Kind == Ampersand and NextKind == Ampersand and LeftPriority[14] > Limit then
		RaiseHere("Unexpected '&&'; did you mean 'and'?")
	elseif Kind == Pipe and NextKind == Pipe and LeftPriority[15] > Limit then
		RaiseHere("Unexpected '||'; did you mean 'or'?")
	elseif Kind == Bang and NextKind == Equals and LeftPriority[8] > Limit then
		RaiseHere("Unexpected '!='; did you mean '~='?")
	end
end

-- from Parser.cpp:parseTypeAlias, parseTypeFunction
const function ParseTypeAlias(BeginStart: number, BeginLine: number, Exported: boolean): number
	if Kind == ReservedFunction then
		const Opening = CurrentMatch()
		const Keyword = CurrentLocation()

		NextToken()

		const FunctionName = ParseName("type function name")
		const OldDepth = TypeFunctionDepth
		const OldInClassMethodBody = InClassMethodBody

		TypeFunctionDepth = #FunctionStack
		--// private fields of enclosing classes are out of reach
		InClassMethodBody = false

		const Body = ParseFunctionBody(false, Opening, Keyword, FunctionName, nil, nil)

		TypeFunctionDepth = OldDepth
		InClassMethodBody = OldInClassMethodBody

		return Emit(vector.create(StatTypeFunction, Body, if Exported then 1 else 0), vector.create(BeginStart, Locations[Body].y, BeginLine))
	end

	const AliasName = ParseName("type name")
	const Generics = ParseGenericTypeList(true)

	Expect(Equals, "type alias")

	const Aliased = Parser.Type()

	table.insert(Aliases, { name = AliasName, generics = Generics, type = Aliased, exported = Exported })

	return Emit(vector.create(StatTypeAlias, #Aliases, 0), vector.create(BeginStart, Locations[Aliased].y, BeginLine))
end

-- from Parser.cpp:isExprLValue, reportLValueError
const function CheckAssignable(Expression: number)
	const Data = Nodes[Expression]
	const ExprKind = Data.x

	if ExprKind == ExprLocal then
		const Binding = Data.y

		if ConstLocals[Binding] then
			RaiseAt(Locations[Expression], `Variable '{LocalNames[Binding]}' is constant and may not be reassigned`)
		end
	elseif ExprKind ~= ExprGlobal and ExprKind ~= ExprIndexExpr and ExprKind ~= ExprIndexName then
		RaiseAt(Locations[Expression], "Assigned expression must be a variable or a field")
	end
end

-- from Parser.cpp:parseFunctionStat, parseFunctionName
const function ParseFunctionStat(BeginStart: number, BeginLine: number, Found: Attributes?): number
	const Opening = CurrentMatch()
	const Keyword = CurrentLocation()

	NextToken()

	local DebugName: string? = if Kind == Name then Payload else nil
	local Target = ParseNameExpr("function name")
	local HasSelf = false
	const OldRecursion = Recursion

	while Kind == Dot do
		NextToken()

		const Field, FieldLocation = ParseName("field name")

		DebugName = Field
		Target = Emit(vector.create(ExprIndexName, Target, AddString(Field)), vector.create(Locations[Target].x, FieldLocation.y, Locations[Target].z))
		Emit(FieldLocation, vector.zero)
		IncrementRecursion("function name")
	end

	Recursion = OldRecursion

	if Kind == Colon then
		NextToken()

		const Method, MethodLocation = ParseName("method name")

		DebugName = Method
		Target = Emit(vector.create(ExprIndexName, Target, AddString(Method)), vector.create(Locations[Target].x, MethodLocation.y, Locations[Target].z))
		Emit(MethodLocation, vector.zero)
		HasSelf = true
	end

	CheckAssignable(Target)

	const Body = ParseFunctionBody(HasSelf, Opening, Keyword, DebugName, nil, Found)

	return Emit(vector.create(StatFunction, Target, Body), vector.create(BeginStart, Locations[Body].y, BeginLine))
end

-- from Parser.cpp:getClassFieldNameError
const function GetClassFieldNameError(Text: string, Private: boolean): string?
	if Private then
		if string.sub(Text, 1, 2) == "__" then
			return "Private class properties cannot start with '__'"
		elseif string.byte(Text, 1) ~= 95 then
			return "Private class properties must begin with '_'"
		end
	elseif IsPrivateFieldName(Text) then
		return "Public class properties cannot begin with '_'"
	end

	return nil
end

-- from Parser.cpp:parseClassRefExpr
const function ParseClassReference(): number
	const ReferenceStart = Start
	const ReferenceLine = Line
	const Reference = ParseNameExpr("class reference expression")

	if Kind == Dot then
		NextToken()

		const Index, IndexLocation = ParseName("class reference expression")
		const Result = Emit(vector.create(ExprIndexName, Reference, AddString(Index)), vector.create(ReferenceStart, IndexLocation.y, ReferenceLine))

		Emit(IndexLocation, vector.zero)

		if InClassMethodBody and IsPrivateFieldName(Index) then
			PrivateAccess[Result] = true
		end

		return Result
	elseif Kind == OpenBracket then
		NextToken()

		const Key = Parser.Expr(0)
		const CloseStop = Stop

		Expect(CloseBracket, "class reference expression")

		return Emit(vector.create(ExprIndexExpr, Reference, Key), vector.create(ReferenceStart, CloseStop, ReferenceLine))
	end

	return Reference
end

--// the current token follows `class`
-- from Parser.cpp:parseClassStat
const function ParseClass(BeginStart: number, BeginLine: number, Modifier: number, Open: boolean): number
	const ClassName, NameLocation = ParseName("class name")
	local Super = 0

	if IsContextualKeyword("extends") then
		NextToken()

		Super = ParseClassReference()
	end

	local NameExpr = 0
	local NameLocal = 0

	if Modifier == DeclareNone then
		if const Binding = LocalMap[ClassName] then
			const Depth = LocalDepths[Binding].x

			if Depth < TypeFunctionDepth then
				RaiseHere(`Type function cannot assign to outer local '{ClassName}'`)
			end

			NameExpr = Emit(vector.create(ExprLocal, Binding, if Depth ~= #FunctionStack - 1 then 1 else 0), NameLocation)
		else
			if ClassName == "getfenv" or ClassName == "setfenv" then
				MentionsFenv = true
			end

			NameExpr = Emit(vector.create(ExprGlobal, AddString(ClassName), 0), NameLocation)
		end

		CheckAssignable(NameExpr)
	else
		NameLocal = NewLocal(ClassName, NameLocation, 0, Modifier ~= DeclareLocal)
		PushLocal(NameLocal)
	end

	const Members: { Syntax.ClassMember } = {}
	--// properties and methods share one namespace
	const MemberNames: { [string]: boolean } = {}
	local PrivateFieldCount = 0
	local PrivateMethodCount = 0

	while Kind ~= ReservedEnd and Kind ~= Eof do
		local Qualified = false
		local Private = false

		if IsContextualKeyword("public") or IsContextualKeyword("private") then
			Qualified = true
			Private = Payload == "private"
			NextToken()
		end

		if Qualified and Kind ~= ReservedFunction then
			const PropertyName, PropertyLocation = ParseName("class property name")

			if Kind == Colon then
				NextToken()
				Parser.Type()
			end

			if const Message = GetClassFieldNameError(PropertyName, Private) then
				RaiseAt(PropertyLocation, Message)
			end

			if string.sub(PropertyName, 1, 2) == "__" then
				RaiseAt(PropertyLocation, "Class properties cannot start with '__'")
			end

			if MemberNames[PropertyName] then
				RaiseAt(PropertyLocation, `Duplicate class member '{PropertyName}'`)
			end

			MemberNames[PropertyName] = true

			if Private then
				PrivateFieldCount += 1
			end

			table.insert(Members, { name = PropertyName, location = PropertyLocation, private = Private, func = 0 })
		elseif Kind == ReservedFunction then
			const Opening = CurrentMatch()
			const Keyword = CurrentLocation()

			NextToken()

			const MethodName, MethodLocation = ParseName("method name")
			const OldInClassMethodBody = InClassMethodBody

			InClassMethodBody = true

			const Body = ParseFunctionBody(false, Opening, Keyword, MethodName, nil, nil)

			InClassMethodBody = OldInClassMethodBody

			const Arguments = FunctionRecords[Nodes[Body].z].args

			if Lists[Arguments] > 0 then
				const First = Lists[Arguments + 1]
				const Annotation = LocalAnnotations[First]

				if LocalNames[First] == "self" and Annotation ~= 0 then
					RaiseAt(Locations[Annotation], "The 'self' parameter cannot have a type annotation")
				end
			end

			if const Message = GetClassFieldNameError(MethodName, Private) then
				RaiseAt(MethodLocation, Message)
			end

			if DisallowedMetamethods[MethodName] then
				RaiseAt(MethodLocation, `Classes cannot define '{MethodName}' as a metamethod`)
			elseif string.sub(MethodName, 1, 2) == "__" and not AllowedMetamethods[MethodName] then
				RaiseAt(MethodLocation, `Cannot use '{MethodName}' as a method name: names starting with '__' are reserved`)
			end

			if MemberNames[MethodName] then
				RaiseAt(MethodLocation, `Duplicate class member '{MethodName}'`)
			end

			MemberNames[MethodName] = true

			if Private then
				PrivateMethodCount += 1
			end

			table.insert(Members, { name = MethodName, location = MethodLocation, private = Private, func = Body })
		else
			RaiseHere("Only class properties and functions can be declared within a class")
		end
	end

	if PrivateFieldCount > MaxClassPrivateMembers then
		RaiseAt(NameLocation, `Exceeded the maximum of {MaxClassPrivateMembers} private fields in a class`)
	end

	if PrivateMethodCount > MaxClassPrivateMembers then
		RaiseAt(NameLocation, `Exceeded the maximum of {MaxClassPrivateMembers} private methods in a class`)
	end

	const EndStop = Stop

	Expect(ReservedEnd, "class")

	table.insert(ClassRecords, {
		modifier = Modifier,
		open = Open,
		nameExpr = NameExpr,
		nameLocal = NameLocal,
		name = ClassName,
		nameLocation = NameLocation,
		super = Super,
		members = Members,
	})

	return Emit(vector.create(StatClass, #ClassRecords, 0), vector.create(BeginStart, EndStop, BeginLine))
end

--// the current token follows `local`, or `const` which the caller consumed
-- from Parser.cpp:parseLocal
const function ParseLocal(BeginStart: number, BeginLine: number, Found: Attributes?, IsConst: boolean): number
	if not IsConst then
		NextToken()
	end

	if Classes and AtClassKeyword() then
		const Open = Payload == "open"

		if Open then
			NextToken()
		end

		NextToken()

		if Found then
			Raise(BeginStart, BeginLine, "Attributes are not supported on class declarations")
		end

		return ParseClass(BeginStart, BeginLine, if IsConst then DeclareConst else DeclareLocal, Open)
	end

	if Kind == ReservedFunction then
		const Opening = CurrentMatch()
		const Keyword = CurrentLocation()

		NextToken()

		--// for the indentation hint, and in the function's location, `function` starts where the statement does
		if Opening.Line == BeginLine then
			Opening.Offset = BeginStart
		end

		const FunctionName, NameLocation = ParseName("variable name")
		const Binding = NewLocal(FunctionName, NameLocation, 0, IsConst)
		const Body = ParseFunctionBody(false, Opening, vector.create(Opening.Offset, Keyword.y, Keyword.z), FunctionName, Binding, Found)

		return Emit(vector.create(StatLocalFunction, Binding, Body), vector.create(BeginStart, Locations[Body].y, BeginLine))
	end

	if Found then
		RaiseHere(`Expected 'function' after local declaration with attribute, but got {DescribeCurrent()} instead`)
	end

	const BindingBase = PendingCount

	ParseBindingList(false, IsConst)

	const Bindings = FinishList(BindingBase)
	const ValueBase = PendingCount

	if Kind == Equals then
		NextToken()
		ParseExprList()
	end

	const Values = FinishList(ValueBase)

	for At = Bindings + 1, Bindings + Lists[Bindings] do
		PushLocal(Lists[At])
	end

	const ValueCount = Lists[Values]
	const Last = if ValueCount > 0 then Lists[Values + ValueCount] else 0
	const EndStop = if Last ~= 0 then Locations[Last].y else PreviousStop
	const LastKind = if Last ~= 0 then Nodes[Last].x else 0

	if IsConst and ValueCount ~= Lists[Bindings] and LastKind ~= ExprCall and LastKind ~= ExprMethodCall and LastKind ~= ExprVarargs then
		Raise(BeginStart, BeginLine, "Missing initializer in const declaration")
	end

	return Emit(vector.create(StatLocal, Bindings, Values), vector.create(BeginStart, EndStop, BeginLine))
end

-- from Parser.cpp:parseExportValue
const function ParseExportValue(BeginStart: number, BeginLine: number, Found: Attributes?): number
	if #FunctionStack ~= 1 or Recursion ~= 1 then
		Raise(BeginStart, BeginLine, "'export' may only be applied to top-level statements")
	end

	if HasModuleReturn then
		Raise(BeginStart, BeginLine, "Exporting values is not compatible with top-level return (export/return conflict)")
	end

	if Found and Kind ~= ReservedFunction then
		RaiseHere(`Expected 'function' after export declaration with attribute, but got {DescribeCurrent()} instead`)
	end

	local Statement = 0
	const Exported: { number } = {}
	const Expected = if Classes then "'export' must be followed by an identifier, 'function', or a class declaration" else "'export' must be followed by an identifier or 'function'"

	if Kind == ReservedFunction then
		Statement = ParseLocal(BeginStart, BeginLine, Found, true)

		const Binding = Nodes[Statement].y

		ConstLocals[Binding] = true
		table.insert(Exported, Binding)
	elseif Kind == ReservedLocal then
		if Peek() == ReservedFunction then
			Raise(BeginStart, BeginLine, `{Expected}; try removing 'local'`)
		elseif Classes and Peek() == Name and AheadPayload == "class" then
			Raise(BeginStart, BeginLine, `{Expected}; try removing 'local'`)
		end

		Statement = ParseLocal(BeginStart, BeginLine, nil, false)

		const Bindings = Nodes[Statement].y

		for At = Bindings + 1, Bindings + Lists[Bindings] do
			table.insert(Exported, Lists[At])
		end
	elseif IsContextualKeyword("const") then
		NextToken()

		if Classes and AtClassKeyword() then
			Raise(BeginStart, BeginLine, `{Expected}; try removing 'const'`)
		elseif Kind == ReservedFunction then
			Raise(BeginStart, BeginLine, if Classes then `{Expected}; try removing 'const'` else Expected)
		end

		Statement = ParseLocal(BeginStart, BeginLine, nil, true)

		const Bindings = Nodes[Statement].y

		for At = Bindings + 1, Bindings + Lists[Bindings] do
			table.insert(Exported, Lists[At])
		end
	elseif Classes and AtClassKeyword() then
		const Open = Payload == "open"

		--// `open`, then `class`, which `AtClassKeyword` saw
		if Open then
			NextToken()
		end

		NextToken()
		Statement = ParseClass(BeginStart, BeginLine, DeclareExport, Open)
		table.insert(Exported, ClassRecords[Nodes[Statement].y].nameLocal)
	else
		Raise(BeginStart, BeginLine, Expected)
	end

	for _, Binding in Exported do
		const LocalName = LocalNames[Binding]

		if ExportedNames[LocalName] then
			RaiseAt(LocalLocations[Binding], `Duplicate exported identifier '{LocalName}'`)
		end

		ExportedNames[LocalName] = true
		HasExports = true
		LocalExported[Binding] = true
	end

	return Statement
end

-- from Parser.cpp:parseAttributeStat, getAttributeStartLocation
const function ParseAttributeStat(): number
	const BeginStart = Start
	const BeginLine = Line
	const Found = ParseAttributes()

	if Kind == ReservedFunction then
		return ParseFunctionStat(BeginStart, BeginLine, Found)
	elseif Kind == ReservedLocal then
		return ParseLocal(BeginStart, BeginLine, Found, false)
	elseif IsContextualKeyword("export") then
		NextToken()

		return ParseExportValue(BeginStart, BeginLine, Found)
	elseif IsContextualKeyword("const") then
		NextToken()

		return ParseLocal(BeginStart, BeginLine, Found, true)
	end

	return RaiseHere(`Expected 'function', 'local function', 'const function', 'declare function' or a function type declaration after attribute, but got {DescribeCurrent()} instead`)
end

-- from Parser.cpp:parseAssignment
const function ParseAssignment(Initial: number): number
	CheckAssignable(Initial)

	const TargetBase = PendingCount

	Push(Initial)

	while Kind == Comma do
		NextToken()

		const Target = ParsePrimaryExpr()

		CheckAssignable(Target)
		Push(Target)
	end

	const Targets = FinishList(TargetBase)

	Expect(Equals, "assignment")

	const ValueBase = PendingCount

	ParseExprList()

	const Values = FinishList(ValueBase)
	const Location = Locations[Initial]

	return Emit(vector.create(StatAssign, Targets, Values), vector.create(Location.x, Locations[Lists[Values + Lists[Values]]].y, Location.z))
end

-- from Parser.cpp:parseStat, parseCompoundAssignment, parseContinue
const function ParseExpressionStat(): number
	const Expression = ParsePrimaryExpr()
	const Data = Nodes[Expression]
	const ExprKind = Data.x
	const Location = Locations[Expression]

	if ExprKind == ExprCall or ExprKind == ExprMethodCall then
		return Emit(vector.create(StatExpr, Expression, 0), Location)
	elseif Kind == Comma or Kind == Equals then
		return ParseAssignment(Expression)
	elseif Kind >= AddAssign and Kind <= ConcatAssign then
		CheckAssignable(Expression)

		--// compound tokens are ordered like the first eight binary operators
		const Operator = Kind - AddAssign

		NextToken()

		const Value = Parser.Expr(0)

		return Emit(vector.create(FirstCompound + Operator, Expression, Value), vector.create(Location.x, Locations[Value].y, Location.z))
	end

	--// what remains is a context-sensitive keyword
	const Word = if ExprKind == ExprGlobal then Strings[Data.y] elseif ExprKind == ExprLocal then LocalNames[Data.y] else nil
	const WordStart = Location.x
	const WordLine = Location.z

	if Word == "type" then
		return ParseTypeAlias(WordStart, WordLine, false)
	elseif Word == "export" then
		if Kind == ReservedLocal or Kind == ReservedFunction or IsContextualKeyword("const") or (Classes and (IsContextualKeyword("class") or IsContextualKeyword("open"))) then
			return ParseExportValue(WordStart, WordLine, nil)
		elseif IsContextualKeyword("type") then
			NextToken()

			return ParseTypeAlias(WordStart, WordLine, true)
		end
	elseif Word == "continue" then
		if FunctionStack[#FunctionStack].loopDepth == 0 then
			RaiseAt(Location, "continue statement must be inside a loop")
		end

		return Emit(vector.create(StatContinue, 0, 0), Location)
	elseif Word == "const" then
		return ParseLocal(WordStart, WordLine, nil, true)
	elseif Classes and Word == "class" then
		return ParseClass(WordStart, WordLine, DeclareNone, false)
	elseif Classes and Word == "open" then
		if not IsContextualKeyword("class") then
			RaiseAt(Location, "Incomplete statement: expected a class definition after 'open'")
		end

		NextToken()

		return ParseClass(WordStart, WordLine, DeclareNone, true)
	end

	return RaiseAt(Location, "Incomplete statement: expected assignment or a function call")
end

--// the condition of `while local` / `while const` sees outer bindings; the new one is scoped to the body
-- from Parser.cpp:parseWhile, parseWhileLocalCondition
const function ParseWhile(): number
	const WhileStart = Start
	const WhileLine = Line
	local Binding = 0

	NextToken()

	if Kind == ReservedLocal or (IsContextualKeyword("const") and Peek() == Name) then
		const IsConst = Kind == Name

		NextToken()
		Binding = ParseBinding(IsConst)

		if Kind == Comma then
			RaiseHere("Expected '=' after variable name in 'while local', got ','; only a single binding is allowed")
		end

		Expect(Equals, "while local declaration")
	end

	const Condition = Parser.Expr(0)
	const Opening = CurrentMatch()

	Expect(ReservedDo, "while loop")

	const LocalCount = #LocalStack

	if Binding ~= 0 then
		PushLocal(Binding)
	end

	EnterLoop()

	const Body = Parser.Block()

	LeaveLoop()
	RestoreLocals(LocalCount)

	const EndStop = Stop

	ExpectMatchEnd(ReservedEnd, Opening)

	const Result = Emit(vector.create(StatWhile, Condition, Body), vector.create(WhileStart, EndStop, WhileLine))

	Emit(vector.create(Binding, 0, 0), vector.zero)

	return Result
end

-- from Parser.cpp:parseRepeat
const function ParseRepeat(): number
	const RepeatStart = Start
	const RepeatLine = Line
	const Opening = CurrentMatch()

	NextToken()

	const LocalCount = #LocalStack

	EnterLoop()

	const Body = Parser.BlockNoScope()

	LeaveLoop()
	ExpectMatchEnd(ReservedUntil, Opening)

	--// the condition sees the body's locals
	const Condition = Parser.Expr(0)

	RestoreLocals(LocalCount)

	return Emit(vector.create(StatRepeat, Condition, Body), vector.create(RepeatStart, Locations[Condition].y, RepeatLine))
end

-- from Parser.cpp:parseDo
const function ParseDo(): number
	const DoStart = Start
	const DoLine = Line
	const Opening = CurrentMatch()

	NextToken()

	const Body = Parser.Block()
	const EndStop = Stop

	ExpectMatchEnd(ReservedEnd, Opening)
	Locations[Body] = vector.create(DoStart, EndStop, DoLine)

	return Body
end

-- from Parser.cpp:parseFor
const function ParseFor(): number
	const ForStart = Start
	const ForLine = Line

	NextToken()

	const First = ParseBinding(false)

	if Kind == Equals then
		NextToken()

		const From = Parser.Expr(0)

		Expect(Comma, "index range")

		const To = Parser.Expr(0)
		local Step = 0

		if Kind == Comma then
			NextToken()
			Step = Parser.Expr(0)
		end

		const Opening = CurrentMatch()

		Expect(ReservedDo, "for loop")

		const LocalCount = #LocalStack

		EnterLoop()
		PushLocal(First)

		const Body = Parser.Block()

		LeaveLoop()
		RestoreLocals(LocalCount)

		const EndStop = Stop

		ExpectMatchEnd(ReservedEnd, Opening)

		const Result = Emit(vector.create(StatFor, First, From), vector.create(ForStart, EndStop, ForLine))

		Emit(vector.create(To, Step, Body), vector.zero)

		return Result
	end

	const BindingBase = PendingCount

	Push(First)

	if Kind == Comma then
		NextToken()
		ParseBindingList(false, false)
	end

	const Bindings = FinishList(BindingBase)

	Expect(ReservedIn, "for loop")

	const ValueBase = PendingCount

	ParseExprList()

	const Values = FinishList(ValueBase)

	const Opening = CurrentMatch()

	Expect(ReservedDo, "for loop")

	const LocalCount = #LocalStack

	EnterLoop()

	for At = Bindings + 1, Bindings + Lists[Bindings] do
		PushLocal(Lists[At])
	end

	const Body = Parser.Block()

	LeaveLoop()
	RestoreLocals(LocalCount)

	const EndStop = Stop

	ExpectMatchEnd(ReservedEnd, Opening)

	const Result = Emit(vector.create(StatForIn, Bindings, Values), vector.create(ForStart, EndStop, ForLine))

	Emit(vector.create(Body, 0, 0), vector.zero)

	return Result
end

-- from Parser.cpp:parseReturn
const function ParseReturn(): number
	const ReturnStart = Start
	const ReturnLine = Line
	local EndStop = Stop
	local Values = 1

	NextToken()

	if not IsBlockFollow() and Kind ~= Semicolon then
		const ValueBase = PendingCount

		ParseExprList()
		Values = FinishList(ValueBase)
		EndStop = Locations[Lists[Values + Lists[Values]]].y
	end

	if #FunctionStack == 1 then
		if HasExports then
			Raise(ReturnStart, ReturnLine, "Exporting values is not compatible with top-level return (export/return conflict)")
		end

		HasModuleReturn = true
	end

	return Emit(vector.create(StatReturn, Values, 0), vector.create(ReturnStart, EndStop, ReturnLine))
end

-- from Parser.cpp:parseBreak
const function ParseBreak(): number
	if FunctionStack[#FunctionStack].loopDepth == 0 then
		RaiseHere("break statement must be inside a loop")
	end

	const Location = CurrentLocation()

	NextToken()

	return Emit(vector.create(StatBreak, 0, 0), Location)
end

-- from Parser.cpp:parseStat
const function ParseStat(): number
	if Kind == Name or Kind == OpenParen then
		return ParseExpressionStat()
	elseif Kind == ReservedLocal then
		return ParseLocal(Start, Line, nil, false)
	elseif Kind == ReservedIf then
		return Parser.If()
	elseif Kind == ReservedReturn then
		return ParseReturn()
	elseif Kind == ReservedFor then
		return ParseFor()
	elseif Kind == ReservedFunction then
		return ParseFunctionStat(Start, Line, nil)
	elseif Kind == ReservedWhile then
		return ParseWhile()
	elseif Kind == ReservedDo then
		return ParseDo()
	elseif Kind == ReservedRepeat then
		return ParseRepeat()
	elseif Kind == ReservedBreak then
		return ParseBreak()
	elseif Kind == Attribute or Kind == AttributeOpen then
		return ParseAttributeStat()
	end

	return ParseExpressionStat()
end

-- from Parser.cpp:parseExpr, parseUnaryOp, checkUnaryConfusables, parseBinaryOp
function Parser.Expr(Limit: number): number
	const OldRecursion = Recursion

	IncrementRecursion("expression")

	const ExprStart = Start
	const ExprLine = Line
	local Expression = 0

	if Kind == ReservedNot or Kind == Minus or Kind == Hash then
		const Operator = if Kind == ReservedNot then 0 elseif Kind == Minus then 1 else 2

		NextToken()

		const Operand = Parser.Expr(UnaryPriority)

		Expression = Emit(vector.create(FirstUnary + Operator, Operand, 0), vector.create(ExprStart, Locations[Operand].y, ExprLine))
	elseif Kind == Bang then
		RaiseHere("Unexpected '!'; did you mean 'not'?")
	else
		Expression = ParseAssertionExpr()
	end

	local Operator = BinaryOps[Kind]

	if Operator == nil then
		CheckBinaryConfusables(Limit)
	end

	while Operator ~= nil and LeftPriority[Operator] > Limit do
		NextToken()

		const Right = Parser.Expr(RightPriority[Operator])

		Expression = Emit(vector.create(FirstBinary + Operator, Expression, Right), vector.create(ExprStart, Locations[Right].y, ExprLine))
		Operator = BinaryOps[Kind]

		if Operator == nil then
			CheckBinaryConfusables(Limit)
		end

		--// not recursion here, but the tree it builds is
		IncrementRecursion("expression")
	end

	Recursion = OldRecursion

	return Expression
end

-- from Parser.cpp:parseIfElseExpr, parseIfElseExprLocalCondition, parseIfElseExprTail
function Parser.IfElse(): number
	const IfStart = Start
	const IfLine = Line
	local Binding = 0

	NextToken()

	if Kind == ReservedLocal or (IsContextualKeyword("const") and Peek() == Name) then
		const IsConst = Kind == Name

		NextToken()
		Binding = ParseBinding(IsConst)

		if Kind == Comma then
			RaiseHere("Expected '=' after variable name in 'if local', got ','; only a single binding is allowed")
		end

		Expect(Equals, "if local declaration")
	end

	const Condition = Parser.Expr(0)

	Expect(ReservedThen, "if then else expression")

	--// the binding is visible only in the true branch
	const LocalCount = #LocalStack

	if Binding ~= 0 then
		PushLocal(Binding)
	end

	const TrueExpr = Parser.Expr(0)

	RestoreLocals(LocalCount)

	local FalseExpr = 0

	if Kind == ReservedElseif then
		const OldRecursion = Recursion

		IncrementRecursion("expression")
		FalseExpr = Parser.IfElse()
		Recursion = OldRecursion
	else
		Expect(ReservedElse, "if then else expression")
		FalseExpr = Parser.Expr(0)
	end

	const Result = Emit(vector.create(ExprIfElse, Condition, TrueExpr), vector.create(IfStart, Locations[FalseExpr].y, IfLine))

	Emit(vector.create(FalseExpr, Binding, 0), vector.zero)

	return Result
end

-- from Parser.cpp:parseSimpleType
function Parser.SimpleType(AllowPack: boolean): (number, number)
	IncrementRecursion("type annotation")

	const TypeStart = Start
	const TypeLine = Line

	if Kind == Name then
		const LeadingName, NameLocation = ParseName("type name")
		local TypeName = LeadingName
		local Prefix: string? = nil

		if Kind == Dot then
			NextToken()
			Prefix = TypeName
			TypeName = ParseName("field name")
		elseif Kind == Dot3 then
			RaiseHere("Unexpected '...' after type name; type pack is not allowed in this context")
		elseif TypeName == "typeof" then
			const Opening = CurrentMatch()
			const FunctionCount = #Functions
			const CallCount = #Calls

			Expect(OpenParen, "typeof type")
			Parser.Expr(0)

			--// the expression is dropped, so what it contains is not part of the tree
			for Index = #Functions, FunctionCount + 1, -1 do
				Functions[Index] = nil
			end

			for Index = #Calls, CallCount + 1, -1 do
				Calls[Index] = nil
			end

			const CloseStop = Stop

			ExpectMatch(CloseParen, Opening)

			return Emit(vector.create(TypeTypeof, 0, 0), vector.create(NameLocation.x, CloseStop, NameLocation.z)), 0
		end

		ParseTypeParams()

		return Emit(vector.create(TypeReference, AddString(TypeName), if Prefix then AddString(Prefix) else 0), vector.create(TypeStart, PreviousStop, TypeLine)), 0
	elseif Kind == OpenBrace then
		return ParseTableType(), 0
	elseif Kind == OpenParen or Kind == Less then
		return ParseFunctionType(AllowPack)
	elseif Kind == ReservedNil then
		const Location = CurrentLocation()

		NextToken()

		return Emit(vector.create(TypeReference, AddString("nil"), 0), Location), 0
	elseif Kind == ReservedTrue or Kind == ReservedFalse then
		const Location = CurrentLocation()

		NextToken()

		return Emit(vector.create(TypeSingletonBool, 0, 0), Location), 0
	elseif Kind == RawString or Kind == QuotedString then
		const Location = CurrentLocation()

		if ParseCharArray() == nil then
			RaiseAt(Location, "String literal contains malformed escape sequence")
		end

		return Emit(vector.create(TypeSingletonString, 0, 0), Location), 0
	elseif Kind == InterpStringBegin or Kind == InterpStringSimple then
		ParseInterpString()
		Raise(TypeStart, TypeLine, "Interpolated string literals cannot be used as types")
	elseif Kind == Attribute or Kind == AttributeOpen then
		RaiseHere("attributes are not allowed in declaration context")
	elseif Kind == BrokenString then
		RaiseHere("Malformed string; did you forget to finish it?")
	elseif Kind == ReservedFunction then
		RaiseHere("Using 'function' as a type annotation is not supported, consider replacing with a function type annotation e.g. '(...any) -> ...any'")
	end

	--// a missing type is reported from the end of the previous token
	return Raise(PreviousStop, PreviousEndLine, `Expected type, got {DescribeCurrent()}`), 0
end

--// `First` is 0 when the type starts with a leading separator
-- from Parser.cpp:parseTypeSuffix
function Parser.TypeSuffix(First: number, BeginStart: number, BeginLine: number): number
	const Base = PendingCount
	local IsUnion = false
	local IsIntersection = false
	local OptionalCount = 0

	if First ~= 0 then
		Push(First)
	end

	IncrementRecursion("type annotation")

	while true do
		if Kind == Pipe or Kind == Ampersand then
			if Kind == Pipe then
				IsUnion = true
			else
				IsIntersection = true
			end

			NextToken()

			const OldRecursion = Recursion

			const Part = Parser.SimpleType(false)

			Push(Part)
			Recursion = OldRecursion
		elseif Kind == Question then
			Push(Emit(vector.create(TypeOptional, 0, 0), CurrentLocation()))
			NextToken()
			OptionalCount += 1
			IsUnion = true
		elseif Kind == Dot3 then
			RaiseHere("Unexpected '...' after type annotation")
		else
			break
		end

		if PendingCount - Base > TypeLengthLimit + OptionalCount then
			RaiseAt(Locations[Pending[PendingCount]], "Exceeded allowed type length; simplify your type annotation to make the code compile")
		end
	end

	if PendingCount - Base == 1 and not IsUnion and not IsIntersection then
		const Only = Pending[PendingCount]

		PendingCount = Base

		return Only
	elseif IsUnion and IsIntersection then
		Raise(BeginStart, BeginLine, "Mixing union and intersection types is not allowed; consider wrapping in parentheses.")
	end

	const Location = vector.create(BeginStart, Locations[Pending[PendingCount]].y, BeginLine)

	if IsUnion then
		return Emit(vector.create(TypeUnion, FinishList(Base), 0), Location)
	end

	PendingCount = Base

	return Emit(vector.create(TypeIntersection, 0, 0), Location)
end

--// returns the type, or 0 when a pack was parsed instead
-- from Parser.cpp:parseSimpleTypeOrPack
function Parser.SimpleTypeOrPack(): number
	const OldRecursion = Recursion
	const BeginStart = Start
	const BeginLine = Line
	const Simple, Pack = Parser.SimpleType(true)

	if Pack ~= 0 then
		return 0
	end

	Recursion = OldRecursion

	return Parser.TypeSuffix(Simple, BeginStart, BeginLine)
end

-- from Parser.cpp:parseType
function Parser.Type(): number
	const OldRecursion = Recursion
	const BeginStart = Start
	const BeginLine = Line
	local Simple = 0

	if Kind ~= Pipe and Kind ~= Ampersand then
		Simple = (Parser.SimpleType(false))
		Recursion = OldRecursion
	end

	const Result = Parser.TypeSuffix(Simple, BeginStart, BeginLine)

	Recursion = OldRecursion

	return Result
end

-- from Parser.cpp:parseReturnType
function Parser.ReturnType(): number
	IncrementRecursion("type annotation")

	if Kind ~= OpenParen then
		if ShouldParseTypePack() then
			return ParseTypePack()
		end

		const Single = Parser.Type()
		const SingleBase = PendingCount

		Push(Single)

		return Emit(vector.create(TypePackExplicit, FinishList(SingleBase), 0), Locations[Single])
	end

	const Opening = CurrentMatch()
	const Base = PendingCount
	local Tail = 0
	local Named = false

	NextToken()

	if Kind ~= CloseParen then
		Tail, Named = ParseTypeList()
	end

	const Members = FinishList(Base)
	const MemberCount = Lists[Members]
	const Location = vector.create(Opening.Offset, Stop, Opening.Line)

	ExpectMatch(CloseParen, Opening)

	if Kind ~= SkinnyArrow and not Named then
		--// `(A)` may be followed by unions or intersections
		if MemberCount == 1 then
			local Inner = Lists[Members + 1]

			if Tail == 0 and IsTypeFollow() then
				Inner = Emit(vector.create(TypeGroup, Inner, 0), Location)
			end

			const Suffixed = Parser.TypeSuffix(Inner, Opening.Offset, Opening.Line)
			const SuffixBase = PendingCount

			Push(Suffixed)

			return Emit(vector.create(TypePackExplicit, FinishList(SuffixBase), Tail), Location)
		end

		return Emit(vector.create(TypePackExplicit, Members, Tail), Location)
	end

	const Function = ParseFunctionTypeTail(Opening.Offset, Opening.Line, MemberCount > 0)
	const FunctionBase = PendingCount

	Push(Function)

	return Emit(vector.create(TypePackExplicit, FinishList(FunctionBase), 0), vector.create(Opening.Offset, Locations[Function].y, Opening.Line))
end

-- from Parser.cpp:parseIf, parseIfLocalCondition, parseElseBody
function Parser.If(): number
	const IfStart = Start
	const IfLine = Line
	local Binding = 0

	NextToken()

	if Kind == ReservedLocal or (IsContextualKeyword("const") and Peek() == Name) then
		const IsConst = Kind == Name

		NextToken()
		Binding = ParseBinding(IsConst)

		if Kind == Comma then
			RaiseHere("Expected '=' after variable name in 'if local', got ','; only a single binding is allowed")
		end

		Expect(Equals, "if local declaration")
	end

	const Condition = Parser.Expr(0)
	const LocalCount = #LocalStack

	if Binding ~= 0 then
		PushLocal(Binding)
	end

	local Opening = CurrentMatch()

	Expect(ReservedThen, "if statement")

	const ThenBody = Parser.Block()

	--// the binding is not visible in `elseif` or `else`
	RestoreLocals(LocalCount)

	local ElseBody = 0
	local EndStop = 0

	if Kind == ReservedElseif then
		const OldRecursion = Recursion

		IncrementRecursion("elseif")

		const Chained = Parser.If()

		ElseBody = Chained
		EndStop = Locations[Chained].y
		Recursion = OldRecursion
	else
		if Kind == ReservedElse then
			const ElseStop = Stop
			const ElseLine = Line

			Opening = CurrentMatch()
			NextToken()

			const Block = Parser.Block()

			Locations[Block] = vector.create(ElseStop, Locations[Block].y, ElseLine)
			ElseBody = Block
		end

		EndStop = Stop
		ExpectMatchEnd(ReservedEnd, Opening)
	end

	const Result = Emit(vector.create(StatIf, Condition, ThenBody), vector.create(IfStart, EndStop, IfLine))

	Emit(vector.create(ElseBody, Binding, 0), vector.zero)

	return Result
end

-- from Parser.cpp:parseBlockNoScope, isStatLast
function Parser.BlockNoScope(): number
	const Base = PendingCount
	const BlockStart = PreviousStop
	const BlockLine = PreviousEndLine

	while not IsBlockFollow() do
		const OldRecursion = Recursion

		IncrementRecursion("block")

		const Statement = ParseStat()

		Recursion = OldRecursion

		if Kind == Semicolon then
			NextToken()

			const Location = Locations[Statement]

			Locations[Statement] = vector.create(Location.x, PreviousStop, Location.z)
		end

		Push(Statement)

		const StatKind = Nodes[Statement].x

		if StatKind == StatReturn or StatKind == StatBreak or StatKind == StatContinue then
			break
		end
	end

	const Body = FinishList(Base)

	return Emit(vector.create(StatBlock, Body, 0), vector.create(BlockStart, Start, BlockLine))
end

-- from Parser.cpp:parseBlock
function Parser.Block(): number
	const LocalCount = #LocalStack
	const Result = Parser.BlockNoScope()

	RestoreLocals(LocalCount)

	return Result
end

--// `UserDefinedClasses` parses as upstream does with `DebugLuauUserDefinedClasses`
-- from Parser.cpp:parse, parseChunk
function Parser.Parse(Text: string, UserDefinedClasses: boolean?): Syntax.Tree
	if #Text >= OffsetLimit then
		error(`source of {#Text} bytes exceeds the supported {OffsetLimit - 1}`, 2)
	end

	const Starts = select(2, Lexer.Reset(Text))

	LineStarts = Starts
	Kind = 0
	Start = 0
	Stop = 0
	Line = 0
	EndLine = 0
	Payload = ""
	HasAhead = false
	Recursion = 0
	TypeFunctionDepth = 0
	HasModuleReturn = false
	HasExports = false
	Classes = UserDefinedClasses == true
	InClassMethodBody = false
	SuspectKind = Eof
	SuspectLine = 0
	FunctionStack = { { vararg = true, loopDepth = 0 } }
	LocalMap = {}
	LocalStack = {}
	ShadowStack = {}
	ConstLocals = {}
	ExportedNames = {}
	Functions = {}
	Calls = {}
	MentionsFenv = false
	Nodes = table.create(#Text // 8) :: { vector }
	Locations = table.create(#Text // 8) :: { vector }
	NodeCount = 0
	Lists = table.create(#Text // 16) :: { number }
	Lists[1] = 0
	ListCount = 1
	Pending = {}
	PendingCount = 0
	Strings = {}
	Numbers = {}
	FunctionRecords = {}
	Aliases = {}
	LocalNames = {}
	LocalLocations = {}
	LocalAnnotations = {}
	LocalDepths = {}
	LocalExported = {}
	ClassRecords = {}
	PrivateAccess = {}
	TableCalls = {}

	NextToken()

	const Root = Parser.Block()

	if Kind ~= Eof then
		ExpectFail(Eof)
	end

	table.insert(FunctionRecords, { native = false, noInline = false, vararg = true, generics = {} :: { string }, self = 0, args = 1, returnAnnotation = 0, functionDepth = 0 } :: Syntax.FunctionRecord)

	const Main = Emit(vector.create(ExprFunction, Root, #FunctionRecords), Locations[Root])

	return {
		root = Root,
		main = Main,
		nodes = Nodes,
		locations = Locations,
		lists = Lists,
		strings = Strings,
		numbers = Numbers,
		functionRecords = FunctionRecords,
		aliases = Aliases,
		localNames = LocalNames,
		localLocations = LocalLocations,
		localAnnotations = LocalAnnotations,
		localDepths = LocalDepths,
		localExported = LocalExported,
		functions = Functions,
		calls = Calls,
		classes = ClassRecords,
		privateAccess = PrivateAccess,
		tableCalls = TableCalls,
		mentionsFenv = MentionsFenv,
		lineStarts = Starts,
		hotComments = Lexer.GetHotComments(),
	}
end

return Parser.Parse
