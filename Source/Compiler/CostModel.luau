--!strict
--!optimize 2
--!native

--[[
	Estimates the cost of a function or loop body for inlining and unrolling decisions.

	Owned State
		The tree arrays, variable masks and running result of the walk in progress. `ModelCost` sets them up, and the
		model of an immediately invoked function saves and restores the masks and result around its nested walk.

	Design Notes
		A model is 8 bytes: the baseline cost, then the discount for each of seven variables when it is constant.
		Every byte saturates at 127. A model travels as two u32 halves, low bytes first, as it does in the result buffer.
		A constant mask only ever holds whole bytes, so it travels as 8 bits, one per byte: 0xff for a literal.
]]

const Syntax = require("../Ast/Syntax")
const Constants = require("./Constants")
const CreateWalker = require("../Ast/Visit")

--// node kinds, see `Syntax`
const ExprGroup = 1
const ExprConstantNil = 2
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
const StatLocal = 46
const StatFor = 47
const StatForIn = 48
const StatAssign = 49
const FirstCompound = 54
const TypeReference = 62

const LiteralMask = 0xff
const ConstantUnknown = 0
const ConstantNumber = 3

local Tree: Syntax.Tree
local Nodes: { vector } = {}
local Lists: { number } = {}
local Walk: (Id: number) -> ()

local Vars: { [number]: number } = {}
local ResultLow = 0
local ResultHigh = 0
local BuiltinCalls: { [number]: number } = {}
local ExprConstants: { [number]: Constants.Constant } = {}

-- from CostModel.cpp:parallelAddSat
const function AddSat(X: number, Y: number): number
	const Sum = X + Y
	const Saturated = bit32.band(Sum, 0x80808080)

	return bit32.bor(bit32.bxor(Sum, Saturated), Saturated - bit32.rshift(Saturated, 7))
end

-- from CostModel.cpp:parallelMulSat
const function MulSat(Model: number, Factor: number): number
	const Clamped = math.min(Factor, 127)
	const Low = Clamped * bit32.band(Model, 0x007f007f)
	const High = Clamped * bit32.band(bit32.rshift(Model, 8), 0x007f007f)
	const LowSaturated = bit32.band(Low + 0x7f807f80, 0x80008000)
	const HighSaturated = bit32.band(High + 0x7f807f80, 0x80008000)
	const Saturated = bit32.bor(HighSaturated, bit32.rshift(LowSaturated, 8))
	const Products = bit32.bor(bit32.lshift(bit32.band(High, 0x007f007f), 8), bit32.band(Low, 0x007f007f))

	return bit32.bor(Products, Saturated - bit32.rshift(Saturated, 7))
end

--// spreads 4 mask bits into one 1 per byte: `0x0101010101010101 & mask`
const function SpreadMask(Bits: number): number
	return bit32.bor(bit32.band(Bits, 1), bit32.lshift(bit32.band(Bits, 2), 7), bit32.lshift(bit32.band(Bits, 4), 14), bit32.lshift(bit32.band(Bits, 8), 21))
end

-- from CostModel.cpp:Cost::fold
const function Fold(LeftLow: number, LeftHigh: number, LeftMask: number, RightLow: number, RightHigh: number, RightMask: number): (number, number, number)
	local Low = AddSat(LeftLow, RightLow)
	local High = AddSat(LeftHigh, RightHigh)
	const Mask = bit32.band(LeftMask, RightMask)

	if Mask ~= LiteralMask then
		Low = AddSat(Low, bit32.bor(1, SpreadMask(bit32.band(Mask, 15))))
		High = AddSat(High, SpreadMask(bit32.rshift(Mask, 4)))
	end

	return Low, High, Mask
end

-- from CostModel.cpp:CostVisitor::model
const function Model(Id: number): (number, number, number)
	const Found = ExprConstants[Id]

	if Found and Found.kind ~= ConstantUnknown then
		return 0, 0, LiteralMask
	end

	const Data = Nodes[Id]
	const Kind = Data.x

	if Kind == ExprGroup or Kind == ExprTypeAssertion or Kind == ExprInstantiate then
		return Model(Data.y)
	elseif Kind >= ExprConstantNil and Kind <= ExprConstantString then
		--// nil, boolean, number and string
		return 0, 0, LiteralMask
	elseif Kind == ExprLocal then
		return 0, 0, Vars[Data.y] or 0
	elseif Kind == ExprGlobal then
		return 1, 0, 0
	elseif Kind == ExprVarargs then
		return 3, 0, 0
	elseif Kind == ExprCall or Kind == ExprMethodCall then
		const Callee = Data.y
		const Arguments = Data.z
		const Count = Lists[Arguments]
		const Bfid = BuiltinCalls[Id]
		const Builtin = Bfid ~= nil and Bfid ~= 0
		const BuiltinShort = Builtin and Count <= 3
		local Low = if Builtin then 2 else 3
		local High = 0

		if not Builtin then
			const FunctionLow, FunctionHigh = Model(Callee)

			Low = AddSat(Low, FunctionLow)
			High = AddSat(High, FunctionHigh)
		end

		for At = Arguments + 1, Arguments + Count do
			const ModelLow, ArgumentHigh = Model(Lists[At])
			const ArgumentLow = if ModelLow == 0 and ArgumentHigh == 0 and not BuiltinShort then 1 else ModelLow

			Low = AddSat(Low, ArgumentLow)
			High = AddSat(High, ArgumentHigh)
		end

		const Func = Constants.UnwrapExprOfKind(Tree, Callee, ExprFunction)

		if Func ~= 0 then
			const OuterVars = Vars
			const OuterLow = ResultLow
			const OuterHigh = ResultHigh

			Vars = {}
			ResultLow = 0
			ResultHigh = 0
			Walk(Nodes[Func].y)
			Low = AddSat(Low, ResultLow)
			High = AddSat(High, ResultHigh)
			Vars = OuterVars
			ResultLow = OuterLow
			ResultHigh = OuterHigh
		end

		return Low, High, 0
	elseif Kind == ExprIndexName then
		const Low, High = Model(Data.y)

		return AddSat(Low, 1), High, 0
	elseif Kind == ExprIndexExpr then
		const ObjectLow, ObjectHigh = Model(Data.y)
		const IndexLow, IndexHigh = Model(Data.z)

		return AddSat(AddSat(ObjectLow, IndexLow), 1), AddSat(ObjectHigh, IndexHigh), 0
	elseif Kind == ExprFunction then
		return 10, 0, 0
	elseif Kind == ExprTable then
		const Items = Data.y
		local Low = 10
		local High = 0

		for At = Items + 1, Items + Lists[Items], 3 do
			const Key = Lists[At + 1]

			if Key ~= 0 then
				const KeyLow, KeyHigh = Model(Key)

				Low = AddSat(Low, KeyLow)
				High = AddSat(High, KeyHigh)
			end

			const ValueLow, ValueHigh = Model(Lists[At + 2])

			Low = AddSat(AddSat(Low, ValueLow), 1)
			High = AddSat(High, ValueHigh)
		end

		return Low, High, 0
	elseif Kind >= FirstUnary and Kind < FirstBinary then
		const Low, High, Mask = Model(Data.y)

		return Fold(Low, High, Mask, 0, 0, LiteralMask)
	elseif Kind >= FirstBinary and Kind < StatBlock then
		const LeftLow, LeftHigh, LeftMask = Model(Data.y)
		const RightLow, RightHigh, RightMask = Model(Data.z)

		return Fold(LeftLow, LeftHigh, LeftMask, RightLow, RightHigh, RightMask)
	elseif Kind == ExprIfElse then
		const Extra = Nodes[Id + 1]
		const ConditionLocal = Extra.y
		const ConditionLow, ConditionHigh, ConditionMask = Model(Data.y)

		if ConditionLocal ~= 0 and ConditionMask ~= 0 then
			Vars[ConditionLocal] = ConditionMask
		end

		const TrueLow, TrueHigh = Model(Data.z)
		const FalseLow, FalseHigh = Model(Extra.x)

		return AddSat(AddSat(AddSat(ConditionLow, TrueLow), FalseLow), 2), AddSat(AddSat(ConditionHigh, TrueHigh), FalseHigh), 0
	elseif Kind == ExprInterpString then
		const Expressions = Data.z
		local Low = 3
		local High = 0

		for At = Expressions + 1, Expressions + Lists[Expressions] do
			const ExpressionLow, ExpressionHigh = Model(Lists[At])

			Low = AddSat(Low, ExpressionLow)
			High = AddSat(High, ExpressionHigh)
		end

		return Low, High, 0
	end

	return 0, 0, 0
end

--// `result += cost`
const function AddResult(Low: number, High: number)
	ResultLow = AddSat(ResultLow, Low)
	ResultHigh = AddSat(ResultHigh, High)
end

-- from CostModel.cpp:CostVisitor::assign
const function Assign(Target: number)
	const Data = Nodes[Target]

	if Data.x == ExprLocal then
		const Binding = Data.y

		if Vars[Binding] ~= nil then
			Vars[Binding] = 0
		end
	end
end

-- from CostModel.cpp:CostVisitor::loop
const function Loop(Body: number, IterationLow: number, IterationHigh: number, Factor: number)
	const BeforeLow = ResultLow
	const BeforeHigh = ResultHigh

	ResultLow = 0
	ResultHigh = 0
	Walk(Body)
	ResultLow = AddSat(BeforeLow, MulSat(AddSat(ResultLow, IterationLow), Factor))
	ResultHigh = AddSat(BeforeHigh, MulSat(AddSat(ResultHigh, IterationHigh), Factor))
end

-- from CostModel.cpp:CostVisitor::getNumber
const function GetNumber(Id: number): number?
	const Found = ExprConstants[Id]

	if Found and Found.kind == ConstantNumber then
		return Found.value :: number
	end

	return nil
end

--// the integer value of a loop bound, or nil outside the exactly countable range
-- from CostModel.cpp:getTripCount
const function GetTripBound(Value: number): number?
	if Value >= -32767 and Value <= 32767 and Value % 1 == 0 then
		return Value
	end

	return nil
end

--// the loop trip count, or -1 when it cannot be computed exactly
-- from CostModel.cpp:getTripCount
const function GetTripCount(From: number, To: number, Step: number): number
	const FromInteger = GetTripBound(From)
	const ToInteger = GetTripBound(To)
	const StepInteger = GetTripBound(Step)

	if FromInteger == nil or ToInteger == nil or StepInteger == nil or StepInteger == 0 then
		return -1
	end

	if (StepInteger < 0 and ToInteger > FromInteger) or (StepInteger > 0 and ToInteger < FromInteger) then
		return 0
	end

	return (ToInteger - FromInteger) // StepInteger + 1
end

-- from CostModel.cpp:CostVisitor::visit
const function Visitor(Id: number, Data: vector): boolean
	const Kind = Data.x

	if Kind < StatBlock then
		AddResult(Model(Id))

		return false
	elseif Kind == StatBlock then
		const Body = Data.y

		for At = Body + 1, Body + Lists[Body] do
			const Statement = Lists[At]

			Walk(Statement)

			if Constants.AlwaysTerminates(Tree, ExprConstants, Statement) then
				break
			end
		end

		return false
	elseif Kind == StatLocal then
		const Targets = Data.y
		const Values = Data.z
		const TargetCount = Lists[Targets]

		for Index = 1, Lists[Values] do
			const Low, High, Mask = Model(Lists[Values + Index])

			if Mask ~= 0 and Index <= TargetCount then
				Vars[Lists[Targets + Index]] = Mask
			end

			AddResult(Low, High)
		end

		return false
	elseif Kind == StatAssign then
		const Targets = Data.y
		const Values = Data.z
		const TargetCount = Lists[Targets]
		const ValueCount = Lists[Values]

		for At = Targets + 1, Targets + TargetCount do
			Assign(Lists[At])
		end

		for Index = 1, math.max(TargetCount, ValueCount) do
			local Low = 0
			local High = 0

			if Index <= TargetCount then
				const TargetLow, TargetHigh = Model(Lists[Targets + Index])

				Low = AddSat(Low, TargetLow)
				High = AddSat(High, TargetHigh)
			end

			if Index <= ValueCount then
				const ValueLow, ValueHigh = Model(Lists[Values + Index])

				Low = AddSat(Low, ValueLow)
				High = AddSat(High, ValueHigh)
			end

			if Low == 0 and High == 0 then
				Low = 1
			end

			AddResult(Low, High)
		end

		return false
	elseif Kind == StatIf then
		const Extra = Nodes[Id + 1]
		const Condition = Data.y
		const ElseBody = Extra.x
		const ConditionLocal = Extra.y

		if ConditionLocal ~= 0 then
			const Mask = select(3, Model(Condition))

			if Mask ~= 0 then
				Vars[ConditionLocal] = Mask
			end
		end

		if Constants.IsConstantFalse(ExprConstants, Condition) then
			if ElseBody ~= 0 then
				Walk(ElseBody)
			end

			return false
		end

		if Constants.IsConstantTrue(ExprConstants, Condition) then
			Walk(Data.z)

			return false
		end

		AddResult(if ElseBody ~= 0 and Nodes[ElseBody].x ~= StatIf then 2 else 1, 0)

		return true
	elseif Kind == StatFor then
		const Rest = Nodes[Id + 1]
		const Start = Data.z
		const Limit = Rest.x
		const Step = Rest.y

		AddResult(Model(Start))
		AddResult(Model(Limit))

		if Step ~= 0 then
			AddResult(Model(Step))
		end

		local TripCount = -1
		const From = GetNumber(Start)
		const To = GetNumber(Limit)
		const StepValue = if Step ~= 0 then GetNumber(Step) else 1

		if From and To and StepValue then
			TripCount = GetTripCount(From, To, StepValue)
		end

		Loop(Rest.z, 1, 0, if TripCount < 0 then 3 else TripCount)

		return false
	elseif Kind == StatForIn then
		const Values = Data.z

		for At = Values + 1, Values + Lists[Values] do
			AddResult(Model(Lists[At]))
		end

		Loop(Nodes[Id + 1].x, 1, 0, 3)

		return false
	elseif Kind == StatWhile then
		const ConditionLocal = Nodes[Id + 1].x
		const Low, High, Mask = Model(Data.y)

		if ConditionLocal ~= 0 and Mask ~= 0 then
			Vars[ConditionLocal] = Mask
		end

		Loop(Data.z, Low, High, 3)

		return false
	elseif Kind == StatRepeat then
		const Low, High = Model(Data.y)

		Loop(Data.z, Low, High, 3)

		return false
	elseif Kind >= FirstCompound and Kind < TypeReference then
		const Target = Data.y

		Assign(Target)
		AddResult(if Nodes[Target].x == ExprLocal then 1 else 2, 0)

		return true
	elseif Kind == StatBreak or Kind == StatContinue then
		AddResult(1, 0)

		return false
	end

	return true
end

--// `Parameters` are the local ids whose being constant the model prices
-- from CostModel.cpp:modelCost
const function ModelCost(Source: Syntax.Tree, Root: number, Parameters: { number }, Builtins: { [number]: number }, Folded: { [number]: Constants.Constant }): buffer
	Tree = Source
	Nodes = Source.nodes
	Lists = Source.lists
	Walk = CreateWalker(Source, Visitor)
	Vars = {}
	ResultLow = 0
	ResultHigh = 0
	BuiltinCalls = Builtins
	ExprConstants = Folded

	for Index = 1, math.min(#Parameters, 7) do
		Vars[Parameters[Index]] = bit32.lshift(1, Index)
	end

	Walk(Root)

	const Result = buffer.create(8)

	buffer.writeu32(Result, 0, ResultLow)
	buffer.writeu32(Result, 4, ResultHigh)

	Vars = {}
	BuiltinCalls = {}
	ExprConstants = {}

	return Result
end

-- from CostModel.cpp:computeCost
const function ComputeCost(Cost: buffer, ConstantVariables: { boolean }): number
	local Result = buffer.readu8(Cost, 0)

	if Result == 0x7f then
		return Result
	end

	for Index = 1, math.min(#ConstantVariables, 7) do
		if ConstantVariables[Index] then
			Result -= bit32.band(buffer.readu8(Cost, Index), 0x7f)
		end
	end

	return Result
end

return {
	ModelCost = ModelCost,
	ComputeCost = ComputeCost,
	GetTripCount = GetTripCount,
}
