// Downloads the pinned upstream Luau releases and rivals into Rivals/, and builds LuauCeption.
// Everything already present at its pin is kept. A rival that cannot be fetched or built is reported, not fatal.
import fs from "node:fs";
import path from "node:path";
import { Rivals, check, run, write } from "./Shared.mjs";

export const Releases = {
	host: "0.750", // runs every benchmark, and is the version our compiler and Ouro's target
	shared: "0.718", // compiles the bytecode every VM runs; LuauCeption's version, and the version 9 Finu reads
};

export const Repositories = {
	ouro: { url: "https://github.com/kohltastrophe/ouro", commit: "2e4090d27b8335fecadc4da9de8e547a8a70cbf0" },
	fiu: { url: "https://github.com/rce-incorporated/Fiu", commit: "fa1983d39f11f2b650b871d7a2d4e3b4c3e4ef2b" },
	finu: { url: "https://github.com/SovereignSatellite/Fin", commit: "7ff8432c8f797947a3494d503ff17c098f4bbb0f" },
	luauception: { url: "https://github.com/RadiatedExodus/LuauCeption", commit: "896e739c3c8df4144ab157cb693d66a34af4f7a9" },
};

export const SpiderCommit = "a75f8a13dd12d63bf11fc2435e76117490660a80";

// newer emscripten headers no longer declare malloc and friends transitively
const CompileFlags = "-include stdlib.h";
// keeps the import and export names the wrapper uses; unlike -g it leaves WebAssembly optimization complete
const LinkFlags = "-sDECLARE_ASM_MODULE_EXPORTS=0";

const Executable = process.platform === "win32" ? ".exe" : "";

export function release(version) {
	const directory = path.join(Rivals, "luau", version);
	return { luau: path.join(directory, `luau${Executable}`), compile: path.join(directory, `luau-compile${Executable}`) };
}

async function fetchRelease(version) {
	const tools = release(version);
	if (fs.existsSync(tools.luau) && fs.existsSync(tools.compile)) return;

	const platform = { win32: "windows", linux: "ubuntu", darwin: "macos" }[process.platform];
	const response = await fetch(`https://github.com/luau-lang/luau/releases/download/${version}/luau-${platform}.zip`);
	if (!response.ok) throw new Error(`downloading Luau ${version} failed: HTTP ${response.status}`);

	const directory = path.dirname(tools.luau);
	const archive = path.join(Rivals, "luau", `${version}.zip`);
	write(archive, Buffer.from(await response.arrayBuffer()));
	fs.mkdirSync(directory, { recursive: true });

	if (process.platform === "linux") {
		check("unzip", ["-o", "-q", archive, "-d", directory]);
	} else {
		// the system tar reads zip archives; a GNU tar earlier on PATH does not
		const tar = process.platform === "win32" ? path.join(process.env.SystemRoot, "System32", "tar.exe") : "tar";
		check(tar, ["-xf", archive, "-C", directory]);
	}

	fs.rmSync(archive);
	if (process.platform !== "win32") {
		fs.chmodSync(tools.luau, 0o755);
		fs.chmodSync(tools.compile, 0o755);
	}
}

function fetchRepository(name) {
	const { url, commit } = Repositories[name];
	const directory = path.join(Rivals, name);

	if (fs.existsSync(directory)) {
		if (String(check("git", ["-C", directory, "rev-parse", "HEAD"])).trim() === commit) return directory;
		fs.rmSync(directory, { recursive: true, force: true });
	}

	const partial = `${directory}.partial`;
	fs.rmSync(partial, { recursive: true, force: true });
	fs.mkdirSync(partial, { recursive: true });
	check("git", ["-C", partial, "init", "-q"]);
	check("git", ["-C", partial, "fetch", "-q", "--depth", "1", url, commit]);
	check("git", ["-C", partial, "-c", "core.autocrlf=false", "checkout", "-q", "FETCH_HEAD"]);
	fs.renameSync(partial, directory);
	return directory;
}

// C++ Luau -> WebAssembly (emscripten) -> Luau (Spider), assembled in the layout LuauCeption's wrapper expects
function buildLuauCeption() {
	const source = fetchRepository("luauception");
	const build = path.join(Rivals, "luauception-build");
	const output = path.join(Rivals, "luauception-module");
	const stamp = path.join(output, "BUILD");
	const key = `${Repositories.luauception.commit} ${CompileFlags} ${LinkFlags} spider -O3`;

	if (fs.existsSync(stamp) && fs.readFileSync(stamp, "utf8") === key) return;

	check("spider-cli", ["--version"]);
	check("git", ["-C", source, "-c", "core.autocrlf=false", "submodule", "update", "--init", "--depth", "1", "extern/luau"]);
	fs.rmSync(build, { recursive: true, force: true });
	fs.rmSync(output, { recursive: true, force: true });

	// emcmake is a batch file on Windows, which needs a shell
	check(`emcmake cmake -S "${source}" -B "${build}" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DCMAKE_CXX_FLAGS=${CompileFlags}" -DCMAKE_EXE_LINKER_FLAGS=${LinkFlags}`, [], { shell: true });
	check("cmake", ["--build", build, "--target", "Luau.LuauCeption.Compiler", "Luau.LuauCeption.VM"]);
	fs.cpSync(path.join(source, "src", "luau_entrypoint"), output, { recursive: true });

	for (const part of ["Compiler", "VM"]) {
		const generated = check("spider-cli", ["compile", "-O", "3", path.join(build, `Luau.LuauCeption.${part}.wasm`)]);
		const adapt = 'return require("../../../Driver/SpiderAdapter")(function(Import)\n\trt_import = Import\n\tmodule(nil)\n\treturn rt_export_map\nend)\n';
		write(path.join(output, "Modules", `${part}Module.luau`), `--!nocheck\n${generated}\n${adapt}`);
	}

	write(stamp, key);
}

function version(command) {
	const result = run(`${command} --version`, [], { shell: true });
	return result.status === 0 ? String(result.stdout).split(/\r?\n/)[0].trim() : "not found";
}

// fetches and builds the wanted rivals; returns which of them cannot be used, and why
export async function setup(wanted) {
	for (const each of Object.values(Releases)) await fetchRelease(each);

	const unavailable = {};
	const steps = {
		ouro: () => fetchRepository("ouro"),
		fiu: () => fetchRepository("fiu"),
		finu: () => fetchRepository("finu"),
		luauception: buildLuauCeption,
	};

	for (const [name, step] of Object.entries(steps)) {
		// Fiu's source is also a compile benchmark input, so the inputs do not depend on the selection
		if (!wanted.includes(name) && name !== "fiu") continue;

		try {
			step();
		} catch (error) {
			unavailable[name] = error.message;
			console.error(`${name} unavailable: ${error.message}`);
		}
	}

	return { unavailable, tools: { emcc: version("emcc"), spider: version("spider-cli") } };
}
