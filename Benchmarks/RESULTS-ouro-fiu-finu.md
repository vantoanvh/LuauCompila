# Benchmark results

- Date: 2026-12-07
- Command: `node Benchmarks/Run.mjs --rivals ouro,fiu,finu`
- This repository: no commit, Source/ has uncommitted changes
- Machine: AMD Ryzen 9 8940HX with Radeon Graphics, 32 threads, 15 GiB, Windows_NT 10.0.26340 x64
- Host: official Luau 0.749 release; Node v26.13.1
- Rivals: ouro `2e4090d27b`, fiu `fa1983d39f`, finu `7ff8432c8f`

## Compile speed

Optimization level 2, debug level 1, 5 rounds, one process per compiler, mode and round. Times are medians in milliseconds per compile of the whole input.

Ours and the upstream command line have every `Luau*` fast flag on; the rivals ship with the engine's default flag values. Each rival is therefore timed twice. *As shipped* is its own configuration, which does less or different work and rejects newer syntax. *Flags on* does the same job as ours and is the one whose output is compared, but it is not the configuration the rival is tuned for: Ouro then leaves its cached flag path and copies its flag table on every compile.

### Output compared with upstream

Each compiler is compared with the upstream release it targets, so the rows of this table have different references.

| compiler | reference | scripts | identical | differs | error, upstream compiles | compiles, upstream rejects | both reject |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| ours | 0.749 | 887 | 886 | 1 | 0 | 0 | 0 |
| Ouro, flags on | 0.749 | 887 | 884 | 3 | 0 | 0 | 0 |

- ours, snippets: 1 differs.
- Ouro, flags on, workloads: 1 differs.
- Ouro, flags on, snippets: 1 differs.
- Ouro, flags on, ours/VM.luau: 1 differs.
- Ouro, as shipped, rejects: 30 of snippets, ours/Compiler.luau, ours/VM.luau.

### interpreted

| input | size | native luau-compile 0.749 | ours | Ouro, as shipped | Ouro, flags on |
| --- | ---: | ---: | ---: | ---: | ---: |
| workloads | 1307.6 KiB, 210 scripts | - | 530 | 714 | 678 |
| snippets | 54.0 KiB, 638 scripts | - | 44.20 | 102 | 109 |
| synthetic-1KB | 1.4 KiB | 0.0967 | 0.556 | 1.02 | 1.06 |
| synthetic-10KB | 10.6 KiB | 0.620 | 3.57 | 6.85 | 6.45 |
| synthetic-100KB | 100.4 KiB | 5.30 | 31.66 | 59.65 | 64.34 |
| synthetic-500KB | 500.4 KiB | 24.60 | 177 | 384 | 372 |
| ours/Compiler.luau | 133.3 KiB | 8.00 | 53.62 | **fail** | 76.50 |
| ours/VM.luau | 118.3 KiB | 6.00 | 35.04 | **fail** | 56.99 |
| ouro/Compiler.luau | 77.0 KiB | 5.60 | 35.17 | 48.24 | 48.62 |
| ouro/Parser.luau | 14.8 KiB | 0.928 | 5.44 | 9.44 | 9.31 |
| fiu/Source.lua | 44.0 KiB | 2.29 | 13.07 | 18.40 | 19.17 |
| load and first compile | - | - | 32.57 | 48.19 | 44.46 |
| **time relative to ours**, geomean of the 9 inputs all compile | - | 0.17x (7 files) | 1.00x | 1.74x | 1.76x |

Round-to-round spread: 20.9%.

### codegen

| input | size | native luau-compile 0.749 | ours | Ouro, as shipped | Ouro, flags on |
| --- | ---: | ---: | ---: | ---: | ---: |
| workloads | 1307.6 KiB, 210 scripts | - | 261 | 444 | 452 |
| snippets | 54.0 KiB, 638 scripts | - | 25.19 | 80.66 | 85.87 |
| synthetic-1KB | 1.4 KiB | 0.0967 | 0.332 | 0.792 | 0.831 |
| synthetic-10KB | 10.6 KiB | 0.620 | 1.86 | 4.50 | 4.56 |
| synthetic-100KB | 100.4 KiB | 5.30 | 15.98 | 39.25 | 42.46 |
| synthetic-500KB | 500.4 KiB | 24.60 | 88.52 | 245 | 254 |
| ours/Compiler.luau | 133.3 KiB | 8.00 | 26.10 | **fail** | 46.33 |
| ours/VM.luau | 118.3 KiB | 6.00 | 17.38 | **fail** | 39.65 |
| ouro/Compiler.luau | 77.0 KiB | 5.60 | 17.64 | 28.15 | 29.44 |
| ouro/Parser.luau | 14.8 KiB | 0.928 | 3.19 | 6.01 | 6.36 |
| fiu/Source.lua | 44.0 KiB | 2.29 | 7.21 | 11.03 | 11.92 |
| load and first compile | - | - | 125 | 197 | 199 |
| **time relative to ours**, geomean of the 9 inputs all compile | - | 0.31x (7 files) | 1.00x | 2.15x | 2.26x |

Round-to-round spread: 17.7%.

Scripts left out of batch timing because some compiler rejects them: snippets 30.

## Execution speed

5 rounds, one process per workload, VM, mode and round. Every VM except stock runs the same bytecode, from upstream Luau 0.718 at -O2 -g1; stock compiles the source itself with 0.749.

Superinstructions (several instructions fused into one handler) are used by BakedVM, Finu, Ouro and not by VM, Fiu.

### Correctness

| VM | mode | pass | wrong result | error | crash | timeout | workloads |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| stock | interpreted | 223 | 0 | 0 | 0 | 0 | 223 |
| stock | codegen | 223 | 0 | 0 | 0 | 0 | 223 |
| VM | interpreted | 223 | 0 | 0 | 0 | 0 | 223 |
| VM | codegen | 223 | 0 | 0 | 0 | 0 | 223 |
| BakedVM | interpreted | 223 | 0 | 0 | 0 | 0 | 223 |
| BakedVM | codegen | 223 | 0 | 0 | 0 | 0 | 223 |
| Fiu | interpreted | 223 | 0 | 0 | 0 | 0 | 223 |
| Fiu | codegen | 223 | 0 | 0 | 0 | 0 | 223 |
| Finu | interpreted | 222 | 1 | 0 | 0 | 0 | 223 |
| Finu | codegen | 222 | 1 | 0 | 0 | 0 | 223 |
| Ouro | interpreted | 222 | 1 | 0 | 0 | 0 | 223 |
| Ouro | codegen | 222 | 1 | 0 | 0 | 0 | 223 |

- Finu, 1x wrong result: expected 0, got -1 (coroutines/yield-in-iterator-function)
- Ouro, 1x wrong result: expected 1520886.0639581205, got 1526727.834167843 (arithmetic/math-random-seeded)

### Speed

Geometric mean over the 221 workloads that every VM passes in both modes. Slowdown is time divided by the stock VM's time; lower is better.

| VM | interpreted, vs stock interpreted | codegen, vs stock codegen | codegen, vs stock interpreted | own gain from codegen |
| --- | ---: | ---: | ---: | ---: |
| stock | 1.00x | 1.00x | 0.58x | 1.73x |
| VM | 7.70x | 9.97x | 5.77x | 1.34x |
| BakedVM | 6.34x | 8.52x | 4.93x | 1.29x |
| Fiu | 43.77x | 28.39x | 16.43x | 2.66x |
| Finu | 12.35x | 13.58x | 7.86x | 1.57x |
| Ouro | 28.97x | 19.15x | 11.08x | 2.62x |

Slowdown against the stock VM per category, interpreted:

| category | workloads | stock | VM | BakedVM | Fiu | Finu | Ouro |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| calls | 22 | 1.00x | 8.88x | 7.27x | 41.24x | 14.38x | 26.31x |
| tables | 29 | 1.00x | 6.49x | 5.48x | 30.32x | 9.63x | 21.97x |
| loops | 27 | 1.00x | 9.67x | 7.81x | 75.71x | 16.83x | 39.89x |
| strings | 23 | 1.00x | 4.01x | 3.26x | 18.61x | 5.38x | 13.28x |
| arithmetic | 21 | 1.00x | 12.38x | 9.35x | 89.72x | 16.05x | 46.66x |
| closures | 18 | 1.00x | 11.47x | 9.34x | 68.10x | 22.73x | 36.91x |
| metatables | 18 | 1.00x | 5.88x | 4.93x | 33.16x | 12.02x | 27.00x |
| coroutines | 16 | 1.00x | 4.89x | 4.53x | 25.15x | 9.67x | 44.17x |
| realworld | 34 | 1.00x | 8.62x | 7.33x | 51.72x | 12.77x | 30.76x |
| ouro | 13 | 1.00x | 8.88x | 6.74x | 51.05x | 13.82x | 24.00x |

Slowdown against the stock VM per category, codegen:

| category | workloads | stock | VM | BakedVM | Fiu | Finu | Ouro |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| calls | 22 | 1.00x | 9.87x | 8.17x | 32.67x | 14.96x | 16.05x |
| tables | 29 | 1.00x | 7.95x | 7.14x | 16.27x | 9.45x | 12.79x |
| loops | 27 | 1.00x | 16.62x | 13.98x | 51.55x | 23.21x | 30.75x |
| strings | 23 | 1.00x | 4.16x | 3.35x | 9.28x | 4.69x | 7.73x |
| arithmetic | 21 | 1.00x | 28.99x | 22.92x | 72.64x | 28.42x | 49.01x |
| closures | 18 | 1.00x | 12.13x | 10.48x | 46.32x | 22.06x | 20.26x |
| metatables | 18 | 1.00x | 5.25x | 4.61x | 19.82x | 10.16x | 15.56x |
| coroutines | 16 | 1.00x | 4.51x | 4.22x | 13.74x | 8.12x | 32.15x |
| realworld | 34 | 1.00x | 13.59x | 12.13x | 38.40x | 16.43x | 21.07x |
| ouro | 13 | 1.00x | 10.64x | 8.50x | 32.87x | 14.78x | 13.08x |

Round-to-round spread: 14.2%.

<details><summary>Milliseconds per workload, interpreted</summary>

| workload | stock | VM | BakedVM | Fiu | Finu | Ouro |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| calls/fib | 0.389 | 4.41 | 3.58 | 31.48 | 11.85 | 13.91 |
| calls/ackermann | 0.285 | 6.19 | 4.53 | 33.93 | 10.36 | 23.10 |
| calls/tak | 0.249 | 4.64 | 3.55 | 24.12 | 9.56 | 15.56 |
| calls/tail-position-deep | 0.399 | 9.18 | 6.64 | 49.27 | 14.16 | 25.84 |
| calls/tail-position-mutual | 0.235 | 5.30 | 3.72 | 25.37 | 8.59 | 16.09 |
| calls/non-tail-depth | 0.475 | 5.00 | 3.89 | 44.29 | 12.56 | 19.98 |
| calls/vararg-forward | 0.800 | 21.77 | 16.75 | 79.44 | 34.55 | 75.53 |
| calls/vararg-select-loop | 0.128 | 5.83 | 3.57 | 22.49 | 3.44 | 6.63 |
| calls/vararg-pack-unpack | 0.701 | 7.71 | 6.70 | 34.72 | 12.47 | 28.06 |
| calls/many-args | 0.380 | 2.87 | 2.29 | 20.66 | 4.14 | 8.10 |
| calls/multiple-returns | 0.486 | 7.96 | 6.52 | 32.56 | 11.12 | 24.01 |
| calls/pcall-success | 0.773 | 6.71 | 5.86 | 38.34 | 21.84 | 43.82 |
| calls/pcall-error | 21.16 | 24.87 | 24.68 | 40.99 | 31.22 | 28.57 |
| calls/pcall-error-number | 8.98 | 11.05 | 10.91 | 22.44 | 14.16 | 12.84 |
| calls/pcall-nested-xpcall | 7.19 | 9.13 | 9.63 | 18.97 | 13.38 | 27.24 |
| calls/runtime-error-pcall | 12.36 | 13.91 | 14.12 | 20.02 | 15.81 | 32.31 |
| calls/method-chain | 0.651 | 6.26 | 5.06 | 37.11 | 13.09 | 20.92 |
| calls/higher-order | 0.298 | 2.95 | 2.61 | 20.16 | 6.02 | 11.68 |
| calls/function-table-dispatch | 0.184 | 3.47 | 2.75 | 24.12 | 8.70 | 12.45 |
| calls/recursive-closure-upvalue | 0.291 | 2.83 | 2.35 | 24.44 | 6.29 | 11.66 |
| calls/builtin-via-register | 0.343 | 3.92 | 3.11 | 29.85 | 3.37 | 10.75 |
| calls/string-method-calls | 1.52 | 7.29 | 5.45 | 37.92 | 9.41 | 32.91 |
| tables/array-grow | 1.18 | 7.77 | 6.18 | 48.74 | 12.83 | 24.82 |
| tables/array-preallocated | 1.22 | 8.96 | 7.13 | 51.68 | 13.90 | 31.88 |
| tables/array-append-length | 1.52 | 7.62 | 5.79 | 47.58 | 10.36 | 34.55 |
| tables/field-access | 0.809 | 10.27 | 7.91 | 44.92 | 15.41 | 32.65 |
| tables/nested-field-chain | 1.02 | 11.98 | 10.05 | 46.95 | 16.73 | 35.35 |
| tables/hash-string-keys | 1.12 | 9.01 | 7.00 | 49.86 | 13.19 | 36.25 |
| tables/hash-integer-sparse | 3.64 | 9.16 | 8.21 | 48.16 | 13.04 | 24.27 |
| tables/hash-float-bool-keys | 2.98 | 9.39 | 8.07 | 50.32 | 13.48 | 31.73 |
| tables/object-keys | 1.19 | 8.58 | 7.43 | 49.90 | 13.25 | 36.17 |
| tables/constructor-array | 1.33 | 9.70 | 8.02 | 52.34 | 13.78 | 29.15 |
| tables/constructor-record | 1.02 | 8.67 | 7.09 | 43.68 | 11.33 | 22.30 |
| tables/constructor-constant-template | 1.06 | 8.14 | 6.48 | 46.12 | 11.49 | 22.90 |
| tables/constructor-nested | 2.18 | 11.18 | 10.74 | 49.55 | 13.51 | 27.31 |
| tables/setlist-large | 2.71 | 18.61 | 17.84 | 52.61 | 25.40 | 48.30 |
| tables/setlist-vararg | 1.04 | 10.02 | 7.93 | 48.83 | 17.52 | 35.16 |
| tables/constant-index | 0.694 | 10.43 | 7.67 | 45.47 | 15.19 | 34.30 |
| tables/grid-2d | 0.952 | 10.89 | 10.05 | 49.78 | 14.95 | 33.06 |
| tables/library-insert-remove | 28.92 | 30.91 | 30.67 | 43.54 | 31.38 | 47.99 |
| tables/library-misc | 4.23 | 16.12 | 13.52 | 46.42 | 19.59 | 66.22 |
| tables/sort-numbers | 19.67 | 22.12 | 30.33 | 34.26 | 31.88 | 45.42 |
| tables/sort-comparator | 1.16 | 8.21 | 6.74 | 47.93 | 24.44 | 71.54 |
| tables/set-membership-delete | 0.709 | 7.06 | 5.66 | 49.04 | 10.79 | 28.45 |
| tables/raw-operations | 0.758 | 7.21 | 5.46 | 52.85 | 13.71 | 38.17 |
| tables/length-operator | 0.816 | 8.67 | 7.04 | 50.99 | 13.44 | 33.24 |
| tables/globals | 1.02 | 9.54 | 8.49 | 51.10 | 14.56 | 34.08 |
| tables/stack-and-queue | 2.33 | 8.84 | 6.95 | 52.40 | 13.19 | 33.37 |
| tables/array-of-structs | 1.32 | 11.59 | 9.80 | 48.70 | 16.52 | 33.06 |
| tables/clone-and-freeze-check | 1.74 | 9.07 | 7.34 | 48.53 | 14.73 | 52.30 |
| tables/constant-pool-loadkx | 0.191 | 2.79 | 2.19 | 13.99 | 4.03 | 8.68 |
| loops/numeric-for-sum | 0.498 | 7.01 | 5.16 | 53.70 | 12.75 | 16.77 |
| loops/numeric-for-nested | 0.231 | 3.75 | 2.82 | 25.71 | 5.62 | 10.79 |
| loops/numeric-for-step | 0.531 | 6.45 | 5.15 | 58.10 | 11.29 | 23.92 |
| loops/numeric-for-empty-and-single | 0.619 | 6.66 | 5.35 | 38.99 | 11.05 | 17.09 |
| loops/while-counter | 0.635 | 5.74 | 4.92 | 45.21 | 9.16 | 20.83 |
| loops/repeat-until | 0.703 | 5.72 | 4.83 | 45.22 | 9.10 | 19.66 |
| loops/break-continue | 0.693 | 6.20 | 5.00 | 57.70 | 9.80 | 27.43 |
| loops/ipairs-array | 0.509 | 5.97 | 4.47 | 50.92 | 12.83 | 22.01 |
| loops/pairs-array | 0.536 | 5.97 | 4.37 | 48.11 | 11.81 | 29.91 |
| loops/pairs-hash | 0.388 | 5.10 | 3.82 | 41.08 | 9.51 | 23.45 |
| loops/pairs-mixed-table | 0.329 | 4.87 | 3.14 | 41.47 | 6.81 | 21.92 |
| loops/bare-table-iteration | 0.129 | 1.48 | 1.07 | 26.32 | 3.03 | 7.25 |
| loops/next-explicit | 1.15 | 8.81 | 6.95 | 52.49 | 20.21 | 53.06 |
| loops/pairs-delete-during | 2.19 | 9.24 | 7.80 | 49.37 | 14.50 | 34.86 |
| loops/custom-iterator-closure | 0.840 | 6.91 | 5.98 | 43.00 | 18.68 | 37.98 |
| loops/stateless-iterator | 0.845 | 6.31 | 5.06 | 48.38 | 21.19 | 46.27 |
| loops/compare-register-forms | 0.812 | 6.77 | 5.30 | 42.34 | 10.20 | 21.55 |
| loops/compare-as-value | 0.880 | 7.34 | 6.27 | 44.12 | 12.78 | 26.92 |
| loops/compare-constant-forms | 0.799 | 5.92 | 5.08 | 42.90 | 9.04 | 23.05 |
| loops/compare-nil-bool-string | 0.678 | 5.31 | 4.39 | 49.46 | 8.19 | 30.08 |
| loops/compare-strings | 0.858 | 6.72 | 5.41 | 41.56 | 10.21 | 25.68 |
| loops/logic-and-or-not | 0.495 | 6.56 | 5.61 | 50.18 | 10.21 | 29.09 |
| loops/logic-register-operands | 0.365 | 4.59 | 4.04 | 35.06 | 7.39 | 21.26 |
| loops/if-elseif-ladder | 0.461 | 3.67 | 3.24 | 47.32 | 6.10 | 27.88 |
| loops/prime-sieve-trial | 1.04 | 7.58 | 6.56 | 63.79 | 11.44 | 31.64 |
| loops/nested-loop-with-labels-exit | 0.592 | 8.74 | 8.34 | 63.30 | 13.10 | 32.81 |
| loops/long-jump-offsets | 0.267 | 2.12 | 1.70 | 19.16 | 3.13 | 5.78 |
| strings/concat-operator | 6.81 | 14.07 | 13.97 | 53.64 | 24.10 | 37.65 |
| strings/concat-accumulate | 29.59 | 40.42 | 67.50 | 50.18 | 38.14 | 50.96 |
| strings/interpolation | 5.21 | 12.17 | 9.31 | 50.31 | 15.87 | 42.07 |
| strings/format | 9.84 | 19.18 | 18.27 | 39.79 | 19.89 | 36.63 |
| strings/byte-scan | 0.315 | 5.39 | 3.51 | 40.55 | 6.42 | 11.97 |
| strings/sub-scan | 0.712 | 6.66 | 4.60 | 48.90 | 6.78 | 19.12 |
| strings/char-build | 1.03 | 5.36 | 3.87 | 39.50 | 7.74 | 19.21 |
| strings/find-plain | 1.82 | 9.66 | 7.81 | 47.34 | 18.60 | 45.51 |
| strings/find-pattern | 16.49 | 21.55 | 20.44 | 45.42 | 28.10 | 49.36 |
| strings/match-captures | 6.43 | 14.51 | 11.40 | 47.14 | 18.12 | 43.88 |
| strings/gmatch-words | 4.73 | 8.63 | 7.61 | 43.48 | 15.84 | 33.83 |
| strings/gsub | 3.79 | 7.99 | 6.91 | 41.63 | 14.61 | 34.73 |
| strings/rep-reverse-case | 2.02 | 8.45 | 6.78 | 45.44 | 12.50 | 39.84 |
| strings/length-and-equality | 0.767 | 6.70 | 5.29 | 43.88 | 10.10 | 24.54 |
| strings/tostring-tonumber | 1.96 | 6.90 | 4.83 | 46.81 | 7.16 | 26.48 |
| strings/split-join | 1.89 | 9.24 | 7.06 | 49.55 | 12.30 | 33.30 |
| strings/method-syntax | 2.45 | 10.17 | 7.64 | 45.86 | 12.82 | 42.79 |
| strings/buffer-readwrite | 0.429 | 5.91 | 4.20 | 40.24 | 5.31 | 18.23 |
| strings/buffer-string-conversion | 1.09 | 6.80 | 5.65 | 40.14 | 9.07 | 33.05 |
| strings/utf8-operations | 1.90 | 11.01 | 7.24 | 48.85 | 18.52 | 58.79 |
| strings/pack-unpack | 4.33 | 11.92 | 9.14 | 48.78 | 19.62 | 46.65 |
| strings/caesar-cipher | 0.879 | 7.35 | 5.53 | 44.93 | 8.17 | 19.18 |
| strings/intern-heavy-keys | 2.08 | 8.17 | 6.51 | 45.80 | 11.98 | 31.59 |
| arithmetic/add-sub-mul-registers | 0.933 | 7.49 | 5.66 | 54.18 | 11.82 | 25.56 |
| arithmetic/constant-operand-forms | 0.528 | 7.42 | 5.85 | 51.49 | 11.05 | 28.47 |
| arithmetic/float-division | 0.394 | 6.42 | 5.02 | 50.00 | 10.24 | 28.99 |
| arithmetic/modulo | 0.723 | 7.83 | 6.36 | 53.44 | 11.95 | 27.44 |
| arithmetic/floor-division | 0.673 | 7.41 | 6.12 | 66.74 | 10.93 | 36.35 |
| arithmetic/division-by-zero-special-values | 0.478 | 5.67 | 4.64 | 58.15 | 9.40 | 33.21 |
| arithmetic/pow | 1.10 | 7.71 | 6.93 | 45.96 | 10.95 | 29.66 |
| arithmetic/unary-minus-and-not | 0.385 | 5.51 | 4.33 | 47.18 | 8.66 | 31.03 |
| arithmetic/compound-assignment | 0.981 | 6.31 | 5.42 | 48.45 | 9.52 | 24.47 |
| arithmetic/int-float-mixed | 0.507 | 7.16 | 5.42 | 52.72 | 11.84 | 19.76 |
| arithmetic/bit32-basic | 0.544 | 9.77 | 6.60 | 66.59 | 8.49 | 22.85 |
| arithmetic/bit32-advanced | 0.623 | 10.23 | 6.13 | 69.14 | 10.29 | 36.32 |
| arithmetic/bit-hash-mixing | 0.562 | 7.47 | 4.53 | 49.25 | 6.14 | 15.75 |
| arithmetic/math-fastcalls | 0.474 | 9.08 | 5.12 | 62.57 | 8.04 | 24.26 |
| arithmetic/math-library-misc | 0.801 | 8.52 | 6.19 | 59.44 | 9.62 | 34.35 |
| arithmetic/math-aliased-calls | 0.365 | 7.27 | 5.69 | 51.43 | 6.66 | 18.42 |
| arithmetic/math-random-seeded | 1.44 | 8.85 | 6.74 | 50.13 | 16.42 | **wrong result** |
| arithmetic/gcd-and-digits | 0.712 | 6.36 | 5.57 | 46.69 | 9.85 | 26.71 |
| arithmetic/vector-operators | 0.701 | 5.90 | 4.75 | 48.40 | 9.52 | 40.25 |
| arithmetic/vector-library | 0.601 | 9.32 | 7.09 | 54.23 | 9.70 | 34.47 |
| arithmetic/vector-fields-and-compare | 0.597 | 8.18 | 6.32 | 48.89 | 12.37 | 29.43 |
| arithmetic/vector-rotation-integration | 0.435 | 6.44 | 4.58 | 48.49 | 7.45 | 32.33 |
| closures/upvalue-read | 0.212 | 2.86 | 2.14 | 18.86 | 4.48 | 7.42 |
| closures/upvalue-write-counter | 0.249 | 3.18 | 2.86 | 16.42 | 5.46 | 8.75 |
| closures/shared-upvalues | 0.367 | 4.63 | 3.65 | 30.54 | 11.82 | 16.27 |
| closures/create-in-loop | 0.350 | 3.59 | 2.61 | 19.03 | 5.78 | 10.33 |
| closures/create-and-collect | 0.912 | 7.12 | 5.55 | 39.63 | 16.65 | 25.60 |
| closures/dupclosure-no-captures | 0.142 | 1.80 | 1.53 | 12.86 | 2.21 | 6.45 |
| closures/currying | 0.558 | 7.21 | 5.61 | 37.98 | 17.00 | 23.45 |
| closures/compose-pipeline | 0.411 | 5.51 | 4.37 | 37.55 | 14.28 | 19.37 |
| closures/memoize | 0.368 | 4.67 | 3.79 | 37.45 | 11.03 | 19.15 |
| closures/memoized-fibonacci | 0.870 | 7.79 | 6.57 | 50.23 | 17.19 | 25.13 |
| closures/nested-upvalue-chain | 0.754 | 8.55 | 6.46 | 42.48 | 14.62 | 23.30 |
| closures/counter-factory | 0.564 | 6.57 | 5.40 | 32.63 | 14.56 | 20.55 |
| closures/iterator-factory | 0.517 | 6.25 | 5.27 | 41.77 | 13.13 | 25.28 |
| closures/event-callbacks | 0.415 | 5.00 | 4.28 | 34.42 | 11.29 | 18.17 |
| closures/closure-based-objects | 1.01 | 8.55 | 8.24 | 37.95 | 19.07 | 26.33 |
| closures/capture-in-while-and-break | 1.24 | 9.72 | 8.13 | 70.69 | 20.42 | 35.52 |
| closures/vararg-closures | 0.603 | 10.22 | 7.67 | 42.97 | 11.69 | 22.00 |
| closures/state-machine | 0.514 | 6.48 | 5.53 | 40.36 | 14.87 | 20.83 |
| metatables/index-table | 1.08 | 7.81 | 6.16 | 40.59 | 12.87 | 25.07 |
| metatables/index-chain-deep | 2.16 | 8.53 | 7.21 | 39.53 | 11.71 | 28.99 |
| metatables/index-function | 0.728 | 5.41 | 4.00 | 36.65 | 17.02 | 41.18 |
| metatables/newindex-function | 1.20 | 7.39 | 6.20 | 44.84 | 11.51 | 24.54 |
| metatables/newindex-table-redirect | 1.54 | 7.69 | 5.75 | 38.31 | 11.64 | 28.19 |
| metatables/call-metamethod | 0.681 | 6.04 | 4.95 | 44.38 | 18.03 | 53.67 |
| metatables/arithmetic-metamethods | 0.880 | 6.27 | 5.83 | 37.40 | 12.63 | 30.88 |
| metatables/comparison-metamethods | 0.966 | 7.16 | 5.99 | 46.10 | 20.79 | 51.15 |
| metatables/concat-len-tostring | 0.544 | 3.91 | 3.11 | 42.61 | 9.15 | 24.12 |
| metatables/oop-class-methods | 0.599 | 5.76 | 4.31 | 40.56 | 11.74 | 20.96 |
| metatables/oop-inheritance-super | 0.958 | 6.58 | 5.98 | 43.85 | 14.59 | 28.13 |
| metatables/object-allocation | 0.736 | 6.23 | 5.45 | 40.60 | 11.93 | 21.01 |
| metatables/proxy-logging | 0.873 | 6.53 | 5.38 | 39.07 | 19.63 | 43.27 |
| metatables/read-only-proxy-errors | 7.97 | 10.12 | 10.20 | 19.70 | 13.65 | 32.29 |
| metatables/iter-metamethod | 0.429 | 4.19 | 3.60 | 31.92 | 12.11 | 24.43 |
| metatables/getmetatable-setmetatable | 13.81 | 16.99 | 16.06 | 35.54 | 17.49 | 39.46 |
| metatables/default-values-and-inheritance-function | 0.869 | 4.94 | 4.29 | 30.60 | 11.13 | 28.20 |
| metatables/stack-class | 0.779 | 6.86 | 5.30 | 42.87 | 16.60 | 33.84 |
| coroutines/generator-wrap | 1.24 | 6.64 | 5.58 | 44.21 | 12.25 | 55.75 |
| coroutines/resume-yield-values | 1.20 | 6.76 | 5.94 | 40.24 | 14.94 | 60.84 |
| coroutines/multiple-values-through-yield | 1.22 | 11.33 | 11.10 | 50.37 | 21.43 | 63.16 |
| coroutines/producer-consumer | 0.947 | 6.57 | 5.29 | 50.08 | 13.32 | 60.93 |
| coroutines/short-lived-creation | 1.64 | 7.20 | 8.06 | 33.25 | 19.66 | 147 |
| coroutines/wrap-per-iteration | 1.85 | 6.81 | 8.22 | 37.92 | 18.20 | 136 |
| coroutines/for-in-wrap-iterator | 1.32 | 5.92 | 5.46 | 39.32 | 14.86 | 65.08 |
| coroutines/yield-across-pcall | 4.71 | 10.12 | 10.27 | 38.90 | 21.20 | 58.92 |
| coroutines/status-queries | 1.33 | 7.26 | 5.88 | 42.38 | 14.15 | 84.12 |
| coroutines/recursive-tree-generator | 0.926 | 6.42 | 5.40 | 42.73 | 16.16 | 40.67 |
| coroutines/round-robin-scheduler | 1.84 | 11.18 | 9.73 | 67.65 | 19.26 | 101 |
| coroutines/error-in-coroutine | 7.90 | 11.15 | 11.15 | 22.49 | 13.41 | 76.29 |
| coroutines/yield-from-deep-calls | 0.779 | 8.00 | 7.52 | 37.14 | 12.62 | 47.29 |
| coroutines/close-and-wrap-cleanup | 2.90 | 8.48 | 10.46 | 40.31 | 15.70 | 142 |
| coroutines/fibonacci-generator | 1.14 | 6.78 | 5.56 | 41.73 | 11.80 | 50.13 |
| coroutines/pipeline-stages | 1.19 | 7.16 | 5.20 | 30.61 | 12.82 | 41.82 |
| coroutines/yield-in-iterator-function | 0.951 | 7.19 | 5.77 | 36.69 | **wrong result** | 51.08 |
| realworld/nbody | 0.667 | 9.20 | 9.38 | 45.38 | 12.63 | 27.77 |
| realworld/spectral-norm | 0.252 | 3.25 | 2.90 | 23.87 | 5.01 | 11.71 |
| realworld/fannkuch | 0.899 | 9.41 | 8.93 | 56.03 | 14.19 | 38.39 |
| realworld/mandelbrot | 0.589 | 7.44 | 6.50 | 43.40 | 9.89 | 19.15 |
| realworld/sieve | 0.657 | 5.53 | 4.75 | 32.82 | 9.64 | 19.95 |
| realworld/matrix-multiply | 0.706 | 7.75 | 7.39 | 42.48 | 10.88 | 30.19 |
| realworld/binary-trees | 1.07 | 10.25 | 8.22 | 67.37 | 23.18 | 35.67 |
| realworld/heap-sort | 1.21 | 8.33 | 6.68 | 48.45 | 13.39 | 30.53 |
| realworld/quick-sort | 1.35 | 8.78 | 6.95 | 52.72 | 14.10 | 30.61 |
| realworld/merge-sort | 0.991 | 8.06 | 6.28 | 46.35 | 13.56 | 30.56 |
| realworld/insertion-and-shell-sort | 1.38 | 9.57 | 8.62 | 53.14 | 14.95 | 36.07 |
| realworld/json-roundtrip | 0.990 | 6.38 | 5.45 | 39.90 | 11.07 | 25.15 |
| realworld/csv-parser | 1.13 | 6.96 | 5.72 | 48.93 | 7.87 | 23.62 |
| realworld/expression-evaluator | 1.37 | 7.64 | 6.04 | 45.80 | 12.49 | 36.98 |
| realworld/base64 | 0.854 | 7.46 | 6.18 | 45.74 | 7.58 | 23.97 |
| realworld/crc32 | 0.413 | 5.79 | 3.81 | 43.43 | 5.59 | 13.45 |
| realworld/lru-cache | 0.552 | 4.44 | 3.94 | 22.80 | 6.98 | 14.48 |
| realworld/astar-grid | 1.16 | 8.01 | 7.46 | 43.13 | 13.26 | 29.26 |
| realworld/game-of-life | 0.552 | 6.07 | 6.07 | 39.44 | 8.99 | 20.13 |
| realworld/bfs-maze | 1.56 | 7.17 | 6.95 | 40.75 | 10.63 | 23.47 |
| realworld/lcs-dynamic-programming | 0.962 | 8.79 | 8.23 | 46.97 | 11.93 | 35.53 |
| realworld/lcs-memoized-recursion | 1.24 | 8.49 | 6.67 | 40.24 | 13.27 | 28.32 |
| realworld/knapsack | 0.968 | 8.45 | 8.17 | 49.78 | 13.16 | 25.32 |
| realworld/levenshtein | 0.502 | 7.10 | 5.48 | 42.03 | 8.47 | 20.37 |
| realworld/word-frequency | 3.37 | 8.96 | 8.17 | 40.93 | 16.70 | 43.45 |
| realworld/bank-simulation | 3.88 | 8.48 | 8.40 | 33.62 | 14.13 | 23.74 |
| realworld/n-queens | 0.400 | 4.64 | 3.84 | 25.16 | 8.04 | 15.53 |
| realworld/n-queens-bitmask | 0.624 | 10.62 | 6.58 | 81.04 | 10.94 | 30.06 |
| realworld/permutations | 0.529 | 6.48 | 5.72 | 40.57 | 12.45 | 25.38 |
| realworld/tower-of-hanoi | 0.470 | 4.58 | 3.97 | 31.09 | 9.00 | 20.81 |
| realworld/brainfuck-interpreter | 0.711 | 5.76 | 4.66 | 48.76 | 8.81 | 31.60 |
| realworld/stack-vm-interpreter | 0.593 | 5.99 | 5.02 | 50.36 | 8.91 | 33.41 |
| realworld/hash-table-open-addressing | 1.03 | 15.36 | 10.19 | 66.60 | 14.02 | 43.74 |
| realworld/raytrace-spheres | 0.306 | 3.80 | 3.32 | 33.89 | 4.96 | 15.80 |
| ouro/vm-suite | 0.552 | 5.56 | 4.57 | 38.38 | 11.08 | 17.52 |
| ouro/arith-100k | 0.902 | 11.02 | 8.32 | 89.82 | 18.08 | 24.50 |
| ouro/fib-24 | 2.69 | 30.77 | 25.60 | 217 | 78.99 | 94.14 |
| ouro/closures-20k | 0.897 | 8.41 | 7.24 | 30.58 | 14.17 | 21.26 |
| ouro/tables-meta-5k | 0.711 | 4.94 | 3.83 | 32.75 | 9.57 | 18.39 |
| ouro/imports-20k | 0.563 | 7.95 | 4.32 | 68.17 | 7.79 | 17.69 |
| ouro/globals-20k | 0.188 | 1.84 | 1.59 | 10.14 | 3.03 | 6.22 |
| ouro/pcall-2k | 1.35 | 2.02 | 1.92 | 6.08 | 3.51 | 5.08 |
| ouro/forin-gen-20k | 0.120 | 1.53 | 1.11 | 12.87 | 3.04 | 5.51 |
| ouro/quicksort-2k | 0.738 | 5.33 | 4.50 | 28.82 | 8.73 | 18.08 |
| ouro/string-ops-10k | 1.61 | 6.26 | 4.16 | 38.34 | 7.44 | 14.47 |
| ouro/varargs-10k | 0.553 | 22.33 | 12.67 | 88.65 | 17.59 | 30.60 |
| ouro/table-dict-20k | 1.47 | 11.35 | 8.81 | 56.74 | 15.34 | 31.67 |

</details>

<details><summary>Milliseconds per workload, codegen</summary>

| workload | stock | VM | BakedVM | Fiu | Finu | Ouro |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| calls/fib | 0.233 | 2.65 | 2.30 | 20.44 | 7.79 | 4.19 |
| calls/ackermann | 0.175 | 4.67 | 3.18 | 19.98 | 7.12 | 9.24 |
| calls/tak | 0.151 | 3.38 | 2.55 | 16.96 | 6.68 | 5.74 |
| calls/tail-position-deep | 0.227 | 6.68 | 4.57 | 29.10 | 9.77 | 9.49 |
| calls/tail-position-mutual | 0.263 | 3.48 | 2.29 | 15.57 | 6.13 | 6.09 |
| calls/non-tail-depth | 0.394 | 2.90 | 2.42 | 29.03 | 8.61 | 6.36 |
| calls/vararg-forward | 0.899 | 16.57 | 12.87 | 45.47 | 24.92 | 36.44 |
| calls/vararg-select-loop | 0.0839 | 4.69 | 2.86 | 8.78 | 2.15 | 2.03 |
| calls/vararg-pack-unpack | 0.635 | 6.08 | 5.20 | 15.62 | 8.43 | 12.60 |
| calls/many-args | 0.0163 | 1.89 | 1.82 | 4.11 | 2.26 | 2.19 |
| calls/multiple-returns | 0.239 | 6.02 | 5.09 | 13.99 | 6.76 | 8.40 |
| calls/pcall-success | 0.600 | 5.13 | 4.45 | 24.40 | 17.71 | 26.88 |
| calls/pcall-error | 20.93 | 24.33 | 24.49 | 34.29 | 29.54 | 17.27 |
| calls/pcall-error-number | 9.32 | 11.18 | 10.76 | 17.15 | 13.00 | 7.20 |
| calls/pcall-nested-xpcall | 7.35 | 8.94 | 9.18 | 14.81 | 12.36 | 21.71 |
| calls/runtime-error-pcall | 12.68 | 13.96 | 13.92 | 17.64 | 15.45 | 28.58 |
| calls/method-chain | 0.493 | 4.37 | 3.46 | 23.62 | 9.08 | 8.14 |
| calls/higher-order | 0.209 | 2.08 | 2.02 | 8.65 | 3.66 | 3.95 |
| calls/function-table-dispatch | 0.160 | 2.38 | 2.02 | 13.45 | 6.10 | 4.21 |
| calls/recursive-closure-upvalue | 0.158 | 1.97 | 1.64 | 10.28 | 4.01 | 3.66 |
| calls/builtin-via-register | 0.218 | 2.96 | 2.45 | 10.11 | 2.10 | 3.62 |
| calls/string-method-calls | 1.49 | 5.63 | 4.11 | 14.53 | 6.02 | 15.79 |
| tables/array-grow | 0.852 | 5.15 | 4.24 | 12.01 | 6.65 | 7.32 |
| tables/array-preallocated | 0.860 | 6.21 | 5.62 | 12.30 | 7.30 | 8.75 |
| tables/array-append-length | 1.22 | 5.65 | 4.14 | 14.82 | 6.03 | 17.21 |
| tables/field-access | 0.239 | 7.78 | 6.57 | 14.93 | 9.26 | 9.26 |
| tables/nested-field-chain | 0.259 | 8.61 | 6.71 | 15.27 | 9.78 | 9.81 |
| tables/hash-string-keys | 0.670 | 6.10 | 6.12 | 12.57 | 7.54 | 11.91 |
| tables/hash-integer-sparse | 3.11 | 7.63 | 6.97 | 12.98 | 8.19 | 8.47 |
| tables/hash-float-bool-keys | 2.76 | 7.41 | 6.52 | 14.13 | 8.39 | 12.07 |
| tables/object-keys | 0.719 | 6.40 | 5.87 | 13.07 | 7.60 | 11.96 |
| tables/constructor-array | 1.06 | 7.75 | 7.42 | 13.53 | 7.83 | 9.58 |
| tables/constructor-record | 0.735 | 7.01 | 6.14 | 13.71 | 6.55 | 7.68 |
| tables/constructor-constant-template | 0.861 | 5.91 | 5.48 | 13.97 | 6.80 | 7.46 |
| tables/constructor-nested | 1.95 | 9.76 | 9.36 | 17.67 | 9.43 | 12.15 |
| tables/setlist-large | 1.16 | 14.11 | 14.53 | 21.85 | 14.97 | 16.98 |
| tables/setlist-vararg | 0.942 | 7.86 | 6.53 | 22.87 | 11.99 | 15.62 |
| tables/constant-index | 0.186 | 7.91 | 6.92 | 14.51 | 8.51 | 9.44 |
| tables/grid-2d | 0.313 | 7.42 | 7.47 | 12.79 | 8.32 | 8.85 |
| tables/library-insert-remove | 28.12 | 29.32 | 30.10 | 34.33 | 30.42 | 38.21 |
| tables/library-misc | 3.97 | 13.97 | 11.99 | 22.26 | 14.74 | 36.86 |
| tables/sort-numbers | 19.83 | 22.18 | 29.90 | 24.94 | 21.99 | 35.84 |
| tables/sort-comparator | 0.849 | 5.67 | 5.10 | 31.72 | 18.93 | 41.15 |
| tables/set-membership-delete | 0.268 | 5.17 | 4.63 | 11.70 | 5.57 | 8.03 |
| tables/raw-operations | 0.581 | 5.48 | 4.01 | 22.21 | 10.07 | 18.96 |
| tables/length-operator | 0.348 | 6.71 | 5.97 | 13.67 | 7.51 | 9.61 |
| tables/globals | 0.565 | 7.08 | 6.35 | 13.76 | 8.42 | 10.36 |
| tables/stack-and-queue | 1.72 | 7.03 | 6.01 | 13.73 | 7.49 | 10.33 |
| tables/array-of-structs | 0.382 | 7.95 | 7.26 | 15.06 | 9.70 | 9.10 |
| tables/clone-and-freeze-check | 1.57 | 7.22 | 6.11 | 18.45 | 9.25 | 23.38 |
| tables/constant-pool-loadkx | 0.187 | 1.78 | 1.43 | 3.95 | 2.11 | 1.80 |
| loops/numeric-for-sum | 0.391 | 4.15 | 2.48 | 11.03 | 5.77 | 4.02 |
| loops/numeric-for-nested | 0.0571 | 2.51 | 2.04 | 5.58 | 3.02 | 2.47 |
| loops/numeric-for-step | 0.369 | 4.28 | 3.42 | 11.11 | 5.19 | 7.71 |
| loops/numeric-for-empty-and-single | 0.450 | 4.26 | 3.35 | 8.58 | 5.00 | 5.13 |
| loops/while-counter | 0.211 | 4.19 | 4.00 | 10.43 | 5.10 | 4.37 |
| loops/repeat-until | 0.222 | 4.05 | 3.38 | 10.80 | 5.16 | 4.64 |
| loops/break-continue | 0.183 | 4.30 | 3.61 | 11.84 | 5.21 | 7.51 |
| loops/ipairs-array | 0.232 | 3.64 | 2.89 | 14.98 | 6.69 | 5.29 |
| loops/pairs-array | 0.224 | 3.79 | 2.88 | 14.55 | 6.34 | 11.19 |
| loops/pairs-hash | 0.285 | 3.42 | 2.76 | 11.86 | 5.41 | 9.59 |
| loops/pairs-mixed-table | 0.142 | 3.49 | 2.16 | 13.61 | 4.50 | 9.32 |
| loops/bare-table-iteration | 0.0544 | 0.956 | 0.692 | 11.44 | 1.65 | 2.68 |
| loops/next-explicit | 0.933 | 6.91 | 5.12 | 20.07 | 14.02 | 26.97 |
| loops/pairs-delete-during | 1.96 | 7.05 | 6.09 | 16.44 | 9.41 | 14.71 |
| loops/custom-iterator-closure | 0.583 | 5.18 | 4.88 | 22.29 | 14.05 | 18.85 |
| loops/stateless-iterator | 0.525 | 3.74 | 3.44 | 26.68 | 17.87 | 26.56 |
| loops/compare-register-forms | 0.249 | 4.12 | 3.57 | 9.17 | 4.88 | 4.16 |
| loops/compare-as-value | 0.164 | 5.01 | 4.54 | 12.32 | 5.92 | 6.29 |
| loops/compare-constant-forms | 0.108 | 4.00 | 3.27 | 9.92 | 4.58 | 6.28 |
| loops/compare-nil-bool-string | 0.115 | 3.57 | 3.44 | 10.46 | 4.28 | 9.22 |
| loops/compare-strings | 0.326 | 4.88 | 4.68 | 10.09 | 5.79 | 8.25 |
| loops/logic-and-or-not | 0.148 | 4.60 | 4.45 | 11.45 | 5.45 | 9.26 |
| loops/logic-register-operands | 0.144 | 3.22 | 3.03 | 7.73 | 3.51 | 6.41 |
| loops/if-elseif-ladder | 0.0812 | 2.46 | 2.18 | 9.38 | 2.84 | 7.96 |
| loops/prime-sieve-trial | 0.175 | 5.12 | 4.43 | 14.55 | 6.19 | 7.97 |
| loops/nested-loop-with-labels-exit | 0.170 | 5.66 | 5.48 | 13.80 | 6.29 | 6.44 |
| loops/long-jump-offsets | 0.268 | 1.36 | 1.29 | 6.53 | 1.45 | 1.37 |
| strings/concat-operator | 6.66 | 12.41 | 12.40 | 21.11 | 17.77 | 18.71 |
| strings/concat-accumulate | 30.84 | 41.37 | 63.35 | 46.90 | 40.47 | 45.34 |
| strings/interpolation | 5.15 | 10.25 | 8.16 | 20.34 | 11.68 | 23.71 |
| strings/format | 9.57 | 17.38 | 17.15 | 21.22 | 15.76 | 23.45 |
| strings/byte-scan | 0.161 | 3.98 | 2.24 | 13.11 | 3.61 | 3.17 |
| strings/sub-scan | 0.617 | 4.96 | 3.09 | 15.64 | 4.00 | 6.07 |
| strings/char-build | 0.779 | 4.12 | 3.16 | 11.61 | 4.10 | 6.64 |
| strings/find-plain | 1.70 | 7.55 | 6.17 | 18.89 | 12.95 | 22.60 |
| strings/find-pattern | 16.43 | 19.48 | 19.25 | 27.92 | 24.50 | 30.94 |
| strings/match-captures | 6.46 | 13.33 | 10.26 | 22.43 | 14.21 | 25.06 |
| strings/gmatch-words | 4.58 | 7.54 | 6.92 | 17.06 | 13.60 | 17.50 |
| strings/gsub | 3.74 | 7.32 | 6.16 | 26.83 | 12.25 | 21.78 |
| strings/rep-reverse-case | 1.92 | 7.06 | 5.56 | 18.58 | 8.41 | 19.03 |
| strings/length-and-equality | 0.240 | 5.19 | 4.60 | 10.57 | 5.68 | 7.53 |
| strings/tostring-tonumber | 1.92 | 5.74 | 4.30 | 17.33 | 4.89 | 12.19 |
| strings/split-join | 1.71 | 7.58 | 5.82 | 18.40 | 8.67 | 15.36 |
| strings/method-syntax | 2.59 | 7.97 | 5.97 | 19.29 | 8.91 | 21.83 |
| strings/buffer-readwrite | 0.114 | 4.02 | 2.51 | 12.83 | 2.99 | 7.25 |
| strings/buffer-string-conversion | 0.938 | 5.84 | 4.70 | 15.89 | 6.42 | 15.05 |
| strings/utf8-operations | 1.70 | 11.46 | 6.44 | 18.50 | 13.48 | 30.49 |
| strings/pack-unpack | 3.85 | 8.91 | 7.16 | 17.99 | 14.01 | 23.84 |
| strings/caesar-cipher | 0.402 | 5.25 | 3.94 | 14.54 | 4.81 | 6.05 |
| strings/intern-heavy-keys | 1.80 | 6.55 | 5.65 | 13.22 | 7.20 | 11.40 |
| arithmetic/add-sub-mul-registers | 0.439 | 5.11 | 4.48 | 10.83 | 5.49 | 4.86 |
| arithmetic/constant-operand-forms | 0.173 | 5.19 | 4.15 | 10.23 | 6.09 | 8.19 |
| arithmetic/float-division | 0.177 | 4.77 | 3.78 | 10.32 | 5.14 | 10.48 |
| arithmetic/modulo | 0.128 | 5.31 | 5.06 | 11.14 | 6.05 | 7.93 |
| arithmetic/floor-division | 0.125 | 5.33 | 4.80 | 12.18 | 5.84 | 13.38 |
| arithmetic/division-by-zero-special-values | 0.216 | 4.22 | 4.21 | 10.85 | 4.65 | 11.39 |
| arithmetic/pow | 0.567 | 5.34 | 5.15 | 10.70 | 6.26 | 11.16 |
| arithmetic/unary-minus-and-not | 0.118 | 4.01 | 3.79 | 9.53 | 4.58 | 9.86 |
| arithmetic/compound-assignment | 0.866 | 4.84 | 4.48 | 9.92 | 4.89 | 9.37 |
| arithmetic/int-float-mixed | 0.112 | 5.42 | 4.45 | 10.94 | 5.86 | 4.91 |
| arithmetic/bit32-basic | 0.118 | 7.62 | 4.91 | 23.74 | 4.96 | 6.85 |
| arithmetic/bit32-advanced | 0.0970 | 7.68 | 4.76 | 23.57 | 5.89 | 15.68 |
| arithmetic/bit-hash-mixing | 0.107 | 5.27 | 2.95 | 18.06 | 3.69 | 4.31 |
| arithmetic/math-fastcalls | 0.0903 | 6.78 | 3.97 | 23.17 | 4.93 | 7.40 |
| arithmetic/math-library-misc | 0.442 | 6.73 | 4.73 | 22.54 | 6.77 | 15.27 |
| arithmetic/math-aliased-calls | 0.0595 | 5.25 | 4.24 | 18.00 | 3.96 | 5.50 |
| arithmetic/math-random-seeded | 1.25 | 6.19 | 5.31 | 19.87 | 10.03 | **wrong result** |
| arithmetic/gcd-and-digits | 0.391 | 4.65 | 4.38 | 10.64 | 5.36 | 7.98 |
| arithmetic/vector-operators | 0.321 | 5.30 | 4.30 | 11.41 | 6.15 | 16.06 |
| arithmetic/vector-library | 0.205 | 7.72 | 5.77 | 20.96 | 7.18 | 16.98 |
| arithmetic/vector-fields-and-compare | 0.132 | 6.51 | 5.27 | 14.61 | 7.34 | 12.17 |
| arithmetic/vector-rotation-integration | 0.270 | 5.20 | 3.33 | 14.72 | 4.67 | 12.84 |
| closures/upvalue-read | 0.0606 | 2.12 | 1.73 | 4.33 | 2.40 | 1.88 |
| closures/upvalue-write-counter | 0.250 | 2.71 | 2.36 | 4.63 | 3.03 | 2.48 |
| closures/shared-upvalues | 0.261 | 3.45 | 2.81 | 18.22 | 8.01 | 5.48 |
| closures/create-in-loop | 0.220 | 2.59 | 2.27 | 6.89 | 4.41 | 5.33 |
| closures/create-and-collect | 0.674 | 4.85 | 4.49 | 22.20 | 11.48 | 11.59 |
| closures/dupclosure-no-captures | 0.0756 | 1.08 | 0.928 | 2.66 | 1.10 | 2.25 |
| closures/currying | 0.417 | 4.87 | 3.98 | 25.04 | 11.94 | 10.66 |
| closures/compose-pipeline | 0.351 | 3.53 | 3.10 | 22.27 | 9.25 | 6.53 |
| closures/memoize | 0.210 | 2.92 | 2.44 | 18.75 | 7.38 | 6.77 |
| closures/memoized-fibonacci | 0.566 | 5.50 | 4.87 | 31.67 | 11.75 | 8.27 |
| closures/nested-upvalue-chain | 0.553 | 5.74 | 5.94 | 20.25 | 9.44 | 7.10 |
| closures/counter-factory | 0.427 | 5.01 | 4.49 | 21.27 | 11.07 | 8.34 |
| closures/iterator-factory | 0.292 | 4.50 | 3.60 | 15.82 | 8.49 | 10.65 |
| closures/event-callbacks | 0.250 | 3.71 | 3.13 | 19.59 | 7.61 | 5.72 |
| closures/closure-based-objects | 0.825 | 7.10 | 6.08 | 23.78 | 14.16 | 13.22 |
| closures/capture-in-while-and-break | 1.02 | 7.41 | 6.92 | 36.09 | 15.22 | 17.93 |
| closures/vararg-closures | 0.530 | 8.51 | 6.19 | 20.05 | 8.13 | 10.14 |
| closures/state-machine | 0.405 | 4.81 | 4.47 | 20.29 | 9.94 | 6.59 |
| metatables/index-table | 1.00 | 5.79 | 5.13 | 12.22 | 6.94 | 7.78 |
| metatables/index-chain-deep | 2.27 | 6.39 | 5.99 | 12.89 | 7.49 | 10.72 |
| metatables/index-function | 0.672 | 3.57 | 3.00 | 21.64 | 13.25 | 23.60 |
| metatables/newindex-function | 0.896 | 5.76 | 4.96 | 11.67 | 6.63 | 7.53 |
| metatables/newindex-table-redirect | 1.30 | 5.66 | 4.99 | 10.59 | 6.67 | 10.72 |
| metatables/call-metamethod | 0.534 | 3.99 | 3.28 | 24.77 | 13.52 | 32.64 |
| metatables/arithmetic-metamethods | 0.723 | 5.20 | 4.57 | 21.61 | 9.46 | 16.68 |
| metatables/comparison-metamethods | 0.710 | 4.98 | 4.42 | 25.62 | 15.19 | 26.70 |
| metatables/concat-len-tostring | 0.444 | 3.18 | 2.40 | 29.48 | 7.60 | 13.44 |
| metatables/oop-class-methods | 0.281 | 3.97 | 3.06 | 18.98 | 7.48 | 7.29 |
| metatables/oop-inheritance-super | 0.863 | 4.88 | 5.05 | 27.03 | 10.53 | 12.83 |
| metatables/object-allocation | 0.639 | 4.70 | 3.81 | 24.58 | 8.07 | 8.57 |
| metatables/proxy-logging | 0.941 | 4.99 | 4.26 | 23.58 | 14.32 | 25.16 |
| metatables/read-only-proxy-errors | 8.59 | 10.18 | 10.35 | 15.87 | 12.92 | 27.22 |
| metatables/iter-metamethod | 0.380 | 3.12 | 2.97 | 19.18 | 9.49 | 13.68 |
| metatables/getmetatable-setmetatable | 14.10 | 16.14 | 15.40 | 22.24 | 16.59 | 28.54 |
| metatables/default-values-and-inheritance-function | 0.779 | 3.58 | 3.19 | 16.18 | 8.75 | 16.68 |
| metatables/stack-class | 0.549 | 4.89 | 3.92 | 24.96 | 11.39 | 16.07 |
| coroutines/generator-wrap | 1.05 | 5.11 | 4.43 | 16.07 | 7.69 | 31.76 |
| coroutines/resume-yield-values | 0.937 | 5.17 | 4.30 | 14.76 | 10.29 | 37.34 |
| coroutines/multiple-values-through-yield | 0.844 | 9.41 | 8.97 | 17.37 | 13.49 | 34.97 |
| coroutines/producer-consumer | 0.755 | 5.58 | 4.32 | 20.45 | 9.77 | 32.63 |
| coroutines/short-lived-creation | 1.59 | 5.94 | 6.86 | 17.56 | 16.50 | 124 |
| coroutines/wrap-per-iteration | 1.79 | 5.12 | 7.48 | 20.90 | 13.84 | 116 |
| coroutines/for-in-wrap-iterator | 1.19 | 4.54 | 4.47 | 16.05 | 11.72 | 46.72 |
| coroutines/yield-across-pcall | 4.70 | 9.34 | 9.24 | 24.20 | 17.68 | 34.59 |
| coroutines/status-queries | 1.16 | 5.28 | 4.69 | 18.12 | 10.43 | 48.67 |
| coroutines/recursive-tree-generator | 0.802 | 4.38 | 3.78 | 25.50 | 11.75 | 20.34 |
| coroutines/round-robin-scheduler | 1.50 | 9.17 | 8.24 | 25.39 | 11.92 | 54.15 |
| coroutines/error-in-coroutine | 7.98 | 10.47 | 10.34 | 15.98 | 11.97 | 67.06 |
| coroutines/yield-from-deep-calls | 0.761 | 5.67 | 5.22 | 24.77 | 9.16 | 31.40 |
| coroutines/close-and-wrap-cleanup | 2.53 | 6.57 | 7.89 | 21.07 | 11.16 | 115 |
| coroutines/fibonacci-generator | 0.845 | 5.99 | 4.59 | 14.92 | 7.60 | 26.43 |
| coroutines/pipeline-stages | 1.08 | 6.44 | 4.36 | 17.99 | 10.42 | 23.51 |
| coroutines/yield-in-iterator-function | 0.778 | 5.80 | 4.42 | 19.04 | **wrong result** | 29.28 |
| realworld/nbody | 0.207 | 6.92 | 6.87 | 14.26 | 6.83 | 7.92 |
| realworld/spectral-norm | 0.0470 | 2.38 | 2.44 | 5.25 | 2.60 | 3.18 |
| realworld/fannkuch | 0.316 | 6.58 | 6.21 | 13.97 | 7.53 | 11.66 |
| realworld/mandelbrot | 0.183 | 4.86 | 4.95 | 11.37 | 5.63 | 4.77 |
| realworld/sieve | 0.423 | 3.74 | 3.18 | 8.38 | 4.53 | 5.34 |
| realworld/matrix-multiply | 0.258 | 5.10 | 5.80 | 11.01 | 5.42 | 7.89 |
| realworld/binary-trees | 0.899 | 7.21 | 6.17 | 41.31 | 16.37 | 13.98 |
| realworld/heap-sort | 0.344 | 5.45 | 5.10 | 15.91 | 7.29 | 8.40 |
| realworld/quick-sort | 0.430 | 6.08 | 5.31 | 17.80 | 8.10 | 8.66 |
| realworld/merge-sort | 0.364 | 5.38 | 4.88 | 16.81 | 7.58 | 8.09 |
| realworld/insertion-and-shell-sort | 0.402 | 6.63 | 6.58 | 13.56 | 7.93 | 9.21 |
| realworld/json-roundtrip | 0.892 | 4.91 | 4.40 | 20.82 | 7.82 | 11.65 |
| realworld/csv-parser | 0.923 | 5.37 | 4.21 | 15.34 | 5.05 | 8.35 |
| realworld/expression-evaluator | 1.18 | 6.15 | 4.92 | 18.26 | 8.51 | 16.49 |
| realworld/base64 | 0.647 | 5.71 | 4.94 | 17.84 | 5.27 | 9.42 |
| realworld/crc32 | 0.184 | 4.63 | 2.74 | 16.25 | 3.53 | 3.26 |
| realworld/lru-cache | 0.340 | 3.45 | 3.15 | 7.48 | 3.92 | 4.54 |
| realworld/astar-grid | 0.633 | 6.49 | 6.52 | 15.78 | 8.20 | 9.02 |
| realworld/game-of-life | 0.119 | 4.50 | 4.30 | 8.58 | 4.63 | 5.41 |
| realworld/bfs-maze | 0.958 | 5.30 | 5.82 | 11.23 | 6.30 | 7.84 |
| realworld/lcs-dynamic-programming | 0.532 | 6.71 | 5.71 | 14.63 | 6.96 | 10.66 |
| realworld/lcs-memoized-recursion | 0.839 | 6.36 | 5.04 | 22.10 | 8.61 | 9.34 |
| realworld/knapsack | 0.228 | 5.71 | 6.26 | 12.06 | 6.66 | 6.66 |
| realworld/levenshtein | 0.184 | 5.26 | 4.10 | 14.13 | 5.33 | 6.37 |
| realworld/word-frequency | 3.18 | 6.75 | 6.90 | 19.35 | 13.71 | 24.37 |
| realworld/bank-simulation | 3.55 | 7.13 | 7.62 | 18.78 | 11.27 | 10.00 |
| realworld/n-queens | 0.196 | 3.29 | 3.18 | 9.46 | 4.51 | 4.58 |
| realworld/n-queens-bitmask | 0.172 | 7.99 | 4.85 | 38.01 | 7.79 | 9.27 |
| realworld/permutations | 0.260 | 4.89 | 4.69 | 19.03 | 7.89 | 7.75 |
| realworld/tower-of-hanoi | 0.317 | 3.59 | 3.16 | 15.50 | 6.02 | 8.44 |
| realworld/brainfuck-interpreter | 0.259 | 4.35 | 3.77 | 12.43 | 5.13 | 9.37 |
| realworld/stack-vm-interpreter | 0.179 | 4.41 | 4.09 | 12.07 | 4.95 | 9.80 |
| realworld/hash-table-open-addressing | 0.714 | 12.59 | 8.05 | 24.23 | 9.47 | 19.05 |
| realworld/raytrace-spheres | 0.178 | 2.93 | 2.37 | 20.03 | 3.07 | 6.24 |
| ouro/vm-suite | 0.377 | 3.84 | 3.32 | 15.43 | 7.06 | 6.93 |
| ouro/arith-100k | 0.482 | 8.15 | 6.43 | 19.29 | 8.99 | 6.35 |
| ouro/fib-24 | 1.59 | 18.62 | 15.65 | 139 | 53.44 | 29.36 |
| ouro/closures-20k | 0.787 | 6.01 | 6.06 | 12.37 | 10.09 | 9.72 |
| ouro/tables-meta-5k | 0.706 | 3.69 | 3.16 | 18.75 | 7.23 | 8.57 |
| ouro/imports-20k | 0.123 | 5.76 | 3.14 | 23.33 | 4.55 | 4.01 |
| ouro/globals-20k | 0.189 | 1.30 | 1.17 | 3.06 | 1.66 | 1.64 |
| ouro/pcall-2k | 1.27 | 1.83 | 1.76 | 3.77 | 2.97 | 2.66 |
| ouro/forin-gen-20k | 0.0584 | 0.895 | 0.636 | 4.15 | 1.85 | 1.36 |
| ouro/quicksort-2k | 0.182 | 3.77 | 3.45 | 10.02 | 5.12 | 4.92 |
| ouro/string-ops-10k | 1.50 | 4.75 | 3.48 | 14.94 | 5.54 | 4.74 |
| ouro/varargs-10k | 0.407 | 17.94 | 10.76 | 34.32 | 11.10 | 10.70 |
| ouro/table-dict-20k | 0.582 | 7.86 | 6.35 | 17.00 | 8.89 | 9.22 |

</details>
