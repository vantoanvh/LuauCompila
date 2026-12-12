# LuauCompila

A Luau compiler and bytecode interpreters, written entirely in Luau.

- **Compiler**: a clean port of the upstream Luau [0.750](https://github.com/luau-lang/luau/releases/tag/0.750) parser and compiler, aiming for byte-for-byte identical output and matching errors.
- **VM**: a direct-threaded interpreter that decodes instructions into closures.
- **BakedVM**: a faster, generated variant with register operands baked into handlers.

Developed and tested using [lute](https://github.com/luau-lang/lute) 1.0.1.

## Usage

```luau
local LuauCompila = require("./Source")

local Bytecode = LuauCompila.Compile("return `hello {...}`", {
    optimizationLevel = 2,
})

local Main, Close = LuauCompila.VM.Load(Bytecode, {})
print(Main("world")) --> hello world
```

In Roblox, `Source` is the `LuauCompila` ModuleScript: `require(ReplicatedStorage.LuauCompila)`.

BakedVM works the same way as VM, and is required on its own:

```luau
local BakedVM = require("./Source/BakedVM")

local Main = BakedVM.Load(Bytecode, {})
print(Main("world")) --> hello world
```

### Compiler

`Compile(Source: string, Options?): buffer`

Produces version 14 bytecode and supports the same options as `luau-compile`. `userDefinedClasses` enables upstream's experimental classes and produces version 100.

| Option | Default |
|---|---|
| `optimizationLevel` | 1 |
| `debugLevel` | 1 |
| `typeInfoLevel` | 0 |
| `vectorLib`, `vectorCtor`, `vectorType` | nil |
| `userDefinedClasses` | false |

Supports `--!optimize` and `--!native`. Compilation errors match upstream's first error, formatted as `(line,column): Kind: message`.

### VM / BakedVM

Both interpreters share the same API:

- `Load(Bytecode, Env, Settings?)` — returns the main function and a `Close` function that stops running loops.
- `NewSettings()` — returns the vector constructor and size settings.

Supports bytecode versions 3-14 and 100. Closures are native Luau functions, so recursion, coroutines and `pcall` work naturally.

To run classes, add the library to `Env`: `Env.class = VM.ClassLibrary` (or `BakedVM.ClassLibrary`).

### Env

`Env` is the table of globals the loaded code runs against. `{}` gives it none, so `print` is nil. Pass any table:

```luau
local Main = VM.Load(Bytecode, {
    print = print,
    math = math,
    Extra = 5,
})
```

- Globals are read and written with normal indexing, so metatables work: `setmetatable({ Extra = 5 }, { __index = Defaults })`.
- Globals the code only reads are resolved once at `Load`, including `math.floor`. Set up `Env` before loading; later changes aren't seen.
- Assignments to globals always go to `Env`.

### Limitations

- No type checking or native code generation.
- Compiler flags are fixed to upstream's 0.750 CLI defaults.
- Source files must be smaller than 16 MB.
- No debugging hooks, breakpoints or coverage.
- Runtime errors and `debug` functions reference interpreter frames.
- Table iteration order and some floating-point constants may differ from upstream.
- Multiple exported functions and classes are emitted in declaration order.
- Classes differ from stock Luau: `type` and `typeof` give `"userdata"`, some error messages and `getmetatable` results differ, constructors can yield, and redeclaring a class does not update the metamethods of existing objects.

## Benchmarks

Measured on a Ryzen 9 8940HX using Luau 0.749

### Execution

Relative to stock Luau, across 221 workloads. Lower is better.

| Interpreter | Interpreted | Native | Wrong results / 223 |
|---|---:|---:|---:|
| **BakedVM** | **6.3x** | **8.5x** | 0 |
| **VM** | 7.7x | 10.0x | 0 |
| [Finu](https://github.com/SovereignSatellite/Fin) | 12.4x | 13.6x | 1 |
| [Ouro](https://github.com/kohltastrophe/ouro) | 29.0x | 19.2x | 1 |
| [Fiu](https://github.com/rce-incorporated/Fiu) | 43.8x | 28.4x | 0 |

### Compilation

Relative to LuauCompila, across 9 inputs. Lower is better.

| Compiler | Interpreted | Native | Identical output / 887 |
|---|---:|---:|---:|
| **LuauCompila** | **1.00x** | **1.00x** | 886 |
| Ouro | 1.7-1.8x | 2.2-2.3x | 884 |

Stock C++ `luau-compile` takes 0.17x and 0.31x the time on 7 inputs, respectively.

Results can vary by around 20% between runs.

[Full results](Benchmarks/RESULTS-ouro-fiu-finu.md) · [Methodology](Benchmarks/README.md)

## Layout

| Path | Contents |
|---|---|
| `Source/init.luau` | Entry point: `Compile` and `VM` |
| `Source/Ast` | Lexer and parser |
| `Source/Compiler` | Compiler |
| `Source/VM.luau` | Interpreter |
| `Source/BakedVM` | Generated interpreter |
| `Tests` | Compiler and interpreter tests |
| `Tools` | Comparison and generation tools |
| `Benchmarks` | Performance comparisons |
| `Reference` | Local upstream checkout |

## Testing

Run interpreter tests against stock Luau, Fiu, VM and BakedVM:

```sh
lute run Tests/VM/Run.luau
```

Class tests use the Luau 0.750 CLI, downloaded by the benchmark setup, instead of Fiu.

To compare the compiler against upstream, build Luau 0.750:

```sh
git clone --branch 0.750 https://github.com/luau-lang/luau Reference/luau
cmake -S Reference/luau -B Reference/build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build Reference/build --target Luau.Compile.CLI
```

Then run:

```sh
lute run Tools/Compare.luau
lute run Tools/Compare.luau --parse
lute run Tools/Compare.luau --classes
```

Other development tools:

```sh
lute run Tools/BuildCorpus.luau
lute run Tools/BakeVM.luau
```

BakedVM is generated. Don't edit it by hand.

## License

[MIT](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md)
