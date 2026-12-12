--!strict
--!optimize 2
--!native

--[[
	Recognizes calls to builtin functions and describes what each builtin accepts and returns.

	Design Notes
		Builtin function ids are the values of `LuauBuiltinFunction`.
		Builtin information is a `vector(ParameterCount, ResultCount, Flags)`, a count of -1 meaning it varies.
		Flag NoneSafe 1: the builtin treats a missing argument like nil.
]]

const Syntax = require("../Ast/Syntax")
const ValueTracking = require("./ValueTracking")
const Visit = require("../Ast/Visit")

--// node kinds, see `Syntax`
const ExprLocal = 6
const ExprGlobal = 7
const ExprVarargs = 8
const ExprCall = 9
const ExprMethodCall = 10
const ExprIndexName = 11
const ExprOr = 37

--// see `Syntax` and `ValueTracking`
const GlobalDefault = 0

-- from Bytecode.h:LuauBuiltinFunction
const FunctionIds = {
	NONE = 0,
	ASSERT = 1,
	MATH_ABS = 2,
	MATH_ACOS = 3,
	MATH_ASIN = 4,
	MATH_ATAN2 = 5,
	MATH_ATAN = 6,
	MATH_CEIL = 7,
	MATH_COSH = 8,
	MATH_COS = 9,
	MATH_DEG = 10,
	MATH_EXP = 11,
	MATH_FLOOR = 12,
	MATH_FMOD = 13,
	MATH_FREXP = 14,
	MATH_LDEXP = 15,
	MATH_LOG10 = 16,
	MATH_LOG = 17,
	MATH_MAX = 18,
	MATH_MIN = 19,
	MATH_MODF = 20,
	MATH_POW = 21,
	MATH_RAD = 22,
	MATH_SINH = 23,
	MATH_SIN = 24,
	MATH_SQRT = 25,
	MATH_TANH = 26,
	MATH_TAN = 27,
	BIT32_ARSHIFT = 28,
	BIT32_BAND = 29,
	BIT32_BNOT = 30,
	BIT32_BOR = 31,
	BIT32_BXOR = 32,
	BIT32_BTEST = 33,
	BIT32_EXTRACT = 34,
	BIT32_LROTATE = 35,
	BIT32_LSHIFT = 36,
	BIT32_REPLACE = 37,
	BIT32_RROTATE = 38,
	BIT32_RSHIFT = 39,
	TYPE = 40,
	STRING_BYTE = 41,
	STRING_CHAR = 42,
	STRING_LEN = 43,
	TYPEOF = 44,
	STRING_SUB = 45,
	MATH_CLAMP = 46,
	MATH_SIGN = 47,
	MATH_ROUND = 48,
	RAWSET = 49,
	RAWGET = 50,
	RAWEQUAL = 51,
	TABLE_INSERT = 52,
	TABLE_UNPACK = 53,
	VECTOR = 54,
	BIT32_COUNTLZ = 55,
	BIT32_COUNTRZ = 56,
	SELECT_VARARG = 57,
	RAWLEN = 58,
	BIT32_EXTRACTK = 59,
	GETMETATABLE = 60,
	SETMETATABLE = 61,
	TONUMBER = 62,
	TOSTRING = 63,
	BIT32_BYTESWAP = 64,
	BUFFER_READI8 = 65,
	BUFFER_READU8 = 66,
	BUFFER_WRITEU8 = 67,
	BUFFER_READI16 = 68,
	BUFFER_READU16 = 69,
	BUFFER_WRITEU16 = 70,
	BUFFER_READI32 = 71,
	BUFFER_READU32 = 72,
	BUFFER_WRITEU32 = 73,
	BUFFER_READF32 = 74,
	BUFFER_WRITEF32 = 75,
	BUFFER_READF64 = 76,
	BUFFER_WRITEF64 = 77,
	VECTOR_MAGNITUDE = 78,
	VECTOR_NORMALIZE = 79,
	VECTOR_CROSS = 80,
	VECTOR_DOT = 81,
	VECTOR_FLOOR = 82,
	VECTOR_CEIL = 83,
	VECTOR_ABS = 84,
	VECTOR_SIGN = 85,
	VECTOR_CLAMP = 86,
	VECTOR_MIN = 87,
	VECTOR_MAX = 88,
	MATH_LERP = 89,
	VECTOR_LERP = 90,
	MATH_ISNAN = 91,
	MATH_ISINF = 92,
	MATH_ISFINITE = 93,
	TABLE_CREATE = 133,
	TABLE_CLEAR = 134,
	BUFFER_READVECTORF32X2 = 135,
	BUFFER_READVECTORF32X3 = 136,
	BUFFER_READVECTORF32X4 = 137,
	BUFFER_WRITEVECTORF32X2 = 138,
	BUFFER_WRITEVECTORF32X3 = 139,
	BUFFER_WRITEVECTORF32X4 = 140,
}

-- from Builtins.cpp:getBuiltinFunctionId
const GlobalIds = {
	assert = FunctionIds.ASSERT,
	type = FunctionIds.TYPE,
	typeof = FunctionIds.TYPEOF,
	rawset = FunctionIds.RAWSET,
	rawget = FunctionIds.RAWGET,
	rawequal = FunctionIds.RAWEQUAL,
	rawlen = FunctionIds.RAWLEN,
	unpack = FunctionIds.TABLE_UNPACK,
	select = FunctionIds.SELECT_VARARG,
	getmetatable = FunctionIds.GETMETATABLE,
	setmetatable = FunctionIds.SETMETATABLE,
	tonumber = FunctionIds.TONUMBER,
	tostring = FunctionIds.TOSTRING,
}

-- from Builtins.cpp:getBuiltinFunctionId
const LibraryIds = {
	math = {
		abs = FunctionIds.MATH_ABS,
		acos = FunctionIds.MATH_ACOS,
		asin = FunctionIds.MATH_ASIN,
		atan2 = FunctionIds.MATH_ATAN2,
		atan = FunctionIds.MATH_ATAN,
		ceil = FunctionIds.MATH_CEIL,
		cosh = FunctionIds.MATH_COSH,
		cos = FunctionIds.MATH_COS,
		deg = FunctionIds.MATH_DEG,
		exp = FunctionIds.MATH_EXP,
		floor = FunctionIds.MATH_FLOOR,
		fmod = FunctionIds.MATH_FMOD,
		frexp = FunctionIds.MATH_FREXP,
		ldexp = FunctionIds.MATH_LDEXP,
		log10 = FunctionIds.MATH_LOG10,
		log = FunctionIds.MATH_LOG,
		max = FunctionIds.MATH_MAX,
		min = FunctionIds.MATH_MIN,
		modf = FunctionIds.MATH_MODF,
		pow = FunctionIds.MATH_POW,
		rad = FunctionIds.MATH_RAD,
		sinh = FunctionIds.MATH_SINH,
		sin = FunctionIds.MATH_SIN,
		sqrt = FunctionIds.MATH_SQRT,
		tanh = FunctionIds.MATH_TANH,
		tan = FunctionIds.MATH_TAN,
		clamp = FunctionIds.MATH_CLAMP,
		sign = FunctionIds.MATH_SIGN,
		round = FunctionIds.MATH_ROUND,
		lerp = FunctionIds.MATH_LERP,
		isnan = FunctionIds.MATH_ISNAN,
		isinf = FunctionIds.MATH_ISINF,
		isfinite = FunctionIds.MATH_ISFINITE,
	},
	bit32 = {
		arshift = FunctionIds.BIT32_ARSHIFT,
		band = FunctionIds.BIT32_BAND,
		bnot = FunctionIds.BIT32_BNOT,
		bor = FunctionIds.BIT32_BOR,
		bxor = FunctionIds.BIT32_BXOR,
		btest = FunctionIds.BIT32_BTEST,
		extract = FunctionIds.BIT32_EXTRACT,
		lrotate = FunctionIds.BIT32_LROTATE,
		lshift = FunctionIds.BIT32_LSHIFT,
		replace = FunctionIds.BIT32_REPLACE,
		rrotate = FunctionIds.BIT32_RROTATE,
		rshift = FunctionIds.BIT32_RSHIFT,
		countlz = FunctionIds.BIT32_COUNTLZ,
		countrz = FunctionIds.BIT32_COUNTRZ,
		byteswap = FunctionIds.BIT32_BYTESWAP,
	},
	string = {
		byte = FunctionIds.STRING_BYTE,
		char = FunctionIds.STRING_CHAR,
		len = FunctionIds.STRING_LEN,
		sub = FunctionIds.STRING_SUB,
	},
	table = {
		insert = FunctionIds.TABLE_INSERT,
		unpack = FunctionIds.TABLE_UNPACK,
		create = FunctionIds.TABLE_CREATE,
		clear = FunctionIds.TABLE_CLEAR,
	},
	buffer = {
		readi8 = FunctionIds.BUFFER_READI8,
		readu8 = FunctionIds.BUFFER_READU8,
		writei8 = FunctionIds.BUFFER_WRITEU8,
		writeu8 = FunctionIds.BUFFER_WRITEU8,
		readi16 = FunctionIds.BUFFER_READI16,
		readu16 = FunctionIds.BUFFER_READU16,
		writei16 = FunctionIds.BUFFER_WRITEU16,
		writeu16 = FunctionIds.BUFFER_WRITEU16,
		readi32 = FunctionIds.BUFFER_READI32,
		readu32 = FunctionIds.BUFFER_READU32,
		writei32 = FunctionIds.BUFFER_WRITEU32,
		writeu32 = FunctionIds.BUFFER_WRITEU32,
		readf32 = FunctionIds.BUFFER_READF32,
		writef32 = FunctionIds.BUFFER_WRITEF32,
		readf64 = FunctionIds.BUFFER_READF64,
		writef64 = FunctionIds.BUFFER_WRITEF64,
		readvectorf32x2 = FunctionIds.BUFFER_READVECTORF32X2,
		readvectorf32x3 = FunctionIds.BUFFER_READVECTORF32X3,
		readvectorf32x4 = FunctionIds.BUFFER_READVECTORF32X4,
		writevectorf32x2 = FunctionIds.BUFFER_WRITEVECTORF32X2,
		writevectorf32x3 = FunctionIds.BUFFER_WRITEVECTORF32X3,
		writevectorf32x4 = FunctionIds.BUFFER_WRITEVECTORF32X4,
	},
	vector = {
		create = FunctionIds.VECTOR,
		magnitude = FunctionIds.VECTOR_MAGNITUDE,
		normalize = FunctionIds.VECTOR_NORMALIZE,
		cross = FunctionIds.VECTOR_CROSS,
		dot = FunctionIds.VECTOR_DOT,
		floor = FunctionIds.VECTOR_FLOOR,
		ceil = FunctionIds.VECTOR_CEIL,
		abs = FunctionIds.VECTOR_ABS,
		sign = FunctionIds.VECTOR_SIGN,
		clamp = FunctionIds.VECTOR_CLAMP,
		min = FunctionIds.VECTOR_MIN,
		max = FunctionIds.VECTOR_MAX,
		lerp = FunctionIds.VECTOR_LERP,
	},
}

-- from Builtins.cpp:getBuiltinInfo
const InfoGroups = {
	{
		Info = vector.create(-1, -1, 0),
		Ids = { FunctionIds.NONE, FunctionIds.ASSERT, FunctionIds.STRING_BYTE, FunctionIds.TABLE_UNPACK, FunctionIds.SELECT_VARARG },
	},
	{
		Info = vector.create(-1, 0, 0),
		Ids = { FunctionIds.TABLE_INSERT },
	},
	{
		Info = vector.create(-1, 1, 0),
		Ids = {
			FunctionIds.MATH_LOG,
			FunctionIds.MATH_MAX,
			FunctionIds.MATH_MIN,
			FunctionIds.BIT32_BAND,
			FunctionIds.BIT32_BOR,
			FunctionIds.BIT32_BXOR,
			FunctionIds.BIT32_BTEST,
			FunctionIds.BIT32_EXTRACT,
			FunctionIds.BIT32_REPLACE,
			FunctionIds.STRING_CHAR,
			FunctionIds.STRING_SUB,
			FunctionIds.TABLE_CREATE,
			FunctionIds.VECTOR,
			FunctionIds.TONUMBER,
			FunctionIds.VECTOR_MIN,
			FunctionIds.VECTOR_MAX,
		},
	},
	{
		Info = vector.create(1, 0, 0),
		Ids = { FunctionIds.TABLE_CLEAR },
	},
	{
		Info = vector.create(1, 1, 0),
		Ids = { FunctionIds.TYPE, FunctionIds.TYPEOF, FunctionIds.GETMETATABLE, FunctionIds.TOSTRING },
	},
	{
		Info = vector.create(2, 1, 0),
		Ids = { FunctionIds.RAWGET, FunctionIds.RAWEQUAL, FunctionIds.SETMETATABLE },
	},
	{
		Info = vector.create(3, 1, 0),
		Ids = { FunctionIds.RAWSET },
	},
	{
		Info = vector.one,
		Ids = {
			FunctionIds.MATH_ABS,
			FunctionIds.MATH_ACOS,
			FunctionIds.MATH_ASIN,
			FunctionIds.MATH_ATAN,
			FunctionIds.MATH_CEIL,
			FunctionIds.MATH_COSH,
			FunctionIds.MATH_COS,
			FunctionIds.MATH_DEG,
			FunctionIds.MATH_EXP,
			FunctionIds.MATH_FLOOR,
			FunctionIds.MATH_LOG10,
			FunctionIds.MATH_RAD,
			FunctionIds.MATH_SINH,
			FunctionIds.MATH_SIN,
			FunctionIds.MATH_SQRT,
			FunctionIds.MATH_TANH,
			FunctionIds.MATH_TAN,
			FunctionIds.MATH_SIGN,
			FunctionIds.MATH_ROUND,
			FunctionIds.MATH_ISNAN,
			FunctionIds.MATH_ISINF,
			FunctionIds.MATH_ISFINITE,
			FunctionIds.BIT32_BNOT,
			FunctionIds.BIT32_COUNTLZ,
			FunctionIds.BIT32_COUNTRZ,
			FunctionIds.BIT32_BYTESWAP,
			FunctionIds.STRING_LEN,
			FunctionIds.RAWLEN,
			FunctionIds.VECTOR_MAGNITUDE,
			FunctionIds.VECTOR_NORMALIZE,
			FunctionIds.VECTOR_FLOOR,
			FunctionIds.VECTOR_CEIL,
			FunctionIds.VECTOR_ABS,
			FunctionIds.VECTOR_SIGN,
		},
	},
	{
		Info = vector.create(1, 2, 1),
		Ids = { FunctionIds.MATH_FREXP, FunctionIds.MATH_MODF },
	},
	{
		Info = vector.create(2, 1, 1),
		Ids = {
			FunctionIds.MATH_ATAN2,
			FunctionIds.MATH_FMOD,
			FunctionIds.MATH_LDEXP,
			FunctionIds.MATH_POW,
			FunctionIds.BIT32_ARSHIFT,
			FunctionIds.BIT32_LROTATE,
			FunctionIds.BIT32_LSHIFT,
			FunctionIds.BIT32_RROTATE,
			FunctionIds.BIT32_RSHIFT,
			FunctionIds.BUFFER_READI8,
			FunctionIds.BUFFER_READU8,
			FunctionIds.BUFFER_READI16,
			FunctionIds.BUFFER_READU16,
			FunctionIds.BUFFER_READI32,
			FunctionIds.BUFFER_READU32,
			FunctionIds.BUFFER_READF32,
			FunctionIds.BUFFER_READF64,
			FunctionIds.BUFFER_READVECTORF32X2,
			FunctionIds.BUFFER_READVECTORF32X3,
			FunctionIds.BUFFER_READVECTORF32X4,
			FunctionIds.VECTOR_CROSS,
			FunctionIds.VECTOR_DOT,
		},
	},
	{
		Info = vector.create(3, 0, 1),
		Ids = {
			FunctionIds.BUFFER_WRITEU8,
			FunctionIds.BUFFER_WRITEU16,
			FunctionIds.BUFFER_WRITEU32,
			FunctionIds.BUFFER_WRITEF32,
			FunctionIds.BUFFER_WRITEF64,
			FunctionIds.BUFFER_WRITEVECTORF32X2,
			FunctionIds.BUFFER_WRITEVECTORF32X3,
			FunctionIds.BUFFER_WRITEVECTORF32X4,
		},
	},
	{
		Info = vector.create(3, 1, 1),
		Ids = { FunctionIds.MATH_CLAMP, FunctionIds.MATH_LERP, FunctionIds.BIT32_EXTRACTK, FunctionIds.VECTOR_CLAMP, FunctionIds.VECTOR_LERP },
	},
}

const Infos: { [number]: vector } = {}

for _, Group in InfoGroups do
	for _, Id in Group.Ids do
		Infos[Id] = Group.Info
	end
end

-- from Builtins.h:Builtin
export type Builtin = { object: string?, method: string? }

--// the arrays of the tree being analyzed, set by the exported functions
local Nodes: { vector } = {}
local Strings: { string } = {}

--// the library and function names, both nil when the expression is no builtin; no table per call site
-- from Builtins.cpp:getBuiltin
const function ResolveBuiltin(Id: number, Globals: { [string]: number }, Variables: ValueTracking.Variables): (string?, string?)
	const Data = Nodes[Id]
	const Kind = Data.x

	if Kind == ExprIndexName then
		local Object = Nodes[Data.y]

		--// a local that is never written may hold the library itself, as in `local m = math` or `local math = math or other`
		if Object.x == ExprLocal then
			const Binding = Object.y

			if Variables.written[Binding] then
				return nil, nil
			end

			const Init = Variables.init[Binding]

			if Init == 0 then
				return nil, nil
			end

			const InitData = Nodes[Init]

			Object = if InitData.x == ExprOr then Nodes[InitData.y] else InitData
		end

		if Object.x == ExprGlobal then
			const Name = Strings[Object.y]

			if (Globals[Name] or GlobalDefault) == GlobalDefault then
				return Name, Strings[Data.z]
			end
		end
	elseif Kind == ExprGlobal then
		const Name = Strings[Data.y]

		if (Globals[Name] or GlobalDefault) == GlobalDefault then
			return nil, Name
		end
	elseif Kind == ExprLocal then
		const Binding = Data.y
		const Init = Variables.init[Binding]

		if Init ~= 0 and not Variables.written[Binding] then
			return ResolveBuiltin(Init, Globals, Variables)
		end
	end

	return nil, nil
end

-- from Builtins.cpp:getBuiltin
const function GetBuiltin(Tree: Syntax.Tree, Id: number, Globals: { [string]: number }, Variables: ValueTracking.Variables): Builtin
	Nodes = Tree.nodes
	Strings = Tree.strings

	const Object, Method = ResolveBuiltin(Id, Globals, Variables)

	return { object = Object, method = Method }
end

--// -1 when the name is not a builtin function
-- from Builtins.cpp:getBuiltinFunctionId
const function GetBuiltinFunctionId(Object: string?, Method: string, VectorLib: string?, VectorCtor: string?): number
	const Methods = if Object then (LibraryIds :: { [string]: { [string]: number } })[Object] else GlobalIds :: { [string]: number }

	if Methods then
		if const Id = Methods[Method] then
			return Id
		end
	end

	if Method == VectorCtor and Object == VectorLib then
		return FunctionIds.VECTOR
	end

	return -1
end

--// records the builtin each of the calls resolves to
-- from Builtins.cpp:BuiltinVisitor::visit
const function AnalyzeCalls(Tree: Syntax.Tree, Result: { [number]: number }, Globals: { [string]: number }, Variables: ValueTracking.Variables, VectorLib: string?, VectorCtor: string?, Calls: { number })
	const Lists = Tree.lists

	Nodes = Tree.nodes
	Strings = Tree.strings

	for _, Call in Calls do
		const Data = Nodes[Call]

		if Data.x == ExprMethodCall then
			continue
		end

		const Object, Method = ResolveBuiltin(Data.y, Globals, Variables)

		if Method == nil then
			continue
		end

		const Id = GetBuiltinFunctionId(Object, Method, VectorLib, VectorCtor)

		if Id < 0 then
			continue
		end

		--// `select` is only a builtin when its second and last argument is `...`
		if Id == FunctionIds.SELECT_VARARG then
			const Arguments = Data.z

			if Lists[Arguments] ~= 2 or Nodes[Lists[Arguments + 2]].x ~= ExprVarargs then
				continue
			end
		end

		Result[Call] = Id
	end
end

-- from Builtins.cpp:analyzeBuiltins
const function AnalyzeBuiltins(Tree: Syntax.Tree, Result: { [number]: number }, Globals: { [string]: number }, Variables: ValueTracking.Variables, VectorLib: string?, VectorCtor: string?, Root: number)
	const Calls: { number } = {}

	--// method calls are never builtins
	const Walk = Visit(Tree, function(Id: number, Data: vector): boolean
		if Data.x == ExprCall then
			table.insert(Calls, Id)
		end

		return true
	end)

	Walk(Root)
	AnalyzeCalls(Tree, Result, Globals, Variables, VectorLib, VectorCtor, Calls)
end

--// returns the parameter count, result count and flags of a builtin
-- from Builtins.cpp:getBuiltinInfo
const function GetBuiltinInfo(Id: number): (number, number, number)
	const Info = Infos[Id]

	return Info.x, Info.y, Info.z
end

return {
	FunctionIds = FunctionIds,
	GetBuiltin = GetBuiltin,
	AnalyzeBuiltins = AnalyzeBuiltins,
	AnalyzeCalls = AnalyzeCalls,
	GetBuiltinInfo = GetBuiltinInfo,
}
