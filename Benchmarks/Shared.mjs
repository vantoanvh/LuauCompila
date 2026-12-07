// Paths and small helpers shared by the setup, the two benchmarks and the report.
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

export const Root = path.dirname(fileURLToPath(import.meta.url));
export const Repository = path.dirname(Root);
export const Work = path.join(Root, ".work");
export const Rivals = path.join(Root, "Rivals");

export const Modes = [
	{ name: "interpreted", flags: ["-O2"] },
	{ name: "codegen", flags: ["-O2", "--codegen"] },
];

export function write(file, content) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, content);
}

// a Luau string literal holding exactly these bytes
export function literal(value) {
	let text = "";
	for (const byte of Buffer.from(value)) {
		if (byte === 10) text += "\\n";
		else if (byte < 32 || byte > 126 || byte === 34 || byte === 92) text += "\\" + String(byte).padStart(3, "0");
		else text += String.fromCharCode(byte);
	}
	return `"${text}"`;
}

export function run(command, args, options = {}) {
	return spawnSync(command, args, { maxBuffer: 1 << 28, ...options });
}

// output of a command that must succeed
export function check(command, args, options = {}) {
	const result = run(command, args, options);
	if (result.error || result.status !== 0) {
		const detail = result.error?.message ?? `exit ${result.status}: ${String(result.stderr ?? "").trim().slice(-2000)}`;
		throw new Error(`${command} ${args.join(" ")} failed: ${detail}`);
	}
	return result.stdout;
}

// error messages carry absolute paths of this checkout, which must not end up in the results
export function sanitize(text) {
	return text.split(`${Repository.replaceAll("\\", "/")}/`).join("").split(`${Repository}${path.sep}`).join("");
}

export function median(values) {
	const sorted = [...values].sort((a, b) => a - b);
	return (sorted[(sorted.length - 1) >> 1] + sorted[sorted.length >> 1]) / 2;
}

export function geomean(values) {
	return Math.exp(values.reduce((sum, value) => sum + Math.log(value), 0) / values.length);
}

// rotates the order every turn and reverses it every other turn, so no subject always runs after the same one
export function alternate(items, turn) {
	const shift = turn % items.length;
	const rotated = items.slice(shift).concat(items.slice(0, shift));
	return turn % 2 === 0 ? rotated : rotated.reverse();
}

// whether a name is selected by the `--filter` substrings
export function selected(name, filter) {
	return filter.length === 0 || filter.some((part) => name.includes(part));
}
