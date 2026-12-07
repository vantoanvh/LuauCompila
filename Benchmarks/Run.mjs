// Entry point: node Benchmarks/Run.mjs [--rivals ouro,fiu,finu,luauception] [--only compile|execute]
// [--filter A,B] [--rounds N] [--setup-only]
//
// Sets up what is missing, runs both benchmarks and writes Benchmarks/RESULTS.md. A run against some of the rivals
// writes RESULTS-<rivals>.md. A partial run (--only or --filter) writes .work/RESULTS.md, so it never replaces results.
import fs from "node:fs";
import path from "node:path";
import { parseArgs } from "node:util";
import { compile } from "./Compilation.mjs";
import { execute } from "./Execution.mjs";
import { render } from "./Report.mjs";
import { Repositories, setup } from "./Setup.mjs";
import { Root, Work, write } from "./Shared.mjs";

const { values } = parseArgs({
	options: {
		rivals: { type: "string" },
		only: { type: "string" },
		filter: { type: "string" },
		rounds: { type: "string", default: "5" },
		"setup-only": { type: "boolean" },
	},
});

const known = Object.keys(Repositories);
const wanted = values.rivals?.split(",") ?? known;
const rounds = Number(values.rounds);
if (!wanted.every((name) => known.includes(name))) throw new Error(`--rivals takes a list of ${known.join(", ")}`);
if (!Number.isInteger(rounds) || rounds < 1) throw new Error("--rounds takes a positive integer");
if (![undefined, "compile", "execute"].includes(values.only)) throw new Error("--only takes compile or execute");

const { unavailable, tools } = await setup(wanted);

if (!values["setup-only"]) {
	fs.rmSync(Work, { recursive: true, force: true });

	const rivals = wanted.filter((name) => !(name in unavailable));
	const options = { rivals, rounds, filter: values.filter?.split(",") ?? [] };
	const context = {
		wanted,
		unavailable,
		tools,
		date: new Date().toISOString().slice(0, 10),
		command: ["node Benchmarks/Run.mjs", ...process.argv.slice(2)].join(" "),
	};

	const compileData = values.only === "execute" ? null : compile(options);
	if (compileData) write(path.join(Work, "Compilation.json"), JSON.stringify(compileData));

	const executionData = values.only === "compile" ? null : execute(options);
	if (executionData) write(path.join(Work, "Execution.json"), JSON.stringify(executionData));

	const partial = values.only !== undefined || values.filter !== undefined;
	const name = values.rivals === undefined || partial ? "RESULTS.md" : `RESULTS-${wanted.join("-")}.md`;
	const output = path.join(partial ? Work : Root, name);
	write(output, render(context, compileData, executionData));
	console.log(`wrote ${output}`);
}
