--!optimize 2
--!strict

--[[
	One adapter per virtual machine under test. An adapter takes the machine's module and returns `Load`, which runs a
	workload's chunk on that machine and returns the function to time.

	Invariants
		Every machine but the stock VM runs the same bytecode, produced by one upstream compiler.
]]

const NewEnvironment = require("./Environment")

-- from ouro/src/Types.luau:LoadOptions
const OuroOptions = { name = "=Workload" }

export type Timed = (Iterations: number) -> unknown

export type Workload = {
	Iterations: number,
	Bytecode: string?,
	CompileError: string?,
	Chunk: () -> Timed,
}

export type Load = (Workload: Workload) -> Timed

type Main = () -> Timed

type Globals = { [string]: unknown }

--// VM and BakedVM share one interface
type OwnMachine = {
	NewSettings: () -> { VectorCtor: unknown, VectorSize: number },
	Load: (Bytecode: string, Environment: Globals, Settings: unknown) -> Main,
}

-- from fiu/Source.lua:luau_load
type Fiu = {
	luau_newsettings: () -> { [string]: unknown },
	luau_load: (Bytecode: string, Environment: Globals, Settings: { [string]: unknown }) -> Main,
}

-- from finu/Finu/Source.luau:translate
type Finu = {
	deserialize: (Bytecode: buffer) -> unknown,
	translate: (Prototype: unknown, Environment: Globals) -> Main,
}

-- from ouro/src/VM/init.luau:loadBytecode
type Ouro = {
	VM: {
		loadBytecode: (Bytecode: string, Options: typeof(OuroOptions)) -> (Main?, string?),
	},
}

-- from luauception/src/luau_entrypoint/LuauVM/init.luau:LuauVM
type Guest = {
	State: number,
	WASM: { [string]: (...number) -> number },
	Load: (self: Guest, Bytecode: string, ChunkName: string) -> boolean,
	LOpenLibs: (self: Guest) -> (),
	LSandbox: (self: Guest) -> (),
	LSandboxThread: (self: Guest) -> (),
	Type: (self: Guest, Index: number) -> number,
	TypeName: (self: Guest, Kind: number) -> string,
	ToNumber: (self: Guest, Index: number) -> number,
	ToBoolean: (self: Guest, Index: number) -> boolean,
	ToLString: (self: Guest, Index: number) -> string,
}

-- from luauception/src/luau_entrypoint/LuauVM/init.luau:new
type LuauCeptionModule = { new: () -> Guest }

const function GetBytecode(Workload: Workload): string
	return assert(Workload.Bytecode, Workload.CompileError)
end

--// the host compiles the workload's source itself, natively under `--codegen`
const function Stock(): Load
	return function(Workload: Workload): Timed
		return Workload.Chunk()
	end
end

const function Own(Machine: OwnMachine): Load
	return function(Workload: Workload): Timed
		const Settings = Machine.NewSettings()

		Settings.VectorCtor = vector.create
		Settings.VectorSize = 3

		const Main = Machine.Load(GetBytecode(Workload), NewEnvironment(), Settings)

		return Main()
	end
end

--// configured for speed: no error handler, and imports resolved at load like the other machines
const function LoadFiu(Fiu: Fiu): Load
	return function(Workload: Workload): Timed
		const Settings = Fiu.luau_newsettings()
		const Environment = NewEnvironment()

		Settings["vectorCtor"] = vector.create
		Settings["vectorSize"] = 3
		Settings["errorHandling"] = false
		Settings["reuseClosures"] = true
		Settings["useImportConstants"] = true
		Settings["staticEnvironment"] = Environment

		const Main = Fiu.luau_load(GetBytecode(Workload), Environment, Settings)

		return Main()
	end
end

const function LoadFinu(Finu: Finu): Load
	return function(Workload: Workload): Timed
		const Prototype = Finu.deserialize(buffer.fromstring(GetBytecode(Workload)))
		const Main = Finu.translate(Prototype, NewEnvironment())

		return Main()
	end
end

--// with Ouro's own default environment, which its fast paths expect
const function LoadOuro(Ouro: Ouro): Load
	return function(Workload: Workload): Timed
		const Main, Message = Ouro.VM.loadBytecode(GetBytecode(Workload), OuroOptions)

		return assert(Main, Message)()
	end
end

--// the timed function stays on the guest stack at index 1; every call reads the result back out of the guest
const function LoadLuauCeption(LuauVM: LuauCeptionModule): Load
	return function(Workload: Workload): Timed
		const Machine = LuauVM.new()
		const State = Machine.State

		const function Check(Status: number)
			if Status ~= 0 then
				error(`guest error: {Machine:ToLString(-1)}`, 0)
			end
		end

		Machine:LOpenLibs()
		Machine:LSandbox()
		Machine:LSandboxThread()
		assert(Machine:Load(GetBytecode(Workload), "=Workload"), "the guest VM rejected the bytecode")
		Check(Machine.WASM.lua_pcall(State, 0, 1, 0))

		return function(Iterations: number): unknown
			Machine.WASM.lua_settop(State, 1)
			Machine.WASM.lua_pushvalue(State, 1)
			Machine.WASM.lua_pushnumber(State, Iterations)
			Check(Machine.WASM.lua_pcall(State, 1, 1, 0))

			const Kind = Machine:TypeName(Machine:Type(-1))

			if Kind == "number" then
				return Machine:ToNumber(-1)
			elseif Kind == "string" then
				return Machine:ToLString(-1)
			elseif Kind == "boolean" then
				return Machine:ToBoolean(-1)
			elseif Kind == "nil" then
				return nil
			end

			return error(`unverifiable result of type {Kind}`)
		end
	end
end

return {
	Stock = Stock,
	Own = Own,
	Fiu = LoadFiu,
	Finu = LoadFinu,
	Ouro = LoadOuro,
	LuauCeption = LoadLuauCeption,
}
