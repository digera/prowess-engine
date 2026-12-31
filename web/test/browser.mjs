// Plays the site in a real Chrome and looks at what comes out. First .\build.ps1 web or ./build.sh web, then:
//
//   node web/test/browser.mjs                 every check there is
//   node web/test/browser.mjs state brawl     what the scene says of itself after some seconds, as `state` does in a play. --seconds=3
//   node web/test/browser.mjs shot bowl ...   pictures of these scenes in shots/, and how long one takes
//
//   --window        a window that one can see, and no headless Chrome
//   --size=1600x900
//   --site=8871 --tools=9331   the ports of the site and of DevTools, if somebody else tests on this machine at the same time
//   CHROME=...      where Chrome is, if it is not found
//
// Other scripts can use it, too: import { browse } from "./browser.mjs", and see `shots` below for how. It needs Node 22 and nothing else:
// Chrome is told what to do over the DevTools protocol.
import { spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const PLACES = [process.env.CHROME, "C:/Program Files/Google/Chrome/Application/chrome.exe", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/usr/bin/google-chrome", "/usr/bin/chromium"];
// What the command line says after --name=. For the other scripts as well.
export const option = (name, other) => process.argv.find((a) => a.startsWith(`--${name}=`))?.slice(name.length + 3) ?? other;
export const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

// A page without a window still takes hold of the real mouse of whoever sits at the machine, and keeps it in a square that nobody can see. So
// there the lock is only played: the page is told that it has the mouse, and gets its moves from us anyway.
const NO_REAL_LOCK = `(() => {
	let held = null;
	const now = (what) => { if (held === what) return; held = what; queueMicrotask(() => document.dispatchEvent(new Event("pointerlockchange"))); };
	Object.defineProperty(Document.prototype, "pointerLockElement", { configurable: true, get: () => held });
	Element.prototype.requestPointerLock = function () { now(this); return Promise.resolve(); };
	Document.prototype.exitPointerLock = () => now(null);
	addEventListener("keydown", (e) => { if (e.code === "Escape") now(null); }, true);
})();`;

async function until(what, ms, ask) {
	for (const end = Date.now() + ms; Date.now() < end; await sleep(50)) {
		const got = await ask();
		if (got) return got;
	}
	throw new Error(`waited ${ms / 1000} s in vain for ${what}`);
}

// Starts the server and Chrome, both with an empty memory. nth: 0 for the first browser, 1 for the next, so that each has ports of its own.
export async function browse({ nth = 0, size = [1600, 900], window = false, more = [] } = {}) {
	const site = Number(option("site", 8871)) + 2 * nth, tools = Number(option("tools", 9331)) + 2 * nth;
	const exe = PLACES.find((p) => p && existsSync(p));
	if (!exe) throw new Error("there is no Chrome here. Say where it is: CHROME=...");
	const server = spawn(process.execPath, [join(HERE, "../serve.mjs"), String(site)], { stdio: ["ignore", "ignore", "inherit"] });
	const profile = await mkdtemp(join(process.env.PROWESS_TMP ?? tmpdir(), "prowess-chrome-"));
	const chrome = spawn(exe, [`--remote-debugging-port=${tools}`, `--user-data-dir=${profile}`, `--window-size=${size}`, "--no-first-run", "--no-default-browser-check", "--mute-audio", "--force-device-scale-factor=1", ...(window ? [] : ["--headless=new"]), ...more, "about:blank"], { stdio: "ignore" });
	// whatever becomes of the script, nothing of it stays behind
	const kill = () => { chrome.kill(); server.kill(); };
	process.once("exit", kill);
	for (const how of ["SIGINT", "SIGTERM", "SIGHUP"]) process.once(how, () => process.exit(1));
	const pages = [];
	const all = {
		at: option("live", `http://127.0.0.1:${site}/`), // --live=https://...: the site as it is in public
		async stop() {
			for (const p of pages) p.leave();
			chrome.kill();
			server.kill();
			await Promise.race([new Promise((done) => chrome.once("exit", done)), sleep(3000)]);
			// Chrome lets go of its files a little after it is gone
			await rm(profile, { recursive: true, force: true, maxRetries: 20, retryDelay: 250 }).catch(() => {});
		},
		// before: a script that runs in the page before its own do
		async open(url = "", before = "") {
			const [{ webSocketDebuggerUrl }] = [await (await fetch(`http://127.0.0.1:${tools}/json/new?about:blank`, { method: "PUT" })).json()];
			const page = await talk(webSocketDebuggerUrl);
			pages.push(page);
			await Promise.all(["Page.enable", "Runtime.enable", "Log.enable"].map((m) => page.send(m)));
			if (!window) await page.send("Emulation.setDeviceMetricsOverride", { width: size[0], height: size[1], deviceScaleFactor: 1, mobile: false });
			if (!window) {
				await page.send("Emulation.setFocusEmulationEnabled", { enabled: true }); // the page thinks that somebody is there
				await page.send("Page.addScriptToEvaluateOnNewDocument", { source: NO_REAL_LOCK });
			}
			if (before) await page.send("Page.addScriptToEvaluateOnNewDocument", { source: before });
			await page.send("Page.navigate", { url: all.at + url });
			await page.send("Page.bringToFront"); // else it may not have the mouse for itself
			return page;
		},
	};
	try {
		await until("Chrome", 15000, () => fetch(`http://127.0.0.1:${tools}/json/version`).then((r) => r.ok, () => false));
		await until("the server", 5000, () => fetch(all.at).then((r) => r.ok, () => false));
	} catch (why) {
		await all.stop();
		throw why;
	}
	return all;
}

const KEYS = { Space: [" ", 32], Escape: ["Escape", 27], Enter: ["Enter", 13], Tab: ["Tab", 9], F3: ["F3", 114], ShiftLeft: ["Shift", 16], ArrowUp: ["ArrowUp", 38], ArrowDown: ["ArrowDown", 40], ArrowLeft: ["ArrowLeft", 37], ArrowRight: ["ArrowRight", 39] };

async function talk(url) {
	const wire = new WebSocket(url);
	await new Promise((done, fail) => { wire.onopen = done; wire.onerror = fail; });
	const waiting = new Map();
	let count = 0;
	const page = {
		errors: [], // what the console complained of
		said: [], // and all it said
		leave: () => wire.close(),
		send: (method, params = {}) => new Promise((done, fail) => {
			waiting.set(++count, { done, fail, method });
			wire.send(JSON.stringify({ id: count, method, params }));
		}),
		// The value of an expression in the page. As if it came from a click, so that it may do what only clicks may
		async ask(expression) {
			const { result, exceptionDetails } = await page.send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true, userGesture: true });
			if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
			return result.value;
		},
		told: () => page.ask("window.prowess?.told()"),
		// Until there is a picture, or an apology
		async ready(ms = 90000) {
			await until("the first picture", ms, () => page.ask("window.prowess?.told().looked > 2 || !document.getElementById('sorry')?.hidden"));
			const why = await page.ask("document.getElementById('sorry').hidden ? '' : document.getElementById('sorry').innerText");
			if (why) throw new Error(`the page is sorry: ${why.replace(/\s+/g, " ")}\n${page.errors.join("\n")}`);
			return page.told();
		},
		until: (expression, ms = 5000) => until(expression, ms, () => page.ask(expression)),
		async shot(path) {
			const { data } = await page.send("Page.captureScreenshot", { format: "png" });
			await mkdir(dirname(resolve(path)), { recursive: true });
			await writeFile(path, Buffer.from(data, "base64"));
			return path;
		},
		key(code, down) {
			const [key, number] = KEYS[code] ?? [code.replace(/^Key/, "").toLowerCase(), code.charCodeAt(code.length - 1)];
			return page.send("Input.dispatchKeyEvent", { type: down ? "keyDown" : "keyUp", code, key, windowsVirtualKeyCode: number, ...(down && (key.length === 1 || code === "Enter") ? { text: code === "Enter" ? "\r" : key } : {}) });
		},
		async press(code, ms = 60) {
			await page.key(code, true);
			await sleep(ms);
			await page.key(code, false);
		},
		// what: mousePressed, mouseReleased, mouseMoved. button: left, middle, right, none
		mouse: (what, x, y, button = "none", buttons = 0) => page.send("Input.dispatchMouseEvent", { type: what, x, y, button, buttons, clickCount: what === "mouseMoved" ? 0 : 1 }),
		async click(x, y, button = "left") {
			await page.mouse("mouseMoved", x, y);
			await page.mouse("mousePressed", x, y, button, 1);
			await page.mouse("mouseReleased", x, y, button, 0);
		},
		front: () => page.send("Page.bringToFront"),
	};
	wire.onmessage = ({ data }) => {
		const { id, method, params, result, error } = JSON.parse(data);
		if (id) {
			const { done, fail, method: asked } = waiting.get(id);
			waiting.delete(id);
			return error ? fail(new Error(`${asked}: ${error.message}`)) : done(result);
		}
		if (method === "Runtime.consoleAPICalled") {
			const text = params.args.map((a) => a.value ?? a.description).join(" ");
			page.said.push(`${params.type}: ${text}`);
			if (params.type === "error" || params.type === "assert") page.errors.push(text);
		} else if (method === "Runtime.exceptionThrown") page.errors.push(params.exceptionDetails.exception?.description ?? params.exceptionDetails.text);
		else if (method === "Log.entryAdded" && params.entry.level === "error") page.errors.push(`${params.entry.text} ${params.entry.url ?? ""}`);
	};
	return page;
}

// How long a picture takes: on the GPU, and from one to the next.
export async function pace(page, seconds = 3) {
	return page.ask(`new Promise(done => {
		const gaps = [], ms = []; let last = 0; const end = performance.now() + ${seconds * 1000};
		requestAnimationFrame(function each(now) {
			if (last) gaps.push(now - last), ms.push(prowess.told().ms);
			last = now;
			if (now < end) return requestAnimationFrame(each);
			const mid = v => v.sort((a, b) => a - b)[v.length >> 1];
			done({ pictures: gaps.length, gap: mid(gaps), worst: gaps.at(-1), gpu: mid(ms) });
		});
	})`);
}

// ---- run by itself

async function shots(chrome, scenes) {
	for (const name of scenes) {
		const page = await chrome.open(`?scene=${name}&care=7`);
		const { compiled, card } = await page.ready();
		await page.until("prowess.told().tick >= 240", 20000);
		const path = await page.shot(`shots/web_${name}.png`);
		const { gap, worst, gpu } = await pace(page);
		console.log(`${page.errors.length ? "FAIL" : "ok  "}  shot  ${name.padEnd(8)} ${card}: compiled in ${(compiled / 1000).toFixed(1)} s, ${gpu.toFixed(1)} ms a picture on the GPU, ${gap.toFixed(1)} ms from one to the next, ${worst.toFixed(0)} at worst  ${path}`);
		for (const e of page.errors) console.log("      " + e);
		await page.send("Page.close").catch(() => {});
	}
}

async function checks(chrome, size) {
	let bad = 0;
	const check = async (name, what) => {
		try {
			console.log(`ok    web   ${name.padEnd(8)} ${await what()}`);
		} catch (why) {
			bad++;
			console.log(`FAIL  web   ${name.padEnd(8)} ${why.message}`);
		}
	};
	const must = (yes, text) => { if (!yes) throw new Error(text); };

	const page = await chrome.open("?scene=bowl");
	await check("start", async () => {
		const { compiled, card } = await page.ready();
		must(!page.errors.length, page.errors.join("\n"));
		return `${card}, compiled in ${(compiled / 1000).toFixed(1)} s`;
	});
	await check("keys", async () => {
		await page.key("KeyW", true);
		await page.until("prowess.told().held & (1 << 6)"); // world.Act.Forth
		await page.ask("dispatchEvent(new Event('blur'))");
		await page.until("prowess.told().held === 0");
		await page.key("KeyW", false);
		await page.mouse("mouseMoved", 800, 0);
		await page.until("Math.abs(prowess.told().y - 1) < 0.01 && Math.abs(prowess.told().x) < 0.01");
		return "a key is held, and let go when the page is left; the cursor is where the mouse is";
	});
	await check("sound", async () => {
		await page.click(800, 450);
		await page.until("prowess.told().sound === 'running'");
		const made = () => page.ask("prowess.told().made");
		const before = await made();
		await sleep(1000);
		const rate = (await made()) - before;
		must(rate > 40000 && rate < 60000, `${rate} samples in a second`);
		// what comes out at the other end while silver falls into the bowl
		await page.press("KeyR");
		await sleep(1500);
		const heard = () => page.ask(`new Promise(done => {
			const { card, speaker } = prowess.sound, ear = new AnalyserNode(card, { fftSize: 32768 });
			speaker.connect(ear);
			setTimeout(() => {
				const all = new Float32Array(32768);
				ear.getFloatTimeDomainData(all);
				speaker.disconnect(ear);
				done({ loud: Math.max(...all.map(Math.abs)), gaps: [...all].filter((v, i) => i > 8 && all.slice(i - 8, i + 1).every((v) => v === 0)).length });
			}, 900);
		})`);
		const { loud, gaps } = await heard();
		must(loud > 0.01, `it is silent: ${loud}`);
		must(gaps < 100, `${gaps} samples were not there in time`);
		await page.press("KeyM");
		await sleep(300);
		const still = await heard();
		await page.press("KeyM");
		must(still.loud < 1e-4, `muted, and still ${still.loud}`);
		return `begins with the first press, ${rate} samples in a second, at most ${loud.toFixed(2)} loud without a gap; M mutes`;
	});
	await check("hidden", async () => {
		await page.send("Emulation.setFocusEmulationEnabled", { enabled: false }); // or it is never hidden
		const other = await chrome.open("beat.js"); // anything, in front of it
		await other.front();
		await page.until("document.hidden");
		const a = await page.told();
		await sleep(5000);
		const b = await page.told();
		await page.front();
		await other.send("Page.close").catch(() => {});
		const hz = (b.tick - a.tick) / 5;
		must(b.looked - a.looked < 3, `it was drawn ${b.looked - a.looked} times while nobody could see it`);
		must(hz > 110 && hz < 130, `${hz.toFixed(0)} ticks a second while hidden`);
		return `${hz.toFixed(0)} ticks a second while hidden, in ${b.blind - a.blind} turns without a picture`;
	});
	await check("wire", async () => {
		const [host, guest] = [await chrome.open("?scene=blank&wire=loop&room=test"), null];
		await host.ready();
		await host.until("prowess.told().role === 1");
		const other = await chrome.open("?scene=blank&wire=loop&room=test");
		await other.ready();
		await other.until("prowess.told().role === 2");
		const before = [(await host.told()).got, (await other.told()).got];
		await other.ask("for (let i = 0; i < 50; i++) prowess.post(1, false, new Uint8Array(1100).fill(i))");
		await host.until(`prowess.told().got === ${before[0] + 50}`);
		await host.ask("for (let i = 0; i < 20; i++) prowess.post(0, true, new Uint8Array(100))"); // hidden, and still it answers
		await other.until(`prowess.told().got === ${before[1] + 20}`);
		await other.ask("location.href = 'about:blank'");
		await host.until(`prowess.told().got === ${before[0] + 51}`); // that he left
		for (const p of [host, other]) await p.send("Page.close").catch(() => {});
		return "host and guest find each other, 50 letters there and 20 back, and the host hears that he left";
	});
	await check("mouse", async () => {
		const own = await chrome.open("?wire=loop&room=mouse"); // what begins by itself, and with nobody in it from outside
		await own.ready();
		if (await own.ask("document.getElementById('play').hidden")) return "SKIP: the first scene does not grab it";
		const [x, y] = [size[0] / 2, size[1] / 3], half = size[1] / 2;
		await own.click(x, y);
		await own.until("document.pointerLockElement && document.getElementById('play').hidden");
		must(!((await own.told()).held & 1), "the click that began it was a blow already");
		const a = await own.told();
		for (let i = 1; i <= 10; i++) await own.mouse("mouseMoved", x + i * 20, y + i * 5);
		const b = await own.told();
		must(Math.abs(b.x - a.x - 200 / half) < 0.02 && Math.abs(b.y - a.y + 50 / half) < 0.02, `it went ${b.x - a.x}, ${b.y - a.y}`);
		await own.key("KeyW", true);
		await own.ask("document.exitPointerLock()");
		await own.until("prowess.told().held === 0 && !document.getElementById('play').hidden");
		await own.key("KeyW", false);
		must(!own.errors.length, own.errors.join("\n"));
		await own.send("Page.close").catch(() => {});
		return "a click takes it, it goes as far as the hand, and when it is free again all keys are let go";
	});
	await check("sorry", async () => {
		const cases = {
			"no WebGPU": "Object.defineProperty(navigator, 'gpu', { value: undefined })",
			"no card": "navigator.gpu.requestAdapter = async () => null",
			"card lost": `const ask = GPUAdapter.prototype.requestDevice;
				GPUAdapter.prototype.requestDevice = async function (...a) {
					const d = await ask.apply(this, a);
					Object.defineProperty(d, "lost", { value: new Promise((r) => setTimeout(r, 500, { reason: "unknown", message: "a test" })) });
					return d;
				}`,
		};
		const said = [];
		for (const [name, script] of Object.entries(cases)) {
			const sad = await chrome.open("?scene=blank", script);
			await sad.until("!document.getElementById('sorry').hidden", 10000);
			said.push(`${name}: "${await sad.ask("document.querySelector('#sorry h1').textContent")}"`);
			if (said.length === 1) await sad.shot("shots/web_sorry.png");
			await sad.send("Page.close").catch(() => {});
		}
		return said.join(", ");
	});
	await check("quiet", async () => {
		must(!page.errors.length, page.errors.join("\n"));
		return "nothing in the console";
	});
	return bad;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
	const words = process.argv.slice(2).filter((a) => !a.startsWith("--"));
	const size = option("size", "1600x900").split("x").map(Number);
	const chrome = await browse({ window: process.argv.includes("--window"), size });
	let bad = 0;
	try {
		if (words[0] === "state") {
			const page = await chrome.open(`?scene=${words[1] ?? "brawl"}&care=1`);
			await page.ready();
			await sleep(Number(option("seconds", 3)) * 1000);
			console.log(await page.ask("window.prowess.state()"), await page.told());
		} else if (words[0] === "shot") await shots(chrome, words.length > 1 ? words.slice(1) : ["bowl", "ocean", "blank"]);
		else bad = await checks(chrome, size);
	} finally {
		await chrome.stop();
	}
	process.exit(bad ? 1 : 0);
}
