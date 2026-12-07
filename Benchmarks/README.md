# Benchmarks

Two benchmarks, both run by one command and written to `RESULTS.md`:

- **Compile speed**: this compiler, [Ouro](https://github.com/kohltastrophe/ouro) and
  [LuauCeption](https://github.com/RadiatedExodus/LuauCeption), each also checked byte for byte against upstream, with
  the native `luau-compile` for scale.
- **Execution speed**: `VM`, `BakedVM`, [Fiu](https://github.com/rce-incorporated/Fiu),
  [Finu](https://github.com/SovereignSatellite/Fin), Ouro and LuauCeption against the stock Luau VM, every result checked
  against stock.

## Prerequisites

- Node 22 or newer and Git.
- On Linux, `unzip`.
- Only for LuauCeption: [emscripten](https://emscripten.org) (`emcmake` and `emcc` on PATH), CMake, Ninja and
  [Spider](https://github.com/SovereignSatellite/Spider):

  ```text
  cargo install --git https://github.com/SovereignSatellite/Spider --rev a75f8a13dd12d63bf11fc2435e76117490660a80 spider-cli
  ```

  LuauCeption's README names Wasynth; its builder script calls `spider-cli`, which is what setup uses.

A rival that cannot be fetched or built is skipped, and the results say so.

## Running

```text
node Benchmarks/Run.mjs                    everything -> Benchmarks/RESULTS.md
node Benchmarks/Run.mjs --rivals ouro      ours against Ouro only -> Benchmarks/RESULTS-ouro.md
```

| option | meaning |
| --- | --- |
| `--rivals a,b` | any of `ouro`, `fiu`, `finu`, `luauception`; ours and stock always run |
| `--only compile` or `--only execute` | one of the two benchmarks |
| `--filter a,b` | workloads and compile inputs whose name contains one of these |
| `--rounds n` | default 5 |
| `--setup-only` | download and build, measure nothing |

Runs with `--only` or `--filter` write `.work/RESULTS.md`, so they never replace results. Measurements are serial: close
other programs, or the numbers are noise.

Setup downloads the official Luau releases and the pinned rival commits (`Setup.mjs`) into `Rivals/`, which is not
committed. The rivals keep their own licenses; Finu is AGPL-3.0 and none of its code belongs in this repository. Ouro's
VM workloads (MIT) are read from its downloaded repository at run time.

## Method

Everything under test runs in the official `luau` command line, which gives scripts no file system, network or process
access, in two modes: `-O2` (interpreted) and `-O2 --codegen` (native code for every module). Order alternates from
round to round, and times are medians. Aggregates are geometric means over what every measured subject passes; failures
and wrong results are counted and listed next to them.

### Execution

- One process per workload, VM, mode and round. The timed function runs once to warm up and to produce the result that
  is compared with stock's, then is sampled up to three times.
- All VMs except stock load the same bytecode, from upstream Luau 0.718 at `-O2 -g1`: it is LuauCeption's version and
  emits bytecode version 9, which Finu reads. Newer bytecode features are therefore not measured.
- `BakedVM`, Ouro and Finu use superinstructions; `VM` and Fiu do not.
- Fiu is configured for speed (no error handler, imports resolved at load). Ouro runs with its default environment, the
  other interpreters with one plain table of globals.
- LuauCeption is the C++ VM compiled to WebAssembly and then to Luau, so each call also crosses into the guest and reads
  the result back.

### Compile

- Optimization level 2, debug level 1.
- Ours and the upstream command line have every `Luau*` fast flag on; Ouro and LuauCeption ship with the engine's default
  flag values. Each rival is therefore timed twice, in two labelled columns:
  - *as shipped*: its own configuration, which does less or different work and rejects newer syntax;
  - *flags on*: the same job as ours, switched over through its public interface (`Driver/Compilers.luau`). This is not
    the configuration it is tuned for: Ouro then leaves its cached flag path and copies its flag table on every compile,
    which weighs most on tiny inputs.
- Output is compared on *flags on* only, with the official release of the version each targets: 0.749 for ours and Ouro,
  0.718 for LuauCeption. A source build of upstream can differ from the release binary on rare inputs.
- Inputs: the workload sources, the compiler snippets in `Tests/Corpus`, generated files of 1 to 500 KB, and real files
  from this repository, Ouro and Fiu. Batches keep only scripts that every measured compiler, in every configuration,
  accepts. A file that one rejects, for example for syntax newer than its version or behind a flag it ships off, is shown
  as failed and left out of every column's aggregate.
- The native compiler's times are its own parse and compile report over many repeats, at 10 ms resolution.

## Layout

| path | contents |
| --- | --- |
| `Run.mjs` | entry point |
| `Setup.mjs` | pins, downloads, LuauCeption build |
| `Execution.mjs`, `Compilation.mjs` | the two benchmarks |
| `Report.mjs` | `RESULTS.md` |
| `Driver/` | the Luau side, including one adapter per subject |
| `Workloads/` | execution workloads |
