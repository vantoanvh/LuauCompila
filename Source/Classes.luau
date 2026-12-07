--!optimize 2
--!strict

--[[
	Runtime of Luau's experimental user-defined classes (bytecode version 100), shared by VM.luau and BakedVM.
	Mirrors the reference VM's lclass.cpp, lclasslib.cpp and the class paths of lvmexecute.cpp and lvmutils.cpp.

	Paradigm
		Classes and objects are newproxy userdata, so indexing, calls, comparisons, arithmetic, tostring, # and iteration of the
		host reach their metatables and need no check on any non-class path of the interpreters.
		An object's metatable is also its storage: public fields under their names, private fields under offset + 1. Public field
		names never begin with '_' and private ones have no runtime name, so neither collides with a metamethod key.
		A class keeps its members by name: Members maps every public member name to true (instance field) or false (static).

	Invariants
		Every class and object metatable holds its Class under ClassKey; the class's own proxy is Class.Proxy.
		An object's metamethods are copied from its class's InstanceMeta when the object is created.
]]

-- The key under which every class and object metatable holds its Class; no program can obtain it.
const ClassKey = newproxy(false)

-- Names the reference VM treats as metamethods (its TM list and __tostring).
const Metamethods = {
	["__index"] = true, ["__newindex"] = true, ["__mode"] = true, ["__namecall"] = true, ["__call"] = true, ["__iter"] = true,
	["__len"] = true, ["__eq"] = true, ["__add"] = true, ["__sub"] = true, ["__mul"] = true, ["__div"] = true, ["__idiv"] = true,
	["__mod"] = true, ["__pow"] = true, ["__unm"] = true, ["__lt"] = true, ["__le"] = true, ["__concat"] = true, ["__type"] = true,
	["__metatable"] = true, ["__tostring"] = true,
} :: { [string]: boolean }

const Comparisons = {
	["__eq"] = true, ["__lt"] = true, ["__le"] = true,
} :: { [string]: boolean }

-- A class or an object.
type Proxy = typeof(newproxy(true))

type Metatable = { [unknown]: unknown }

-- A class: the record behind a class proxy, or a class shape constant before NEWCLASS reifies it.
export type Class = {
	Proxy: Proxy?,
	Name: string,
	Super: Class?,
	Members: { [string]: boolean },
	Fields: { string | false },
	Methods: { string },
	Statics: { [string]: unknown },
	PrivateStatics: { unknown },
	PrivateFieldCount: number,
	OwnPrivateStart: number,
	IsOpen: boolean,
	HasUserInit: boolean,
	InstanceMeta: { [string]: unknown }?,
	Get: ((Object: Proxy, Key: unknown) -> unknown)?,
	Set: ((Object: Proxy, Key: unknown, Value: unknown) -> ())?,
}

-- The constant table a CONSTRUCT instruction duplicates, its keys (nil-valued ones included) and the last class it was matched to.
export type Site = {
	Template: { [unknown]: unknown },
	Keys: { unknown },
	Class: Class?,
	Match: boolean,
}

-- The class behind a class or object, or nil for any other value.
const function Owner(Value: unknown): Class?
	if type(Value) ~= "userdata" then
		return nil
	end

	const Found = getmetatable(Value :: Proxy)

	return if type(Found) == "table" then (Found :: Metatable)[ClassKey] :: Class? else nil
end

-- The reference VM's name for the type of Value in error messages.
const function TypeName(Value: unknown): string
	const Class = Owner(Value)

	if Class == nil then
		return typeof(Value)
	end

	return if Class.Proxy == Value then "class" else "object"
end

const function IsSubclass(Class: Class, Ancestor: Class): boolean
	local Current: Class? = Class

	while Current ~= nil do
		if Current == Ancestor then
			return true
		end

		Current = Current.Super
	end

	return false
end

const function MissingMember(Owned: string, Key: unknown): never
	if type(Key) ~= "string" then
		error(`cannot index {Owned} with a {TypeName(Key)}`)
	end

	error(`this {Owned} does not have a key named '{Key}'`)
end

const function IndexError(Owned: string, Key: unknown): never
	if type(Key) == "string" and #Key <= 64 then
		error(`attempt to index {Owned} with '{Key}'`)
	end

	error(`attempt to index {Owned} with {TypeName(Key)}`)
end

-- The default __tostring of objects: what tostring gives without it, named as an object.
const function ObjectText(Object: Proxy): string
	const Storage: Metatable = getmetatable(Object)

	Storage.__tostring = nil

	const Text = tostring(Object)

	Storage.__tostring = ObjectText

	return `object{string.sub(Text, 9)}`
end

const function NewObject(Class: Class): Proxy
	const Object = newproxy(true)
	const Storage: Metatable = getmetatable(Object)

	Storage.__index = Class.Get
	Storage.__newindex = Class.Set
	Storage.__tostring = ObjectText
	Storage[ClassKey] = Class

	if const InstanceMeta = Class.InstanceMeta then
		for Name, Value in InstanceMeta do
			Storage[Name] = Value
		end
	end

	return Object
end

-- Gives a class record its proxy, member access closures and default constructor (luaR_setupconstructor).
const function Reify(Class: Class): Class
	const Members = Class.Members
	const Statics = Class.Statics
	const Proxy = newproxy(true)
	const ClassMeta: Metatable = getmetatable(Proxy)
	const Text = `class{string.sub(tostring(Proxy), 9)}`

	function Class.Get(Object: Proxy, Key: unknown): unknown
		const Kind = Members[Key :: string]

		if Kind then
			return (getmetatable(Object) :: Metatable)[Key]
		elseif Kind == false then
			return Statics[Key :: string]
		end

		return MissingMember("object", Key)
	end

	function Class.Set(Object: Proxy, Key: unknown, Value: unknown)
		const Kind = Members[Key :: string]

		if Kind then
			(getmetatable(Object) :: Metatable)[Key] = Value
		elseif Kind == false then
			IndexError("object", Key)
		else
			MissingMember("object", Key)
		end
	end

	const function GetStatic(_: unknown, Key: unknown): unknown
		const Value = Statics[Key :: string]

		if Value ~= nil or Members[Key :: string] == false then
			return Value
		end

		return MissingMember("class", Key)
	end

	const function SetStatic(_: unknown, Key: unknown, Value: unknown)
		IndexError("class", Key)
	end

	-- luaR_constructobject: a new object with every member nil, initialized by __init
	const function Construct(_: unknown, ...: unknown): unknown
		const Object = NewObject(Class)
		const Init = Statics.__init :: (...unknown) -> ...unknown

		Init(Object, ...)

		return Object
	end

	const function ShowClass(_: unknown): string
		return Text
	end

	-- luaR_defaultcreateobject: copies every public field from the second argument
	const function DefaultInit(...: unknown)
		if Class.HasUserInit then
			error(`Class {Class.Name} must define a constructor because it is derived from a class that defines one`, 0)
		elseif Class.PrivateFieldCount ~= 0 then
			if Class.Super ~= nil then
				error(`Class {Class.Name} must define a constructor because it or a class it inherits from has private fields`, 0)
			end

			error(`Class {Class.Name} must define a constructor because it has private fields`, 0)
		end

		const Count = select("#", ...)

		if Count ~= 2 then
			error(`The constructor of {Class.Name} must be called with 2 arguments.  Got {Count}`, 0)
		end

		const Object, Properties = ...
		const Of = Owner(Object)

		if Of == nil or Of.Proxy == Object then
			error(`{Class.Name}.__init must be called with an instance of the class as its first argument`, 0)
		elseif Of ~= Class then
			error(`Cannot call {Class.Name}.__init on an instance of class {Of.Name}`, 0)
		end

		const Storage: Metatable = getmetatable(Object :: Proxy)

		for _, Name in Class.Fields do
			if Name then
				Storage[Name] = (Properties :: Metatable)[Name]
			end
		end
	end

	ClassMeta.__index = GetStatic
	ClassMeta.__newindex = SetStatic
	ClassMeta.__call = Construct
	ClassMeta.__tostring = ShowClass
	ClassMeta[ClassKey] = Class
	Class.Proxy = Proxy
	Statics.__init = DefaultInit

	return Class
end

-- A class from its shape constant (LBC_CONSTANT_CLASS_SHAPE): public properties, then private fields, then public methods.
const function New(Name: string, Properties: { string }, PrivateFieldCount: number, Methods: { string }, PrivateMethodCount: number): Class
	const Members: { [string]: boolean } = {}
	const Fields: { string | false } = {}

	for _, Property in Properties do
		Members[Property] = true
		table.insert(Fields, Property)
	end

	for Index = #Properties + 1, #Properties + PrivateFieldCount do
		Fields[Index] = false
	end

	for _, Method in Methods do
		Members[Method] = false
	end

	return Reify({
		Proxy = nil,
		Name = Name,
		Super = nil,
		Members = Members,
		Fields = Fields,
		Methods = Methods,
		Statics = {},
		PrivateStatics = table.create(PrivateMethodCount),
		PrivateFieldCount = PrivateFieldCount,
		OwnPrivateStart = #Properties,
		IsOpen = false,
		HasUserInit = false,
		InstanceMeta = nil,
		Get = nil,
		Set = nil,
	})
end

-- luaR_inheritclass: a new class with Parent's members and Child's, leaving the Child constant untouched.
const function Inherit(Child: Class, Parent: Class): Class
	if not Parent.IsOpen then
		error(`Non-open class '{Parent.Name}' cannot be extended`)
	end

	for _, Name in Parent.Fields do
		if Name and Child.Members[Name] ~= nil then
			error(`Cannot override instance member '{Name}' of parent class '{Parent.Name}' in child class '{Child.Name}'`)
		end
	end

	const Members: { [string]: boolean } = {}
	const Fields: { string | false } = table.clone(Parent.Fields)
	const Methods: { string } = {}
	const Statics: { [string]: unknown } = {}

	for _, Name in Child.Fields do
		table.insert(Fields, Name)
	end

	for _, Name in Fields do
		if Name then
			Members[Name] = true
		end
	end

	for _, Name in Parent.Methods do
		if Child.Members[Name] == nil then
			table.insert(Methods, Name)
			Members[Name] = false
			Statics[Name] = Parent.Statics[Name]
		end
	end

	for _, Name in Child.Methods do
		table.insert(Methods, Name)
		Members[Name] = false
		Statics[Name] = Child.Statics[Name]
	end

	return Reify({
		Proxy = nil,
		Name = Child.Name,
		Super = Parent,
		Members = Members,
		Fields = Fields,
		Methods = Methods,
		Statics = Statics,
		PrivateStatics = table.clone(Child.PrivateStatics),
		PrivateFieldCount = Child.PrivateFieldCount + Parent.PrivateFieldCount,
		OwnPrivateStart = Child.OwnPrivateStart + #Parent.Fields,
		IsOpen = Child.IsOpen,
		HasUserInit = Parent.HasUserInit,
		InstanceMeta = if Parent.InstanceMeta then table.clone(Parent.InstanceMeta) else nil,
		Get = nil,
		Set = nil,
	})
end

-- NEWCLASS: the shape constant's own class, or a new class extending Super.
const function Declare(Class: Class, IsOpen: boolean, HasSuper: boolean, Super: unknown): unknown
	Class.IsOpen = IsOpen

	if not HasSuper then
		return Class.Proxy
	end

	const Parent = Owner(Super)

	if Parent == nil or Parent.Proxy ~= Super then
		error(`attempt to extend a {TypeName(Super)} value`)
	end

	return Inherit(Class, Parent).Proxy
end

-- NEWCLASSMEMBER, public (luaR_addpublicstaticmember).
const function AddMember(Target: unknown, Name: string, Value: unknown)
	const Class = Owner(Target) :: Class

	Class.Statics[Name] = Value
	Class.HasUserInit = Class.HasUserInit or Name == "__init"

	if not Metamethods[Name] then
		return
	end

	local InstanceMeta = Class.InstanceMeta

	if InstanceMeta == nil then
		InstanceMeta = {}
		Class.InstanceMeta = InstanceMeta
	elseif Comparisons[Name] and InstanceMeta[Name] ~= nil then
		error(`Overriding comparison metamethods is not allowed ('{Name}' in class '{Class.Name}')`)
	end

	(InstanceMeta :: { [string]: unknown })[Name] = Value
end

-- NEWCLASSMEMBER, private (luaR_addprivatestaticmember).
const function AddPrivateMember(Target: unknown, Index: number, Value: unknown)
	const Class = Owner(Target) :: Class

	Class.PrivateStatics[Index + 1] = Value
end

-- luaR_classmatchesshape: whether CONSTRUCT can build the object itself instead of calling the class.
const function Matches(Class: Class, Keys: { unknown }): boolean
	if Class.HasUserInit or Class.PrivateFieldCount > 0 then
		return false
	end

	for _, Key in Keys do
		if Class.Members[Key :: string] ~= true then
			return false
		end
	end

	return true
end

-- CONSTRUCT when the callee is userdata (luaR_tryconstructobject): an object when the callee is a class the site's shape
-- matches, otherwise a copy of the template table.
const function Construct(Callee: unknown, Site: Site): unknown
	const Class = Owner(Callee)

	if Class == nil or Class.Proxy ~= Callee then
		return table.clone(Site.Template)
	end

	if Site.Class ~= Class then
		Site.Class = Class
		Site.Match = Matches(Class, Site.Keys)
	end

	if not Site.Match then
		return table.clone(Site.Template)
	end

	const Object = NewObject(Class)
	const Storage: Metatable = getmetatable(Object)

	for Key, Value in Site.Template do
		Storage[Key] = Value
	end

	return Object
end

-- GETPRIVATEFIELD: a private field of an object of Expected, or a private method of Expected through one of its objects or
-- subclasses.
const function GetPrivate(Value: unknown, Expected: unknown, Offset: number, IsStatic: boolean): unknown
	const Of = Owner(Value)

	if Of == nil then
		error(`attempt to access private field of a {TypeName(Value)} value`)
	end

	const Class = Owner(Expected)

	if Class == nil or Class.Proxy ~= Expected then
		error(`attempt to verify object is an instance of a {TypeName(Expected)} value`)
	end

	if Of.Proxy ~= Value then
		if not IsSubclass(Of, Class) then
			error("attempt to illegally access private field")
		elseif IsStatic then
			return Class.PrivateStatics[Offset + 1]
		end

		return (getmetatable(Value :: Proxy) :: Metatable)[Offset + Class.OwnPrivateStart + 1]
	elseif not IsSubclass(Of, Class) then
		error("attempt to illegally access private field of a class")
	elseif not IsStatic then
		error("attempt to access private instance field of a class")
	end

	return Class.PrivateStatics[Offset + 1]
end

-- SETPRIVATEFIELD: assigns a private field of an object of Expected.
const function SetPrivate(Object: unknown, Expected: unknown, Offset: number, Value: unknown)
	const Of = Owner(Object)

	if Of == nil or Of.Proxy == Object then
		error(`attempt to assign private field of a {TypeName(Object)} value`)
	end

	const Class = Owner(Expected)

	if Class == nil or Class.Proxy ~= Expected then
		error(`attempt to assign private field of a {TypeName(Expected)} value`)
	elseif not IsSubclass(Of, Class) then
		error("attempt to assign private field of an object with a different class")
	end

	(getmetatable(Object :: Proxy) :: Metatable)[Offset + Class.OwnPrivateStart + 1] = Value
end

-- Whether Value is an object: NAMECALL leaves a nil method of an object to the CALL, as the reference VM does.
const function IsObject(Value: unknown): boolean
	const Of = Owner(Value)

	return Of ~= nil and Of.Proxy ~= Value
end

-- class.isinstance of the `class` library (lclasslib.cpp).
const function IsInstance(...: unknown): boolean
	const Count = select("#", ...)

	if Count < 1 then
		error("missing argument #1", 0)
	end

	const Value, Expected = ...
	const Class = Owner(Expected)

	if Count < 2 then
		error("missing argument #2 to 'isinstance' (class expected)", 0)
	elseif Class == nil or Class.Proxy ~= Expected then
		error(`invalid argument #2 to 'isinstance' (class expected, got {TypeName(Expected)})`, 0)
	end

	const Of = Owner(Value)

	return Of ~= nil and Of.Proxy ~= Value and IsSubclass(Of, Class)
end

-- class.classof of the `class` library (lclasslib.cpp).
const function ClassOf(...: unknown): unknown
	if select("#", ...) < 1 then
		error("missing argument #1", 0)
	end

	const Value = ...
	const Of = Owner(Value)

	return if Of ~= nil and Of.Proxy ~= Value then Of.Proxy else nil
end

return {
	New = New,
	Declare = Declare,
	AddMember = AddMember,
	AddPrivateMember = AddPrivateMember,
	Construct = Construct,
	GetPrivate = GetPrivate,
	SetPrivate = SetPrivate,
	IsObject = IsObject,
	-- the `class` library; hosts add it to the environment of programs that use classes
	Library = {
		["isinstance"] = IsInstance,
		["classof"] = ClassOf,
	},
}
