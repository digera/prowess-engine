// The page. It opens the graphics card and the game, calls the game sixty times a second or as often as the screen likes, and tells it what the
// player does. What the game itself is, is in src/web/main.odin.
//
//   ?scene=NAME   another scene        ?care=1..7   how finely it is drawn, else it finds out by itself
//   ?seed=N       another chance       ?wire=loop   others are other tabs of this browser: loop.js
//   ?at=N         one tick a picture, and at this one it stands still
import { Sound } from "./sound.js";

const asked = new URLSearchParams(location.search);
const by = (id) => document.getElementById(id);
const canvas = by("picture");
let over = false; // something broke that cannot be mended
let net = null;

function sorry(title, text) {
	if (over) return;
	over = true;
	net?.stop(); // it would go on answering, and the others would wait for a world that stands still
	document.exitPointerLock?.();
	for (const id of ["loading", "note", "invite", "play"]) by(id).hidden = true;
	const box = by("sorry");
	box.querySelector("h1").textContent = title;
	box.querySelector("p").textContent = text;
	box.querySelector("button").onclick = () => location.reload();
	box.hidden = false;
	box.querySelector("button").focus();
}

async function card() {
	if (!isSecureContext) return sorry("This address will not do", "Browsers only hand out the graphics card on pages that begin with https. Try the same address with https in front.");
	if (!navigator.gpu) return sorry("Your browser cannot draw this yet", "The game needs WebGPU. A new Chrome or Edge has it, and so does Safari from version 26 on. Come back with one of those, we will keep a cudgel for you.");
	const adapter = await navigator.gpu.requestAdapter({ powerPreference: "high-performance" }).catch(() => null);
	if (!adapter) return sorry("No graphics card would play along", "Your browser knows WebGPU, but found nothing to draw with. It often helps to turn on \"graphics acceleration\" in the browser's settings, or to bring the graphics driver up to date.");
	const stamps = adapter.features.has("timestamp-query");
	let device;
	try {
		device = await adapter.requestDevice({ requiredFeatures: stamps ? ["timestamp-query"] : [] });
	} catch (why) {
		console.error(why);
		return sorry("The graphics card would not open", "Something else may be keeping it busy. Close a few other tabs or games and try again.");
	}
	let told = 0;
	device.onuncapturederror = ({ error }) => { if (told++ < 6) console.error("[webgpu]", error.message); };
	device.lost.then(({ reason, message }) => {
		if (reason === "destroyed") return;
		console.error("[webgpu] lost:", message);
		sorry("The graphics card dropped the picture", "That happens after a driver update, a long sleep, or when it got too much. Loading the page again brings it back.");
	});
	const { vendor, architecture, device: which, description } = adapter.info ?? {};
	return { device, stamps, name: description || which || [vendor, architecture].filter(Boolean).join(" ") || "WebGPU" };
}

// Who has nothing but a finger cannot swing a cudgel, and is told so before a megabyte is loaded and a card is warmed up for it.
const handless = () => matchMedia("(pointer: coarse)").matches && !matchMedia("(any-pointer: fine)").matches;

async function start() {
	if (handless() && (asked.get("scene") ?? "brawl") === "brawl") return sorry("This wants a mouse and keys", "The cudgel hangs on your mouse, and there is none here. Open the same address on a computer: a friend's invite works there just as well.");
	const memory = new odin.WasmMemoryInterface();
	const webgpu = new odin.WebGPUInterface(memory);
	const entry = webgpu.BindGroupEntry;
	webgpu.BindGroupEntry = function (at) { // "all of it" is a number that wgpu.js rounds up to one more than there is
		const one = entry.call(this, at);
		if (one.resource?.size > Number.MAX_SAFE_INTEGER) delete one.resource.size;
		return one;
	};
	const page = {
		sorry: (at, size) => {
			console.error(memory.loadString(at, size));
			sorry("The picture fell over", "The graphics card did not like what it was given. The browser's console says more.");
		},
		send: (peer, sure, at, size) => net?.send(peer, !!sure, memory.loadBytes(at, size).slice()),
		show: (at, size) => {
			by("note").textContent = memory.loadString(at, size);
			by("note").hidden = !size;
		},
	};
	const imports = { ...odin.setupDefaultImports(memory, null, null), wgpu: webgpu.getInterface(), prowess: page };
	const fetched = fetch("prowess.wasm");
	const [opened, { instance }] = await Promise.all([
		card(),
		// a server that does not know what wasm is still serves the bytes
		WebAssembly.instantiateStreaming(fetched.then((r) => r.clone()), imports).catch(async () => WebAssembly.instantiate(await (await fetched).arrayBuffer(), imports)),
	]);
	if (!opened) return;
	const game = instance.exports;
	memory.setExports(game);
	memory.setMemory(game.memory);
	game._start();

	const box = game.box_at();
	const put = (bytes) => { // into the box; how long it is
		if (typeof bytes === "string") bytes = new TextEncoder().encode(bytes).slice(0, 4096);
		new Uint8Array(game.memory.buffer, box, bytes.length).set(bytes);
		return bytes.length;
	};

	const wants = game.scene_pick(put(asked.get("scene") ?? ""));
	const grabs = !!(wants & 1);
	const wire = asked.get("wire");
	const wired = !!(wants & 2) || wire === "loop";
	by("loading").firstChild.textContent = "Painting the world";
	const slow = setTimeout(() => { by("loading").firstChild.textContent = "Painting the world. The first time takes longest"; }, 4000);

	let wide = 0, high = 0, sized = true;
	const measure = () => {
		const rate = devicePixelRatio || 1;
		[wide, high, sized] = [Math.round(canvas.clientWidth * rate), Math.round(canvas.clientHeight * rate), false];
	};
	measure();
	new ResizeObserver((all) => {
		const exact = all[0].devicePixelContentBoxSize?.[0];
		if (exact) [wide, high, sized] = [exact.inlineSize, exact.blockSize, false];
		else measure();
	}).observe(canvas);

	const began = performance.now();
	game.open(webgpu.devices.create(opened.device), webgpu.surfaces.create(canvas), opened.stamps ? 1 : 0, put(opened.name), Number(asked.get("seed") ?? 1) >>> 0, Number(asked.get("care")) | 0, wired ? 1 : 0);

	const sound = new Sound(game);
	let last = began, drawn = began, ready = 0;
	const still = Number(asked.get("at")); // the tick at which to stand still, for a picture
	const hurry = { looked: 0, blind: 0 }; // how often it went on with a picture, and without

	function go(now, look) {
		if (over) return;
		let passed = Math.max(0, now - last) / 1000;
		if (still) passed = told().tick < still ? 1 / 120 : 0;
		last = Math.max(last, now);
		try {
			if (look && !sized) {
				game.resize(wide, high);
				sized = true;
			}
			if (!game.step(passed, look ? 1 : 0)) return;
			sound.push();
		} catch (why) {
			console.error(why);
			sorry("The game fell over", "That should not happen. Try again, and if it does it again, tell us what the browser's console says.");
			return;
		}
		look ? hurry.looked++ : hurry.blind++;
		if (!ready) begin(now);
	}

	function begin(now) { // the first picture is there
		ready = now - began;
		clearTimeout(slow);
		by("loading").hidden = true;
		hint();
		if (wired) connect();
	}

	requestAnimationFrame(function each(now) {
		requestAnimationFrame(each);
		drawn = performance.now();
		go(now, true);
	});
	new Worker("beat.js").onmessage = () => {
		const now = performance.now();
		if (document.hidden || now - drawn > 100) go(now, false);
	};

	// ---- others

	async function connect() {
		const { Net } = await import(wire === "loop" ? "./loop.js" : "./net.js");
		if (over) return;
		const letter = (peer, kind, sure, size) => game.letter(peer, kind, sure ? 1 : 0, size);
		net = new Net({
			onRole(role, room, link) {
				game.role(role, put(room ?? ""));
				const invite = by("invite");
				invite.hidden = role === 2 || !link;
				invite.textContent = role ? "Copy invite link" : "Start a room of your own";
				invite.onclick = () => role ? copy(link) : location.assign(link);
			},
			onCame: (peer) => letter(peer, 1, true, 0),
			onLeft: (peer) => letter(peer, 2, true, 0),
			onWord: (peer, sure, bytes) => { if (bytes.length <= 1100) letter(peer, 0, sure, put(bytes)); },
			onNote: (text) => game.note(put(text ?? "")), // and from there it comes back to `show`
		});
		addEventListener("pagehide", () => net.stop());
		net.start();
	}

	let copied;
	async function copy(link) {
		const invite = by("invite");
		try {
			await navigator.clipboard.writeText(link);
			invite.textContent = by("copied").textContent = "Copied! Send it to a friend";
		} catch {
			prompt("Send this to a friend:", link);
		}
		invite.blur(); // or the next jump would press it again
		clearTimeout(copied);
		copied = setTimeout(() => { invite.textContent = "Copy invite link"; by("copied").textContent = ""; }, 2500);
	}

	// ---- the player

	const locked = () => document.pointerLockElement === canvas;
	function hint() {
		by("play").hidden = !grabs || !ready || over || locked();
		document.body.classList.toggle("playing", locked());
	}
	// The mouse belongs to whoever sits there. It is taken only when he clicks into a page that he sees and is in, and given back as soon as he
	// is not: a page that nobody sees could still hold it, and he would not know why it does not move.
	const here = () => document.visibilityState === "visible" && document.hasFocus();
	async function lock() {
		if (!here()) return;
		sound.start();
		by("play").blur();
		try {
			await canvas.requestPointerLock({ unadjustedMovement: true }); // as the hand moves it, and not as the desktop likes it
		} catch (why) {
			if (why.name === "NotSupportedError") await canvas.requestPointerLock()?.catch(() => {});
			// else it is too soon after Esc: the hint is still there, and the next click does it
		}
	}
	document.addEventListener("pointerlockchange", () => {
		if (!locked()) game.let_go();
		hint();
	});
	by("play").onclick = lock;

	const half = () => Math.max(canvas.clientHeight, 1) / 2;
	addEventListener("mousemove", (e) => {
		if (grabs) {
			if (locked()) game.slide(e.movementX / half(), -e.movementY / half());
			return;
		}
		game.point((e.clientX - canvas.clientWidth / 2) / half(), 1 - e.clientY / half());
		if (e.buttons & 6 && dragged) game.turn(e.movementX, e.movementY);
	});
	let dragged = false; // it began on the picture
	canvas.addEventListener("mousedown", (e) => {
		e.preventDefault(); // no marking of text, and no scrolling with the middle button
		document.activeElement?.blur();
		sound.start();
		if (grabs && !locked()) return void lock();
		if (e.button === 0) game.button(1);
		else dragged = true;
	});
	addEventListener("mouseup", (e) => { e.button === 0 ? game.button(0) : (dragged = false); });
	addEventListener("wheel", (e) => {
		if (e.ctrlKey) return; // the browser's own
		e.preventDefault();
		game.wheel(-e.deltaY / (e.deltaMode === 0 ? 100 : 3));
	}, { passive: false });
	addEventListener("contextmenu", (e) => { if (e.target === canvas) e.preventDefault(); });

	const used = new Set();
	addEventListener("keydown", (e) => {
		if (e.ctrlKey || e.metaKey || e.altKey) return;
		if (!locked() && document.activeElement?.tagName === "BUTTON" && (e.code === "Space" || e.code === "Enter")) return; // it presses the button
		if (e.code !== "Escape") sound.start();
		if (e.repeat ? used.has(e.code) : game.key(put(e.code), 1)) {
			used.add(e.code);
			e.preventDefault();
		}
	});
	addEventListener("keyup", (e) => { if (game.key(put(e.code), 0)) e.preventDefault(); });
	const leave = () => { if (locked()) document.exitPointerLock(); game.let_go(); };
	addEventListener("blur", leave);
	document.addEventListener("visibilitychange", () => { if (document.hidden) leave(); });

	// For the tests in web/test, and for whoever is curious.
	function told() {
		const names = ["tick", "level", "ms", "built", "sent", "got", "things", "role", "x", "y", "held"];
		const all = new Float64Array(game.memory.buffer, game.tell(), names.length);
		return { ...Object.fromEntries(names.map((n, i) => [n, all[i]])), ...hurry, compiled: ready, card: opened.name, wide, high, memory: game.memory.buffer.byteLength, sound: sound.card?.state ?? "none", made: sound.made };
	}
	window.prowess = {
		state: () => new TextDecoder().decode(new Uint8Array(game.memory.buffer, box, game.state()).slice()), // what `state` says in a play, of the scene's own
		probe: (name) => game.probe(put(name)), // what a play would ask for: world.probe
		told,
		sound,
		post: (peer, sure, bytes) => game.try(peer, sure ? 1 : 0, put(bytes)),
	};
}

start().catch((why) => {
	console.error(why);
	sorry("The game did not arrive", "Some of it got lost on the way here. Check your connection and try again.");
});
