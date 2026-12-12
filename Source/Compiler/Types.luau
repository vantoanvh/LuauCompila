--!strict
--!optimize 2
--!native

--[[
	Derives bytecode type information for functions, locals and expressions from annotations and operations.

	Design Notes
		Bytecode types are the values of `LuauBytecodeType`. A function's type information is a string of them:
		function, parameter count, then one type per parameter, `self` first.
		Inferred types travel as type ids: a type node of the tree, 0 for none, or negative for a type made here, which
		indexes `BuiltinTypeNames`. Like upstream's, the latter never resolve to a type alias of the script, even one of
		the same name.
]]

const Builtins = require("./Builtins")
const Syntax = require("../Ast/Syntax")
const Visit = require("../Ast/Visit")

--// node kinds, see `Syntax`
const ExprGroup = 1
const ExprConstantBool = 3
const ExprConstantNumber = 4
const ExprConstantString = 5
const ExprLocal = 6
const ExprGlobal = 7
const ExprCall = 9
const ExprMethodCall = 10
const ExprIndexName = 11
const ExprIndexExpr = 12
const ExprFunction = 13
const ExprTypeAssertion = 15
const ExprIfElse = 16
const ExprInterpString = 17
const FirstUnary = 19
const FirstBinary = 22
const StatBlock = 38
const StatIf = 39
const StatRepeat = 41
const StatExpr = 45
const StatLocal = 46
const StatFor = 47
const StatForIn = 48
const StatAssign = 49
const StatLocalFunction = 51
const StatTypeAlias = 52
const TypeReference = 62
const TypeTable = 63
const TypeUnion = 64
const TypeGroup = 65
const TypeFunction = 66
const TypeOptional = 68
const TypeSingletonBool = 69
const TypeSingletonString = 70
const TypePackExplicit = 73

--// values of `LuauBytecodeType`
const BytecodeNil = 0
const BytecodeBoolean = 1
const BytecodeNumber = 2
const BytecodeString = 3
const BytecodeTable = 4
const BytecodeFunction = 5
const BytecodeThread = 6
const BytecodeUserdata = 7
const BytecodeVector = 8
const BytecodeBuffer = 9
const BytecodeAny = 15
const BytecodeOptionalBit = 128
const BytecodeInvalid = 256

--// see `Syntax` and `ValueTracking`
const UnaryNot = 0
const UnaryMinus = 1
const BinaryConcat = 7
const BinaryCompareNe = 8
const BinaryCompareGe = 13
const BinaryAnd = 14
const GlobalDefault = 0

-- from Types.cpp:getPrimitiveType
const PrimitiveTypes = {
	["nil"] = BytecodeNil,
	boolean = BytecodeBoolean,
	number = BytecodeNumber,
	string = BytecodeString,
	thread = BytecodeThread,
	buffer = BytecodeBuffer,
	vector = BytecodeVector,
	any = BytecodeAny,
	unknown = BytecodeAny,
}

const NoGenerics: { string } = {}

-- from Types.h:BuiltinAstTypes
const BuiltinTypeNames = { "boolean", "number", "string", "vector" }

const BooleanType = -1
const NumberType = -2
const StringType = -3
const VectorType = -4

--// builtins missing here return a type that cannot be told
-- from Types.cpp:visit
const BuiltinResults: { [number]: number } = {}

const BuiltinResultGroups = {
	{
		Result = NumberType,
		Ids = {
			Builtins.FunctionIds.MATH_ABS,
			Builtins.FunctionIds.MATH_ACOS,
			Builtins.FunctionIds.MATH_ASIN,
			Builtins.FunctionIds.MATH_ATAN2,
			Builtins.FunctionIds.MATH_ATAN,
			Builtins.FunctionIds.MATH_CEIL,
			Builtins.FunctionIds.MATH_COSH,
			Builtins.FunctionIds.MATH_COS,
			Builtins.FunctionIds.MATH_DEG,
			Builtins.FunctionIds.MATH_EXP,
			Builtins.FunctionIds.MATH_FLOOR,
			Builtins.FunctionIds.MATH_FMOD,
			Builtins.FunctionIds.MATH_FREXP,
			Builtins.FunctionIds.MATH_LDEXP,
			Builtins.FunctionIds.MATH_LOG10,
			Builtins.FunctionIds.MATH_LOG,
			Builtins.FunctionIds.MATH_MAX,
			Builtins.FunctionIds.MATH_MIN,
			Builtins.FunctionIds.MATH_MODF,
			Builtins.FunctionIds.MATH_POW,
			Builtins.FunctionIds.MATH_RAD,
			Builtins.FunctionIds.MATH_SINH,
			Builtins.FunctionIds.MATH_SIN,
			Builtins.FunctionIds.MATH_SQRT,
			Builtins.FunctionIds.MATH_TANH,
			Builtins.FunctionIds.MATH_TAN,
			Builtins.FunctionIds.MATH_CLAMP,
			Builtins.FunctionIds.MATH_SIGN,
			Builtins.FunctionIds.MATH_ROUND,
			Builtins.FunctionIds.MATH_LERP,
			Builtins.FunctionIds.BIT32_ARSHIFT,
			Builtins.FunctionIds.BIT32_BAND,
			Builtins.FunctionIds.BIT32_BNOT,
			Builtins.FunctionIds.BIT32_BOR,
			Builtins.FunctionIds.BIT32_BXOR,
			Builtins.FunctionIds.BIT32_BTEST,
			Builtins.FunctionIds.BIT32_EXTRACT,
			Builtins.FunctionIds.BIT32_LROTATE,
			Builtins.FunctionIds.BIT32_LSHIFT,
			Builtins.FunctionIds.BIT32_REPLACE,
			Builtins.FunctionIds.BIT32_RROTATE,
			Builtins.FunctionIds.BIT32_RSHIFT,
			Builtins.FunctionIds.BIT32_COUNTLZ,
			Builtins.FunctionIds.BIT32_COUNTRZ,
			Builtins.FunctionIds.BIT32_EXTRACTK,
			Builtins.FunctionIds.BIT32_BYTESWAP,
			Builtins.FunctionIds.STRING_BYTE,
			Builtins.FunctionIds.STRING_LEN,
			Builtins.FunctionIds.RAWLEN,
			Builtins.FunctionIds.TONUMBER,
			Builtins.FunctionIds.BUFFER_READI8,
			Builtins.FunctionIds.BUFFER_READU8,
			Builtins.FunctionIds.BUFFER_READI16,
			Builtins.FunctionIds.BUFFER_READU16,
			Builtins.FunctionIds.BUFFER_READI32,
			Builtins.FunctionIds.BUFFER_READU32,
			Builtins.FunctionIds.BUFFER_READF32,
			Builtins.FunctionIds.BUFFER_READF64,
			Builtins.FunctionIds.VECTOR_MAGNITUDE,
			Builtins.FunctionIds.VECTOR_DOT,
		},
	},
	{
		Result = StringType,
		Ids = { Builtins.FunctionIds.TYPE, Builtins.FunctionIds.TYPEOF, Builtins.FunctionIds.STRING_CHAR, Builtins.FunctionIds.STRING_SUB, Builtins.FunctionIds.TOSTRING },
	},
	{
		Result = BooleanType,
		Ids = { Builtins.FunctionIds.MATH_ISNAN, Builtins.FunctionIds.MATH_ISINF, Builtins.FunctionIds.MATH_ISFINITE, Builtins.FunctionIds.RAWEQUAL },
	},
	{
		Result = VectorType,
		Ids = {
			Builtins.FunctionIds.VECTOR,
			Builtins.FunctionIds.VECTOR_NORMALIZE,
			Builtins.FunctionIds.VECTOR_CROSS,
			Builtins.FunctionIds.VECTOR_FLOOR,
			Builtins.FunctionIds.VECTOR_CEIL,
			Builtins.FunctionIds.VECTOR_ABS,
			Builtins.FunctionIds.VECTOR_SIGN,
			Builtins.FunctionIds.VECTOR_CLAMP,
			Builtins.FunctionIds.VECTOR_MIN,
			Builtins.FunctionIds.VECTOR_MAX,
			Builtins.FunctionIds.VECTOR_LERP,
			Builtins.FunctionIds.BUFFER_READVECTORF32X2,
			Builtins.FunctionIds.BUFFER_READVECTORF32X3,
			Builtins.FunctionIds.BUFFER_READVECTORF32X4,
		},
	},
}

for _, Group in BuiltinResultGroups do
	for _, Id in Group.Ids do
		BuiltinResults[Id] = Group.Result
	end
end

-- from Types.cpp:buildTypeMap, TypeMapVisitor
const function BuildTypeMap(
	Tree: Syntax.Tree,
	FunctionTypes: { [number]: string },
	LocalTypes: { [number]: number },
	ExprTypes: { [number]: number },
	Root: number,
	HostVectorType: string?,
	BuiltinCalls: { [number]: number },
	Globals: { [string]: number }
)
	const LocalAnnotations = Tree.localAnnotations
	const Records = Tree.functionRecords
	const Aliases = Tree.aliases
	const Strings = Tree.strings
	const Nodes = Tree.nodes
	const Lists = Tree.lists
	const TypeAliases: { [string]: Syntax.AliasRecord } = {}
	const SeenAliases: { [string]: boolean } = {}
	const ResolvedLocals = table.create(#Tree.localNames) :: { [number]: number }
	const ResolvedExprs = table.create(#Nodes) :: { [number]: number }
	const FunctionReturnTypes = table.create(#Tree.localNames) :: { [number]: number }

	--// the aliases that block-level ones hide, false where there was none
	const HiddenNames: { string } = {}
	const HiddenAliases: { Syntax.AliasRecord | false } = {}
	local HiddenCount = 0
	local Walk: (Id: number) -> ()

	--// a name that no alias or generic of the script claims
	-- from Types.cpp:getType, getPrimitiveType
	const function GetNamedType(Name: string): number
		if Name == HostVectorType then
			return BytecodeVector
		end

		--// any other name is host-provided, assumed to be userdata
		return (PrimitiveTypes :: { [string]: number })[Name] or BytecodeUserdata
	end

	--// `SeenAliases` holds the aliases being expanded, and is as it was on return
	-- from Types.cpp:getType, isGeneric
	const function GetType(Type: number, Generics: { string }): number
		if Type < 0 then
			return GetNamedType(BuiltinTypeNames[-Type])
		end

		const Data = Nodes[Type]
		const Kind = Data.x

		if Kind == TypeReference then
			if Data.z ~= 0 then
				return BytecodeAny
			end

			const Name = Strings[Data.y]

			if const Alias = TypeAliases[Name] then
				if SeenAliases[Name] then
					return BytecodeAny
				end

				SeenAliases[Name] = true

				const Expanded = GetType(Alias.type, Alias.generics)

				SeenAliases[Name] = nil

				return Expanded
			end

			if table.find(Generics, Name) then
				return BytecodeAny
			end

			return GetNamedType(Name)
		elseif Kind == TypeTable then
			return BytecodeTable
		elseif Kind == TypeFunction then
			return BytecodeFunction
		elseif Kind == TypeUnion then
			const Options = Data.y
			local IsOptional = false
			local Common = BytecodeInvalid

			for At = Options + 1, Options + Lists[Options] do
				const OptionType = GetType(Lists[At], Generics)

				if OptionType == BytecodeNil then
					IsOptional = true
				elseif Common == BytecodeInvalid then
					Common = OptionType
				elseif Common ~= OptionType then
					return BytecodeAny
				end
			end

			if Common == BytecodeInvalid then
				return BytecodeAny
			end

			return if IsOptional and Common ~= BytecodeAny then bit32.bor(Common, BytecodeOptionalBit) else Common
		elseif Kind == TypeGroup then
			return GetType(Data.y, Generics)
		elseif Kind == TypeOptional then
			return BytecodeNil
		elseif Kind == TypeSingletonBool then
			return BytecodeBoolean
		elseif Kind == TypeSingletonString then
			return BytecodeString
		end

		return BytecodeAny
	end

	--// literals are too frequent to resolve one by one, and builtin types never change meaning
	const NumberBytecode = GetType(NumberType, NoGenerics)
	const StringBytecode = GetType(StringType, NoGenerics)

	--// nil when every parameter is `any`, as such information says nothing
	-- from Types.cpp:getFunctionType
	const function GetFunctionType(Func: Syntax.FunctionRecord): string?
		const Arguments = Func.args
		const ArgumentCount = Lists[Arguments]
		const SelfCount = if Func.self ~= 0 then 1 else 0
		local TypeInfo: buffer? = nil

		for Index = 1, ArgumentCount do
			const Annotation = LocalAnnotations[Lists[Arguments + Index]]

			if Annotation ~= 0 then
				const ArgumentType = GetType(Annotation, Func.generics)

				if ArgumentType ~= BytecodeAny then
					if TypeInfo == nil then
						const Created = buffer.create(2 + SelfCount + ArgumentCount)

						buffer.fill(Created, 0, BytecodeAny)
						buffer.writeu8(Created, 0, BytecodeFunction)
						buffer.writeu8(Created, 1, SelfCount + ArgumentCount)

						if SelfCount == 1 then
							buffer.writeu8(Created, 2, BytecodeTable)
						end

						TypeInfo = Created
					end

					buffer.writeu8(TypeInfo :: buffer, 1 + SelfCount + Index, ArgumentType)
				end
			end
		end

		return if TypeInfo then buffer.tostring(TypeInfo) else nil
	end

	-- from Types.cpp:isMatchingGlobal
	const function IsMatchingGlobal(Id: number, Name: string): boolean
		const Data = Nodes[Id]

		return Data.x == ExprGlobal and Strings[Data.y] == Name and (Globals[Name] or GlobalDefault) == GlobalDefault
	end

	-- from Types.cpp:pushTypeAliases
	const function PushTypeAliases(Statements: number)
		for At = Statements + 1, Statements + Lists[Statements] do
			const Data = Nodes[Lists[At]]

			if Data.x == StatTypeAlias then
				const Alias = Aliases[Data.y]
				const Name = Alias.name

				HiddenCount += 1
				HiddenNames[HiddenCount] = Name
				HiddenAliases[HiddenCount] = TypeAliases[Name] or false
				TypeAliases[Name] = Alias
			end
		end
	end

	-- from Types.cpp:popTypeAliases
	const function PopTypeAliases(Top: number)
		while HiddenCount > Top do
			const Hidden = HiddenAliases[HiddenCount]

			TypeAliases[HiddenNames[HiddenCount]] = if Hidden then Hidden else nil
			HiddenCount -= 1
		end
	end

	--// expands one level of alias only
	-- from Types.cpp:resolveAliases_DEPRECATED
	const function ResolveAliases(Type: number): number
		if Type > 0 then
			const Data = Nodes[Type]

			if Data.x == TypeReference and Data.z == 0 then
				if const Alias = TypeAliases[Strings[Data.y]] then
					return Alias.type
				end
			end
		end

		return Type
	end

	-- from Types.cpp:recordResolvedType
	const function RecordExprType(Id: number, Type: number): number
		const Resolved = ResolveAliases(Type)
		const BytecodeType = GetType(Resolved, NoGenerics)

		ResolvedExprs[Id] = Resolved
		ExprTypes[Id] = BytecodeType

		return BytecodeType
	end

	-- from Types.cpp:recordResolvedType
	const function RecordLocalType(Binding: number, Type: number)
		const Resolved = ResolveAliases(Type)
		const BytecodeType = GetType(Resolved, NoGenerics)

		ResolvedLocals[Binding] = Resolved

		if BytecodeType ~= BytecodeAny then
			LocalTypes[Binding] = BytecodeType
		end
	end

	--// literals are left out of `ResolvedExprs`: their kind names their type
	const function GetResolved(Id: number): number
		if const Resolved = ResolvedExprs[Id] then
			return Resolved
		end

		const Kind = Nodes[Id].x

		return if Kind == ExprConstantNumber then NumberType elseif Kind == ExprConstantString or Kind == ExprInterpString then StringType else 0
	end

	--// 0 when the expression is not known to be a table with an indexer
	-- from Types.cpp:tryGetTableIndexer
	const function TryGetTableIndexer(Id: number): number
		const Resolved = GetResolved(Id)

		if Resolved <= 0 then
			return 0
		end

		const Data = Nodes[Resolved]

		return if Data.x == TypeTable then Data.z else 0
	end

	--// expressions not handled here have no type that could be told
	-- from Types.cpp:visit
	const function Visitor(Id: number, Data: vector): boolean
		const Kind = Data.x

		if Kind == ExprLocal then
			const Binding = Data.y
			const Annotation = LocalAnnotations[Binding]

			if Annotation ~= 0 then
				const BytecodeType = RecordExprType(Id, Annotation)

				if BytecodeType ~= BytecodeAny then
					LocalTypes[Binding] = BytecodeType
				end
			elseif const Resolved = ResolvedLocals[Binding] then
				LocalTypes[Binding] = RecordExprType(Id, Resolved)
			end

			return false
		elseif Kind == ExprConstantNumber then
			ExprTypes[Id] = NumberBytecode

			return false
		elseif Kind == ExprGlobal then
			return false
		elseif Kind == ExprConstantString or Kind == ExprInterpString then
			--// upstream does not walk into an interpolated string's expressions
			ExprTypes[Id] = StringBytecode

			return false
		elseif Kind == StatAssign or Kind == StatExpr then
			--// nothing to record; frequent enough to leave the chain early
			return true
		elseif Kind == ExprCall or Kind == ExprMethodCall then
			if const BuiltinId = BuiltinCalls[Id] then
				if const Result = BuiltinResults[BuiltinId] then
					RecordExprType(Id, Result)
				end
			else
				const Func = Nodes[Data.y]

				if Func.x == ExprLocal then
					if const Returned = FunctionReturnTypes[Func.y] then
						RecordExprType(Id, Returned)
					end
				end
			end
		elseif Kind == ExprIndexName then
			const Object = Data.y
			const Index = Strings[Data.z]

			Walk(Object)

			const Resolved = GetResolved(Object)

			if Resolved > 0 and Nodes[Resolved].x == TypeTable then
				const Properties = Nodes[Resolved].y

				for At = Properties + 1, Properties + Lists[Properties], 2 do
					if Strings[Lists[At]] == Index then
						RecordExprType(Id, Lists[At + 1])

						return false
					end
				end
			end

			if ExprTypes[Object] == BytecodeVector and (Index == "x" or Index == "y" or Index == "z" or Index == "X" or Index == "Y" or Index == "Z") then
				RecordExprType(Id, NumberType)
			elseif (Index == "zero" or Index == "one") and IsMatchingGlobal(Object, "vector") then
				RecordExprType(Id, VectorType)
			end

			return false
		elseif Kind == StatBlock then
			const Statements = Data.y
			const Top = HiddenCount

			PushTypeAliases(Statements)

			for At = Statements + 1, Statements + Lists[Statements] do
				Walk(Lists[At])
			end

			PopTypeAliases(Top)

			return false
		elseif Kind == StatLocal then
			const Bindings = Data.y
			const Values = Data.z
			const ValueCount = Lists[Values]

			for At = Values + 1, Values + ValueCount do
				Walk(Lists[At])
			end

			--// values past a call or `...` in tail position do not propagate
			for Position = 1, Lists[Bindings] do
				const Binding = Lists[Bindings + Position]

				if LocalAnnotations[Binding] == 0 and Position <= ValueCount then
					const Resolved = GetResolved(Lists[Values + Position])

					if Resolved ~= 0 then
						ResolvedLocals[Binding] = Resolved
					end
				end
			end

			return false
		elseif Kind >= FirstBinary and Kind < StatBlock then
			const Operator = Kind - FirstBinary
			const Left = Data.y
			const Right = Data.z

			Walk(Left)
			Walk(Right)

			if Operator >= BinaryCompareNe and Operator <= BinaryCompareGe then
				RecordExprType(Id, BooleanType)
			elseif Operator ~= BinaryConcat and Operator < BinaryAnd then
				const LeftResolved = GetResolved(Left)
				const RightResolved = GetResolved(Right)

				if LeftResolved ~= 0 and RightResolved ~= 0 then
					const LeftType = ExprTypes[Left]
					const RightType = ExprTypes[Right]

					if LeftType == BytecodeVector then
						RecordExprType(Id, LeftResolved)
					elseif RightType == BytecodeVector then
						RecordExprType(Id, RightResolved)
					elseif LeftType == BytecodeNumber and RightType == BytecodeNumber then
						RecordExprType(Id, LeftResolved)
					end
				end
			end

			return false
		elseif Kind >= FirstUnary and Kind < FirstBinary then
			const Operator = Kind - FirstUnary
			const Operand = Data.y

			Walk(Operand)

			if Operator == UnaryNot then
				RecordExprType(Id, BooleanType)
			elseif Operator == UnaryMinus then
				const Resolved = GetResolved(Operand)

				if Resolved ~= 0 then
					const OperandType = ExprTypes[Operand]

					if OperandType == BytecodeVector or OperandType == BytecodeNumber then
						RecordExprType(Id, Resolved)
					end
				end
			else
				RecordExprType(Id, NumberType)
			end

			return false
		elseif Kind == ExprIndexExpr then
			const Object = Data.y

			Walk(Object)
			Walk(Data.z)

			const Indexer = TryGetTableIndexer(Object)

			if Indexer ~= 0 then
				RecordExprType(Id, Nodes[Indexer].z)
			end

			return false
		elseif Kind == ExprConstantBool then
			RecordExprType(Id, BooleanType)

			return false
		elseif Kind == ExprGroup then
			const Inner = Data.y

			Walk(Inner)

			const Resolved = GetResolved(Inner)

			if Resolved ~= 0 then
				RecordExprType(Id, Resolved)
			end

			return false
		elseif Kind == ExprTypeAssertion then
			Walk(Data.y)
			RecordExprType(Id, Data.z)

			return false
		elseif Kind == ExprFunction then
			FunctionTypes[Id] = GetFunctionType(Records[Data.z])
		elseif Kind == ExprIfElse then
			const Rest = Nodes[Id + 1]
			const Condition = Data.y
			const TrueExpr = Data.z
			const FalseExpr = Rest.x
			const Binding = Rest.y

			Walk(Condition)

			if Binding ~= 0 and LocalAnnotations[Binding] == 0 then
				const Resolved = GetResolved(Condition)

				if Resolved ~= 0 then
					ResolvedLocals[Binding] = Resolved
				end
			end

			Walk(TrueExpr)
			Walk(FalseExpr)

			--// type nodes are not compared, so equal bytecode types stand in for equal types
			const Resolved = GetResolved(TrueExpr)

			if Resolved ~= 0 and ExprTypes[TrueExpr] == ExprTypes[FalseExpr] then
				RecordExprType(Id, Resolved)
			end

			return false
		elseif Kind == StatIf then
			const Rest = Nodes[Id + 1]
			const Binding = Rest.y

			if Binding ~= 0 and LocalAnnotations[Binding] == 0 then
				const Condition = Data.y
				const ElseBody = Rest.x

				Walk(Condition)

				const Resolved = GetResolved(Condition)

				if Resolved ~= 0 then
					ResolvedLocals[Binding] = Resolved
				end

				Walk(Data.z)

				if ElseBody ~= 0 then
					Walk(ElseBody)
				end

				return false
			end
		elseif Kind == StatLocalFunction then
			const Annotation = Records[Nodes[Data.z].z].returnAnnotation

			if Annotation ~= 0 then
				const Pack = Nodes[Annotation]

				if Pack.x == TypePackExplicit then
					const Types = Pack.y

					if Lists[Types] > 0 then
						FunctionReturnTypes[Data.y] = Lists[Types + 1]
					end
				end
			end
		elseif Kind == StatFor then
			RecordLocalType(Data.y, NumberType)
		elseif Kind == StatForIn then
			const Bindings = Data.y
			const Values = Data.z
			const BindingCount = Lists[Bindings]
			const ValueCount = Lists[Values]

			for At = Values + 1, Values + ValueCount do
				Walk(Lists[At])
			end

			--// `pairs`, `ipairs` and generalized iteration over a table with a known indexer
			if BindingCount == 2 and ValueCount == 1 then
				const Value = Lists[Values + 1]
				const ValueData = Nodes[Value]
				const ValueKind = ValueData.x

				if (ValueKind == ExprCall or ValueKind == ExprMethodCall) and Lists[ValueData.z] == 1 then
					const IsIpairs = IsMatchingGlobal(ValueData.y, "ipairs")

					if IsIpairs or IsMatchingGlobal(ValueData.y, "pairs") then
						const Indexer = TryGetTableIndexer(Lists[ValueData.z + 1])

						if Indexer ~= 0 then
							const IndexerData = Nodes[Indexer]

							RecordLocalType(Lists[Bindings + 1], if IsIpairs then NumberType else IndexerData.y)
							RecordLocalType(Lists[Bindings + 2], IndexerData.z)
						end
					end
				else
					const Indexer = TryGetTableIndexer(Value)

					if Indexer ~= 0 then
						const IndexerData = Nodes[Indexer]

						RecordLocalType(Lists[Bindings + 1], IndexerData.y)
						RecordLocalType(Lists[Bindings + 2], IndexerData.z)
					end
				end
			end

			for At = Bindings + 1, Bindings + BindingCount do
				const Binding = Lists[At]
				const Annotation = LocalAnnotations[Binding]

				if Annotation ~= 0 then
					RecordLocalType(Binding, Annotation)
				end
			end

			Walk(Nodes[Id + 1].x)

			return false
		elseif Kind == StatRepeat then
			--// the condition sees the aliases of the body
			const Statements = Nodes[Data.z].y
			const Top = HiddenCount

			PushTypeAliases(Statements)

			for At = Statements + 1, Statements + Lists[Statements] do
				Walk(Lists[At])
			end

			Walk(Data.y)
			PopTypeAliases(Top)

			return false
		end

		return true
	end

	Walk = Visit(Tree, Visitor)
	Walk(Root)
end

return BuildTypeMap
