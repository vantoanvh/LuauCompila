// The compile benchmark: output of each compiler compared with upstream's, then compile time.
import fs from "node:fs";
import path from "node:path";
import { listWorkloads } from "./Execution.mjs";
import { Releases, release } from "./Setup.mjs";
import { Modes, Repository, Rivals, Work, alternate, check, literal, run, sanitize, selected, write } from "./Shared.mjs";

const SyntheticKilobytes = [1, 10, 100, 500];
const NativeSeconds = 0.3;
// keeps the command line of the native compiler within what Windows accepts
const NativeCommandLimit = 30_000;

// Each rival appears as shipped and with the fast flags on. `reference` is the upstream release a compiler claims to
// reproduce with the flags on; the others are only timed.
export const Compilers = [
	{ key: "ours", name: "ours", adapter: "Own", module: "../../../Source/Compiler", reference: Releases.host },
	{ key: "ouroShipped", name: "Ouro, as shipped", adapter: "OuroShipped", module: "../../Rivals/ouro", rival: "ouro" },
	{ key: "ouroFlagged", name: "Ouro, flags on", adapter: "OuroFlagged", module: "../../Rivals/ouro", rival: "ouro", reference: Releases.host },
	{ key: "luauceptionShipped", name: "LuauCeption, as shipped", adapter: "LuauCeptionShipped", module: "../../Rivals/luauception-module/LuauCompiler", rival: "luauception" },
	{ key: "luauceptionFlagged", name: "LuauCeption, flags on", adapter: "LuauCeptionFlagged", module: "../../Rivals/luauception-module/LuauCompiler", rival: "luauception", reference: Releases.shared },
];

// deterministic source of roughly the wanted size, in syntax every compiler under test knows
function synthetic(bytes) {
	let source = "local Registry = {}\n";
	for (let index = 1; source.length < bytes; index++) {
		source += [
			"do",
			`\tlocal Limit = ${index % 13} * 7 + ${index}`,
			`\tlocal Items = { { Name = "item_${index}", Weight = ${index % 97} }, { Name = "other_${index}", Weight = ${index % 31}.5 } }`,
			"",
			"\tlocal function Score(List: { { Name: string, Weight: number } }, Bias: number): number",
			"\t\tlocal Total = Bias",
			"\t\tfor Position, Item in List do",
			"\t\t\tif Item.Weight > Limit % 11 then",
			"\t\t\t\tTotal += Item.Weight * Position",
			"\t\t\telseif Position % 2 == 0 and #Item.Name > 3 then",
			"\t\t\t\tTotal -= math.sqrt(Position)",
			"\t\t\telse",
			"\t\t\t\tcontinue",
			"\t\t\tend",
			"\t\tend",
			"\t\treturn Total",
			"\tend",
			"",
			"\tlocal Names = {}",
			"\twhile #Names < 4 do",
			`\t\ttable.insert(Names, \`n{#Names}-${index}\`)`,
			"\tend",
			"",
			`\tRegistry[${index}] = function(...)`,
			'\t\tlocal Count = select("#", ...)',
			'\t\treturn Score(Items, Count), table.concat(Names, ","), if Count > 0 then math.max(...) else Limit',
			"\tend",
			"end",
			"",
		].join("\n");
	}
	return `${source}return Registry\n`;
}

// a batch is many small scripts timed together; a file is one script
function buildInputs(filter) {
	const read = (file) => fs.readFileSync(file, "utf8");
	const snippets = path.join(Repository, "Tests", "Corpus", "Snippets", "Compiler");

	const inputs = [
		{ name: "workloads", batch: true, sources: () => listWorkloads().filter((each) => !each.name.startsWith("ouro/")).map((each) => each.source) },
		{ name: "snippets", batch: true, sources: () => fs.readdirSync(snippets).sort().map((each) => read(path.join(snippets, each))) },
		...SyntheticKilobytes.map((size) => ({ name: `synthetic-${size}KB`, sources: () => [synthetic(size * 1024)] })),
	];

	const files = {
		"ours/Compiler.luau": path.join(Repository, "Source", "Compiler", "Compiler.luau"),
		"ours/VM.luau": path.join(Repository, "Source", "VM.luau"),
		"ouro/Compiler.luau": path.join(Rivals, "ouro", "src", "Compiler.luau"),
		"ouro/Parser.luau": path.join(Rivals, "ouro", "src", "Parser.luau"),
		"fiu/Source.lua": path.join(Rivals, "fiu", "Source.lua"),
	};
	for (const [name, file] of Object.entries(files)) {
		if (fs.existsSync(file)) inputs.push({ name, sources: () => [read(file)] });
	}

	return inputs
		.filter((input) => selected(input.name, filter))
		.map((input) => ({ name: input.name, batch: input.batch === true, sources: input.sources() }));
}

// upstream's bytecode for each source of each input, or null where it rejects the source or there is no reference
function compileReference(inputs, version) {
	const file = path.join(Work, "Reference.luau.source");

	return inputs.map((input) =>
		input.sources.map((source) => {
			if (version === undefined) return null;
			write(file, source);
			const result = run(release(version).compile, ["--binary", "-O2", "-g1", file]);
			return result.status === 0 ? result.stdout : null;
		}),
	);
}

function writeStub(name, compiler, operation, data) {
	const stub = path.join(Work, "Compile", `${name}.luau`);
	write(path.join(Work, "Compile", `${name}Data.luau`), data);
	write(
		stub,
		`--!optimize 2\nrequire("../../Driver/Compile").${operation}(function()\n\treturn require("../../Driver/Compilers").${compiler.adapter}(require("${compiler.module}"))\nend, require("./${name}Data"))\n`,
	);
	return stub;
}

// one entry per source: how this compiler's answer compares with upstream's
function checkOutputs(compiler, inputs) {
	const reference = compileReference(inputs, compiler.reference);
	const data = inputs.map((input, index) => {
		const sources = input.sources.map(literal).join(",\n");
		const expected = reference[index].map((bytecode) => (bytecode === null ? "false" : literal(bytecode))).join(",\n");
		return `{ Sources = {\n${sources}\n}, Expected = {\n${expected}\n} }`;
	});
	const stub = writeStub(`${compiler.key}Check`, compiler, "Check", `return {\n${data.join(",\n")}\n}\n`);
	const result = run(release(Releases.host).luau, ["-O2", "--codegen", stub]);
	const lines = String(result.stdout).split(/\r?\n/).filter((line) => line.startsWith("CHECK\t"));

	let line = 0;
	return inputs.map((input) =>
		input.sources.map(() => {
			if (line >= lines.length) return { status: "error", message: `the checking process died: exit ${result.status} ${sanitize(String(result.stderr)).slice(0, 300)}` };
			const [, , , status, message] = lines[line++].split("\t");
			return { status, message: sanitize(message) };
		}),
	);
}

// parse and compile time of the native upstream compiler, from its own report
function measureNative(source) {
	const directory = path.join(Work, "Native");
	write(path.join(directory, "a.luau"), source);

	const time = (repeats) => {
		const output = String(check(release(Releases.host).compile, ["--null", "-O2", "-g1", ...Array(repeats).fill("a.luau")], { cwd: directory }));
		const match = output.match(/parse ([\d.]+)s, compile ([\d.]+)s/);
		if (!match) throw new Error(`unexpected luau-compile output: ${output}`);
		return Number(match[1]) + Number(match[2]);
	};

	const most = Math.floor(NativeCommandLimit / "a.luau ".length);
	const probe = time(100);
	const repeats = Math.min(most, Math.max(100, Math.ceil((100 * NativeSeconds) / Math.max(probe, 0.01))));
	return (time(repeats) / repeats) * 1000;
}

export function compile({ rivals, rounds, filter }) {
	const inputs = buildInputs(filter);
	if (inputs.length === 0) return null;

	const compilers = Compilers.filter((compiler) => !compiler.rival || rivals.includes(compiler.rival));
	const checks = Object.fromEntries(compilers.map((compiler) => {
		process.stderr.write(`compile: checking output of ${compiler.name}\n`);
		return [compiler.key, checkOutputs(compiler, inputs)];
	}));

	const compiles = (key, input, source) => !["error", "rejected"].includes(checks[key][input][source].status);

	// a batch keeps the scripts every compiler compiles; a file is timed on whichever compilers compile it
	const timed = inputs.map((input, index) => ({
		...input,
		sources: input.batch ? input.sources.filter((_, source) => compilers.every((compiler) => compiles(compiler.key, index, source))) : input.sources,
	}));

	const stubs = Object.fromEntries(compilers.map((compiler) => {
		const data = timed
			.filter((input, index) => input.batch || compiles(compiler.key, index, 0))
			.map((input) => `{ Name = ${literal(input.name)}, Sources = {\n${input.sources.map(literal).join(",\n")}\n} }`);
		return [compiler.key, writeStub(`${compiler.key}Time`, compiler, "Measure", `return {\n${data.join(",\n")}\n}\n`)];
	}));

	// times[mode][compiler][input] = one number per round
	const times = Object.fromEntries(Modes.map((mode) => [mode.name, Object.fromEntries(compilers.map((compiler) => [compiler.key, {}]))]));
	const loads = Object.fromEntries(Modes.map((mode) => [mode.name, Object.fromEntries(compilers.map((compiler) => [compiler.key, []]))]));
	const native = {};
	const failures = [];

	for (let round = 0; round < rounds; round++) {
		for (const mode of alternate(Modes, round)) {
			for (const compiler of alternate(compilers, round)) {
				process.stderr.write(`compile round ${round + 1}/${rounds}: ${compiler.name} ${mode.name}\n`);
				const result = run(release(Releases.host).luau, [...mode.flags, stubs[compiler.key]]);

				for (const line of String(result.stdout).split(/\r?\n/)) {
					const [kind, name, value] = line.split("\t");
					if (kind === "LOAD") loads[mode.name][compiler.key].push(Number(name));
					if (kind === "ROW") (times[mode.name][compiler.key][name] ??= []).push(Number(value));
					if (kind === "FAIL") failures.push(`${compiler.name}, ${mode.name}, ${name}: ${sanitize(value)}`);
				}

				if (result.status !== 0) failures.push(`${compiler.name}, ${mode.name}: process exit ${result.status} ${sanitize(String(result.stderr)).slice(0, 300)}`);
			}
		}

		for (const input of timed) {
			if (!input.batch) (native[input.name] ??= []).push(measureNative(input.sources[0]));
		}
	}

	return {
		rounds,
		compilers,
		inputs: timed.map((input, index) => ({
			name: input.name,
			batch: input.batch,
			scripts: input.sources.length,
			dropped: inputs[index].sources.length - input.sources.length,
			bytes: input.sources.reduce((sum, source) => sum + Buffer.byteLength(source), 0),
		})),
		checks,
		times,
		loads,
		native,
		failures: [...new Set(failures)],
	};
}
