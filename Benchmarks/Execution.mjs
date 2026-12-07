// The execution benchmark: every workload on every VM, one process per measurement.
import fs from "node:fs";
import path from "node:path";
import { Releases, release } from "./Setup.mjs";
import { Modes, Rivals, Work, alternate, check, literal, run, sanitize, selected, write } from "./Shared.mjs";

const TimeoutMilliseconds = 120_000;

// `module` is relative to the generated stubs in .work/Execute; `fuses` marks VMs that use superinstructions
export const Engines = [
	{ key: "stock", name: "stock", adapter: "Stock()" },
	{ key: "vm", name: "VM", adapter: "Own", module: "../../../Source/VM" },
	{ key: "baked", name: "BakedVM", adapter: "Own", module: "../../../Source/BakedVM", fuses: true },
	{ key: "fiu", name: "Fiu", adapter: "Fiu", module: "../../Rivals/fiu/Source", rival: "fiu" },
	{ key: "finu", name: "Finu", adapter: "Finu", module: "../../Rivals/finu/Finu/Source", rival: "finu", fuses: true },
	{ key: "ouro", name: "Ouro", adapter: "Ouro", module: "../../Rivals/ouro", rival: "ouro", fuses: true },
	{ key: "luauception", name: "LuauCeption", adapter: "LuauCeption", module: "../../Rivals/luauception-module/LuauVM", rival: "luauception" },
];

// Ouro's benchmark workloads (MIT) are read from the downloaded repository instead of being copied here
function writeOuroWorkloads() {
	const file = path.join(Rivals, "ouro", "docs", "benchmarks", "run.luau");
	let table = "{}";

	if (fs.existsSync(file)) {
		const match = fs.readFileSync(file, "utf8").replace(/\r\n/g, "\n").match(/^local vmWorkloads = (\{\n[\s\S]*?\n\})$/m);
		if (!match) throw new Error(`no workload table in ${file}`);
		table = match[1];
	}

	write(path.join(Work, "OuroWorkloads.luau"), `return ${table}\n`);
}

export function listWorkloads() {
	writeOuroWorkloads();
	const stub = path.join(Work, "Dump.luau");
	write(stub, 'require("../Driver/Dump")(require("./OuroWorkloads"))\n');

	return String(check(release(Releases.host).luau, [stub]))
		.replace(/\r\n/g, "\n")
		.split("\x02\n")
		.filter((record) => record !== "")
		.map((record) => {
			const [name, iterations, source] = record.split("\x01");
			return { name, iterations: Number(iterations), source };
		});
}

// one module per workload: the shared bytecode, and the source as a function for the stock VM
function writeWorkload(workload, index) {
	const file = path.join(Work, "Workload", `W${index}.source`);
	write(file, workload.source);

	const result = run(release(Releases.shared).compile, ["--binary", "-O2", "-g1", file]);
	const compiled = result.status === 0
		? `Bytecode = ${literal(result.stdout)}`
		: `CompileError = ${literal(`Luau ${Releases.shared} cannot compile this: ${sanitize(String(result.stderr)).trim()}`)}`;

	write(
		path.join(Work, "Workload", `W${index}.luau`),
		`--!optimize 2\nreturn {\n\tIterations = ${workload.iterations},\n\t${compiled},\n\tChunk = function()\n${workload.source}\n\tend,\n}\n`,
	);
}

function writeStub(engine) {
	const adapter = engine.module ? `Engines.${engine.adapter}(require("${engine.module}"))` : `Engines.${engine.adapter}`;
	write(
		path.join(Work, "Execute", `${engine.key}.luau`),
		`--!optimize 2\nlocal Index = ...\nlocal Engines = require("../../Driver/Engines")\nrequire("../../Driver/Execute")(${adapter}, require("../Workload/W" .. Index))\n`,
	);
}

function measure(engine, mode, index) {
	const stub = path.join(Work, "Execute", `${engine.key}.luau`);
	const result = run(release(Releases.host).luau, [...mode.flags, stub, "-a", String(index)], { timeout: TimeoutMilliseconds });

	if (result.error?.code === "ETIMEDOUT") return { failure: "timeout", message: `over ${TimeoutMilliseconds / 1000} s` };

	const output = String(result.stdout).split(/\r?\n/);
	const row = output.find((line) => line.startsWith("ROW\t"));
	if (row) {
		const [, milliseconds, value] = row.split("\t");
		return { milliseconds: Number(milliseconds), value };
	}

	const failed = output.find((line) => line.startsWith("FAIL\t"));
	if (failed) return { failure: "error", message: sanitize(failed.slice(5)) };

	const detail = sanitize(`${String(result.stderr).trim()} ${String(result.stdout).trim()}`.trim());
	return { failure: "crash", message: `exit ${result.status}: ${detail.slice(0, 400)}` };
}

export function execute({ rivals, rounds, filter }) {
	const workloads = listWorkloads().filter((workload) => selected(workload.name, filter));
	if (workloads.length === 0) return null;

	const engines = Engines.filter((engine) => !engine.rival || rivals.includes(engine.rival));
	workloads.forEach(writeWorkload);
	engines.forEach(writeStub);

	// results[mode][engine][workload] = { times, value } or { failure, message }
	const results = Object.fromEntries(Modes.map((mode) => [mode.name, Object.fromEntries(engines.map((engine) => [engine.key, {}]))]));
	const expected = {};
	const stock = engines[0];

	for (let round = 0; round < rounds; round++) {
		workloads.forEach((workload, index) => {
			process.stderr.write(`execution round ${round + 1}/${rounds} [${index + 1}/${workloads.length}] ${workload.name}\n`);

			for (const mode of alternate(Modes, round + index)) {
				let order = alternate(engines, round + index);
				// the reference result must exist before anything is compared with it
				if (!(workload.name in expected)) order = [stock, ...order.filter((engine) => engine !== stock)];

				for (const engine of order) {
					const previous = results[mode.name][engine.key][workload.name];
					// a failure is final: later rounds cannot turn it into a pass
					if (previous?.failure) continue;

					const result = measure(engine, mode, index);
					if (engine === stock && !(workload.name in expected)) expected[workload.name] = result.failure ? null : result.value;

					if (!result.failure && expected[workload.name] !== null && result.value !== expected[workload.name]) {
						result.failure = "wrong result";
						result.message = `expected ${expected[workload.name].slice(0, 100)}, got ${result.value.slice(0, 100)}`;
					}

					results[mode.name][engine.key][workload.name] = result.failure
						? { failure: result.failure, message: result.message }
						: { times: [...(previous?.times ?? []), result.milliseconds] };
				}
			}
		});
	}

	return { rounds, engines, workloads: workloads.map((workload) => workload.name), expected, results };
}
