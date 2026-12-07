--!strict
--!optimize 2

--[[
	Scripts that reach error paths and limits upstream's own scripts and tests do not, keyed by corpus file name.
]]

const function Numbered(Count: number, Format: string, Separator: string): string
	const Parts: { string } = {}

	for Index = 1, Count do
		table.insert(Parts, (string.gsub(Format, "#", tostring(Index))))
	end

	return table.concat(Parts, Separator)
end

const Scripts = {
	MissingEnd = "local function f()\n\treturn 1\n",
	MissingEndSuspect = "local function f()\n\tif x then\n\t\treturn 1\n\nend\n\nlocal y = 2\n",
	MissingEndSameLine = "do do print(1) end\n",
	MissingThen = "if x print(1) end\n",
	MissingDo = "while x print(1) end\n",
	MissingParenthesis = "print((1 + 2)\n",
	MissingBracket = "local t = { [1 = 2 }\n",
	MissingBrace = "local t = { 1, 2\nlocal y = 3\n",
	MissingComma = "local t = { a = 1 b = 2 }\n",
	AssignInCondition = "if a = 1 then end\n",
	NotEqual = "if a != 1 then end\n",
	LogicalAnd = "if a && b then end\n",
	LogicalOr = "if a || b then end\n",
	LogicalNot = "if !a then end\n",
	ElseIf = "if a then\nelse if b then\nend\n",
	TableFieldColon = "local t = { a: 1 }\n",
	ConfusableSemicolon = "local x = 1\u{37E}\n",
	ConfusableQuote = "local x = \u{2018}a\u{2019}\n",
	UnicodeName = "local caf\u{E9} = 1\n",
	BrokenUtf8 = "local x = \xC3\x28\n",
	NullByte = "local x = 1\0local y = 2\n",
	NullByteInString = "local x = \"a\0b\"\nreturn x\n",
	UnterminatedString = "local x = \"abc\n",
	UnterminatedLongString = "local x = [==[abc]=]\n",
	UnterminatedComment = "local x = 1\n--[[ abc\n",
	InvalidLongDelimiter = "local x = [=abc\n",
	UnterminatedInterpolation = "local x = `abc {1}\n",
	DoubleBrace = "local x = `{{1}}`\n",
	EmptyInterpolation = "local x = `{}`\n",
	InterpolationCall = "print`abc`\n",
	BadEscape = "local x = \"\\u{110000}\"\n",
	BadDecimalEscape = "local x = \"\\256\"\n",
	MalformedNumber = "local x = 1.2.3\n",
	MalformedHexadecimal = "local x = 0x\n",
	MalformedBinary = "local x = 0b12\n",
	MalformedInteger = "local x = 1.5i\n",
	ReturnNotLast = "return 1\nlocal x = 2\n",
	BreakOutsideLoop = "break\n",
	ContinueOutsideLoop = "continue\n",
	ContinueSkipsLocal = "repeat\n\tif x then continue end\n\tlocal y = 1\nuntil y\n",
	VarargOutsideFunction = "local function f()\n\treturn ...\nend\n",
	ConstReassigned = "const x = 1\nx = 2\n",
	ConstCompoundReassigned = "const x = 1\nx += 2\n",
	ConstWithoutValue = "const x\n",
	AssignToCall = "f() = 1\n",
	CompoundMultiple = "a, b += 1\n",
	ExpressionStatement = "a.b\n",
	AmbiguousCall = "local x = f\n(g)()\n",
	DottedLocalFunction = "local function a.b() end\n",
	MethodAfterMethod = "function a:b.c() end\n",
	UnknownAttribute = "@unknown\nlocal function f() end\n",
	DuplicateAttribute = "@native @native\nlocal function f() end\n",
	AttributeOnStatement = "@native\nlocal x = 1\n",
	ExportInBlock = "do export local x = 1 end\n",
	ExportThenReturn = "export local x = 1\nreturn x\n",
	ReturnThenExport = "if x then return 1 end\nexport local y = 2\n",
	TypeMissingName = "local x: = 1\n",
	TypeMixedOperators = "local x: a | b & c = 1\n",
	TypeOptionalIntersection = "type T = a? & b\n",
	GenericPackOrder = "type T<a..., b> = nil\n",
	GenericDefaultOrder = "type T<a = number, b> = nil\n",
	TooDeepExpression = `local x = {string.rep("(", 1200)}1{string.rep(")", 1200)}\n`,
	TooDeepBlock = `{string.rep("do ", 1200)}{string.rep("end ", 1200)}\n`,
	TooDeepTable = `local x = {string.rep("{", 1200)}{string.rep("}", 1200)}\n`,
	TooDeepType = `type T = {string.rep("{", 1200)}number{string.rep("}", 1200)}\n`,
	TooLongType = `type T = {Numbered(1200, "a#", " | ")}\n`,
	LongChain = `return {Numbered(1200, "a#", " + ")}\n`,
	TooManyLocals = `{Numbered(201, "local a# = #", "\n")}\n`,
	TooManyRegisters = `print({Numbered(260, "a#", ", ")})\n`,
	TooManyUpvalues = `{Numbered(150, "local a# = #", "\n")}\nreturn function()\n{Numbered(150, "local b# = #", "\n")}\nreturn function()\nreturn {Numbered(150, "a# + b#", " + ")}\nend\nend\n`,
	TooManyCaptures = `{Numbered(200, "local a# = \{}", "\n")}\nfunction f()\nreturn {Numbered(200, "a#", ", ")}\nend\n`,
	ClassTooManyPrivateFields = `local class A\n{Numbered(256, "\tprivate _f#", "\n")}\nend\n`,
	ClassTooManyPrivateMethods = `local class A\n{Numbered(256, "\tprivate function _m#(self) end", "\n")}\nend\n`,
	ClassTooDeep = `{string.rep("local class C\nfunction m(self)\n", 257)}return 1\n{string.rep("end\nend\n", 257)}`,
}

return Scripts :: { [string]: string }
