--!strict
--!optimize 2
--!native

--[[
	The flat syntax tree shared by the parser and the compiler, and the helpers both need to place errors.

	Invariants
		A node is an id. `nodes[Id]` is `vector(Kind, A, B)` and `locations[Id]` is `vector(BeginOffset, EndOffset, Line)`:
		zero-based byte offsets (end exclusive) and the zero-based begin line.
		Node, list, string, number, record and local references are all ids starting at 1; 0 is "none".
		A list is an offset into `lists`: `lists[List]` is the number of entries and they follow it. List 1 is empty.
		`lineStarts[Line + 1]` is the byte offset where a line begins.
		Offsets and ids stay below 2^24 so the vector components are exact.

	Design Notes
		Kinds, their numbers and what `A` and `B` hold are listed below. `+1` is the slot at `nodes[Id + 1]`, which only
		continues the node before it. `s:` is an index into `strings`, `l:` into the local arrays.
		Node and field names follow upstream `Ast.h`. Fields the compiler never reads are not stored.
		Modules declare the kinds they test as local constants, so the comparisons fold.

		Expressions, every kind up to 37:
		 1 ExprGroup            expr
		 2 ExprConstantNil
		 3 ExprConstantBool     0 or 1
		 4 ExprConstantNumber   index into `numbers`
		 5 ExprConstantString   s:value
		 6 ExprLocal            l:local, upvalue 0 or 1
		 7 ExprGlobal           s:name
		 8 ExprVarargs
		 9 ExprCall             func, list of arguments
		10 ExprMethodCall       func, list of arguments
		11 ExprIndexName        expr, s:index           +1 is the location of the index, as `nodes[Id + 1]`
		12 ExprIndexExpr        expr, index
		13 ExprFunction         body, index into `functionRecords`
		14 ExprTable            list of (item kind, key or 0, value) triples; the count is the number of entries, not items
		15 ExprTypeAssertion    expr, annotation type
		16 ExprIfElse           condition, trueExpr     +1: falseExpr, l:conditionLocal or 0
		17 ExprInterpString     list of s:sections, list of expressions; one more section than expressions
		18 ExprInstantiate      expr
		19..21 unary, 19 + operator: expr
		22..37 binary, 22 + operator: left, right

		Statements:
		38 StatBlock            list of statements
		39 StatIf               condition, thenbody     +1: elsebody or 0, l:conditionLocal or 0
		40 StatWhile            condition, body         +1: l:conditionLocal or 0
		41 StatRepeat           condition, body
		42 StatBreak
		43 StatContinue
		44 StatReturn           list of expressions
		45 StatExpr             expr
		46 StatLocal            list of l:vars, list of values
		47 StatFor              l:var, from             +1 is (to, step or 0, body)
		48 StatForIn            list of l:vars, list of values   +1: body
		49 StatAssign           list of targets, list of values
		50 StatFunction         name, func
		51 StatLocalFunction    l:name, func
		52 StatTypeAlias        index into `aliases`
		53 StatTypeFunction     func, exported 0 or 1; kept because analysis passes walk into the body
		54..61 compound assignment, 54 + operator: var, value

		Types:
		62 TypeReference        s:name, s:prefix or 0
		63 TypeTable            list of (s:name, type) pairs, TypeIndexer or 0; the count is the number of entries
		64 TypeUnion            list of types
		65 TypeGroup            type
		66 TypeFunction
		67 TypeIntersection
		68 TypeOptional
		69 TypeSingletonBool
		70 TypeSingletonString
		71 TypeTypeof
		72 TypeIndexer          indexType, resultType
		73 TypePackExplicit     list of types, tail pack or 0
		74 TypePackVariadic
		75 TypePackGeneric

		Statements the `userDefinedClasses` option enables:
		76 StatClass            index into `classes`

		Unary operators: Not 0, Minus 1, Len 2.
		Binary operators: Add 0, Sub 1, Mul 2, Div 3, FloorDiv 4, Mod 5, Pow 6, Concat 7, CompareNe 8, CompareEq 9,
		CompareLt 10, CompareLe 11, CompareGt 12, CompareGe 13, And 14, Or 15. Compound operators are the first eight.
		Table item kinds: List 0, Record 1, General 2.
		Class declaration modifiers: None 0, Local 1, Const 2, Export 3.
]]

export type FunctionRecord = {
	native: boolean,
	noInline: boolean,
	vararg: boolean,
	generics: { string },
	--// l:self or 0
	self: number,
	--// list of l:arguments
	args: number,
	--// type pack or 0
	returnAnnotation: number,
	functionDepth: number,
	--// nil for anonymous functions
	debugname: string?,
}

export type AliasRecord = { name: string, generics: { string }, type: number, exported: boolean }

--// `func` is the method's `ExprFunction`, 0 for a property
-- from Ast.h:AstClassProperty, AstClassMethod
export type ClassMember = { name: string, location: vector, private: boolean, func: number }

-- from Ast.h:AstStatClass
export type ClassRecord = {
	modifier: number,
	open: boolean,
	--// the `ExprLocal` or `ExprGlobal` a class without modifier assigns, else 0
	nameExpr: number,
	--// l:local the other modifiers declare, else 0
	nameLocal: number,
	name: string,
	nameLocation: vector,
	--// node or 0
	super: number,
	members: { ClassMember },
}

--// the local arrays are indexed by local id; `localDepths` holds `vector(functionDepth, loopDepth, 0)`
export type Tree = {
	root: number,
	--// an `ExprFunction` wrapping `root`, as the compiler's main function
	main: number,
	nodes: { vector },
	locations: { vector },
	lists: { number },
	strings: { string },
	numbers: { number },
	functionRecords: { FunctionRecord },
	aliases: { AliasRecord },
	localNames: { string },
	localLocations: { vector },
	--// type or 0
	localAnnotations: { number },
	localDepths: { vector },
	localExported: { boolean },
	--// what upstream's `FunctionVisitor` gathers: inner functions before outer ones
	functions: { number },
	calls: { number },
	classes: { ClassRecord },
	--// `ExprIndexName` nodes that name a private class member, by node id
	privateAccess: { [number]: boolean },
	--// `ExprCall` nodes whose only argument is a table constructor without parentheses, by node id; filled only with classes enabled
	tableCalls: { [number]: boolean },
	mentionsFenv: boolean,
	lineStarts: { number },
	hotComments: { string },
}

--// zero-based line containing an offset
const function GetLine(LineStarts: { number }, Offset: number): number
	local Low = 1
	local High = #LineStarts

	while Low < High do
		const Middle = (Low + High + 1) // 2

		if LineStarts[Middle] <= Offset then
			Low = Middle
		else
			High = Middle - 1
		end
	end

	return Low - 1
end

const function Raise(ErrorKind: string, LineStarts: { number }, Offset: number, Line: number, Message: string): never
	error(`({Line + 1},{Offset - LineStarts[Line + 1] + 1}): {ErrorKind}: {Message}`, 0)
end

return { GetLine = GetLine, Raise = Raise }
