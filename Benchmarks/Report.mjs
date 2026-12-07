// Turns the measurements of both benchmarks into markdown.
import os from "node:os";
import { Releases, Repositories, SpiderCommit } from "./Setup.mjs";
import { Modes, Repository, geomean, median, run, sanitize } from "./Shared.mjs";

const ListLimit = 12;

function table(header, rows) {
	return [header, header.map((_, index) => (index === 0 ? "---" : "---:")), ...rows].map((row) => `| ${row.join(" | ")} |`).join("\n");
}

function milliseconds(value) {
	return value >= 100 ? value.toFixed(0) : value >= 1 ? value.toFixed(2) : value.toPrecision(3);
}

function ratio(values) {
	return values.length === 0 ? "-" : `${geomean(values).toFixed(2)}x`;
}

// median over measurements of (max - min) / median across rounds
function spread(samples) {
	const spreads = samples.filter((each) => each.length > 1).map((each) => (Math.max(...each) - Math.min(...each)) / median(each));
	return spreads.length === 0 ? "n/a (one round)" : `${(median(spreads) * 100).toFixed(1)}%`;
}

function listed(items) {
	const shown = items.slice(0, ListLimit).join(", ");
	return items.length > ListLimit ? `${shown}, and ${items.length - ListLimit} more` : shown;
}

function header({ wanted, unavailable, tools, command, date }) {
	const commit = run("git", ["-C", Repository, "rev-parse", "HEAD"]);
	const dirty = String(run("git", ["-C", Repository, "status", "--porcelain", "--", "Source"]).stdout ?? "").trim() !== "";
	const lines = [
		"# Benchmark results",
		"",
		`- Date: ${date}`,
		`- Command: \`${command}\``,
		`- This repository: ${commit.status === 0 ? String(commit.stdout).trim() : "no commit"}${dirty ? ", Source/ has uncommitted changes" : ""}`,
		`- Machine: ${os.cpus()[0].model.trim()}, ${os.cpus().length} threads, ${Math.round(os.totalmem() / 2 ** 30)} GiB, ${os.type()} ${os.release()} ${os.arch()}`,
		`- Host: official Luau ${Releases.host} release; Node ${process.version}`,
		`- Rivals: ${wanted.map((name) => `${name} \`${Repositories[name].commit.slice(0, 10)}\``).join(", ")}`,
		...(wanted.includes("luauception") ? [`- LuauCeption build: ${tools.emcc}; ${tools.spider} (\`${SpiderCommit.slice(0, 10)}\`)`] : []),
		...Object.entries(unavailable).map(([name, reason]) => `- **Not measured, ${name} unavailable:** ${sanitize(reason).split("\n")[0]}`),
	];
	return lines.join("\n");
}

function compilation(data) {
	const { compilers, inputs, checks, times, loads, native } = data;
	const compared = compilers.filter((compiler) => compiler.reference);
	const shipped = compilers.filter((compiler) => !compiler.reference);
	const parts = [
		"## Compile speed",
		"",
		`Optimization level 2, debug level 1, ${data.rounds} rounds, one process per compiler, mode and round. Times are medians in milliseconds per compile of the whole input.`,
		"",
		"Ours and the upstream command line have every `Luau*` fast flag on; the rivals ship with the engine's default flag values. Each rival is therefore timed twice. *As shipped* is its own configuration, which does less or different work and rejects newer syntax. *Flags on* does the same job as ours and is the one whose output is compared, but it is not the configuration the rival is tuned for: Ouro then leaves its cached flag path and copies its flag table on every compile.",
		"",
		"### Output compared with upstream",
		"",
		"Each compiler is compared with the upstream release it targets, so the rows of this table have different references.",
		"",
		table(
			["compiler", "reference", "scripts", "identical", "differs", "error, upstream compiles", "compiles, upstream rejects", "both reject"],
			compared.map((compiler) => {
				const all = checks[compiler.key].flat();
				const count = (status) => String(all.filter((each) => each.status === status).length);
				return [compiler.name, compiler.reference, String(all.length), count("identical"), count("differs"), count("error"), count("accepted"), count("rejected")];
			}),
		),
		"",
	];

	for (const compiler of compared) {
		inputs.forEach((input, index) => {
			for (const status of ["differs", "error", "accepted"]) {
				const matching = checks[compiler.key][index].filter((each) => each.status === status);
				if (matching.length === 0) continue;
				const example = matching[0].message ? ` First: ${matching[0].message.slice(0, 200)}` : "";
				parts.push(`- ${compiler.name}, ${input.name}: ${matching.length} ${status}.${example}`);
			}
		});
	}

	for (const compiler of shipped) {
		const rejected = inputs
			.map((input, index) => ({ input, count: checks[compiler.key][index].filter((each) => each.status === "rejected").length }))
			.filter(({ count }) => count > 0);
		if (rejected.length > 0) parts.push(`- ${compiler.name}, rejects: ${rejected.map(({ input, count }) => (input.batch ? `${count} of ${input.name}` : input.name)).join(", ")}.`);
	}

	const size = (input) => `${(input.bytes / 1024).toFixed(1)} KiB${input.batch ? `, ${input.scripts} scripts` : ""}`;

	for (const mode of Modes) {
		const value = (key, name) => {
			const samples = times[mode.name][key][name];
			return samples ? median(samples) : null;
		};
		const common = inputs.filter((input) => compilers.every((compiler) => value(compiler.key, input.name) !== null));
		const commonFiles = common.filter((input) => !input.batch);

		parts.push(
			"",
			`### ${mode.name}`,
			"",
			table(
				["input", "size", `native luau-compile ${Releases.host}`, ...compilers.map((compiler) => compiler.name)],
				[
					...inputs.map((input) => [
						input.name,
						size(input),
						native[input.name] ? milliseconds(median(native[input.name])) : "-",
						...compilers.map((compiler) => {
							const each = value(compiler.key, input.name);
							return each === null ? "**fail**" : milliseconds(each);
						}),
					]),
					["load and first compile", "-", "-", ...compilers.map((compiler) => (loads[mode.name][compiler.key].length ? milliseconds(median(loads[mode.name][compiler.key])) : "**fail**"))],
					[
						`**time relative to ours**, geomean of the ${common.length} inputs all compile`,
						"-",
						ratio(commonFiles.map((input) => median(native[input.name]) / value("ours", input.name))) + ` (${commonFiles.length} files)`,
						...compilers.map((compiler) => ratio(common.map((input) => value(compiler.key, input.name) / value("ours", input.name)))),
					],
				],
			),
			"",
			`Round-to-round spread: ${spread(Object.values(times[mode.name]).flatMap((each) => Object.values(each)))}.`,
		);
	}

	const dropped = inputs.filter((input) => input.dropped > 0);
	if (dropped.length > 0) {
		parts.push("", `Scripts left out of batch timing because some compiler rejects them: ${dropped.map((input) => `${input.name} ${input.dropped}`).join(", ")}.`);
	}
	if (data.failures.length > 0) parts.push("", "Failures while timing:", "", ...data.failures.map((failure) => `- ${failure}`));

	return parts.join("\n");
}

function execution(data) {
	const { engines, workloads, expected, results } = data;
	const referenced = workloads.filter((name) => expected[name] !== null);
	const passed = (mode, key, name) => results[mode][key][name].failure === undefined;
	const time = (mode, key, name) => median(results[mode][key][name].times);
	const common = referenced.filter((name) => Modes.every((mode) => engines.every((engine) => passed(mode.name, engine.key, name))));
	const [interpreted, codegen] = Modes.map((mode) => mode.name);
	// stock and LuauCeption are the real Luau VM, so the question does not apply to them
	const interpreters = engines.filter((engine) => !["stock", "luauception"].includes(engine.key));
	const named = (fuses) => interpreters.filter((engine) => (engine.fuses === true) === fuses).map((engine) => engine.name).join(", ");

	const parts = [
		"## Execution speed",
		"",
		`${data.rounds} rounds, one process per workload, VM, mode and round. Every VM except stock runs the same bytecode, from upstream Luau ${Releases.shared} at -O2 -g1; stock compiles the source itself with ${Releases.host}.`,
		"",
		`Superinstructions (several instructions fused into one handler) are used by ${named(true)} and not by ${named(false)}.`,
		"",
		"### Correctness",
		"",
		table(
			["VM", "mode", "pass", "wrong result", "error", "crash", "timeout", "workloads"],
			engines.flatMap((engine) =>
				Modes.map((mode) => {
					const count = (kind) => String(referenced.filter((name) => results[mode.name][engine.key][name].failure === kind).length);
					return [engine.name, mode.name, count(undefined), count("wrong result"), count("error"), count("crash"), count("timeout"), String(referenced.length)];
				}),
			),
		),
		"",
	];

	const unreferenced = workloads.filter((name) => expected[name] === null);
	if (unreferenced.length > 0) parts.push(`Excluded because the stock VM itself fails them: ${unreferenced.join(", ")}.`, "");

	for (const engine of engines) {
		// failures that differ only in numbers form one group, and a workload failing in both modes is listed once
		const groups = new Map();
		for (const mode of Modes) {
			for (const name of referenced) {
				const result = results[mode.name][engine.key][name];
				if (!result.failure) continue;
				const kind = `${result.failure}: ${result.message.replace(/\d+/g, "N").slice(0, 320)}`;
				if (!groups.has(kind)) groups.set(kind, { example: `${result.failure}: ${result.message.slice(0, 320)}`, names: new Set() });
				groups.get(kind).names.add(name);
			}
		}
		for (const { example, names } of groups.values()) {
			parts.push(`- ${engine.name}, ${names.size}x ${example.replace(/\|/g, "/")} (${listed([...names])})`);
		}
	}

	const slowdown = (mode, referenceMode, engine, names) => ratio(names.map((name) => time(mode, engine.key, name) / time(referenceMode, "stock", name)));

	parts.push(
		"",
		"### Speed",
		"",
		`Geometric mean over the ${common.length} workloads that every VM passes in both modes. Slowdown is time divided by the stock VM's time; lower is better.`,
		"",
		table(
			["VM", "interpreted, vs stock interpreted", "codegen, vs stock codegen", "codegen, vs stock interpreted", "own gain from codegen"],
			engines.map((engine) => [
				engine.name,
				slowdown(interpreted, interpreted, engine, common),
				slowdown(codegen, codegen, engine, common),
				slowdown(codegen, interpreted, engine, common),
				ratio(common.map((name) => time(interpreted, engine.key, name) / time(codegen, engine.key, name))),
			]),
		),
	);

	const categories = [...new Set(common.map((name) => name.split("/")[0]))];
	for (const mode of Modes) {
		parts.push(
			"",
			`Slowdown against the stock VM per category, ${mode.name}:`,
			"",
			table(
				["category", "workloads", ...engines.map((engine) => engine.name)],
				categories.map((category) => {
					const names = common.filter((name) => name.split("/")[0] === category);
					return [category, String(names.length), ...engines.map((engine) => slowdown(mode.name, mode.name, engine, names))];
				}),
			),
		);
	}

	parts.push("", `Round-to-round spread: ${spread(Modes.flatMap((mode) => engines.flatMap((engine) => Object.values(results[mode.name][engine.key]).map((each) => each.times ?? []))))}.`);

	for (const mode of Modes) {
		parts.push(
			"",
			`<details><summary>Milliseconds per workload, ${mode.name}</summary>`,
			"",
			table(
				["workload", ...engines.map((engine) => engine.name)],
				workloads.map((name) => [
					name,
					...engines.map((engine) => (passed(mode.name, engine.key, name) ? milliseconds(time(mode.name, engine.key, name)) : `**${results[mode.name][engine.key][name].failure}**`)),
				]),
			),
			"",
			"</details>",
		);
	}

	return parts.join("\n");
}

export function render(context, compileData, executionData) {
	const sections = [header(context)];
	if (compileData) sections.push(compilation(compileData));
	if (executionData) sections.push(execution(executionData));
	return `${sections.join("\n\n")}\n`;
}
