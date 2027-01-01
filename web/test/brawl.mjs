// Two real browsers, each with a profile of its own, find each other over the public relays and fight. First .\build.ps1 web or ./build.sh web:
//
//   node web/test/brawl.mjs [--seconds=20] [--weather=60,20,5] [--slow=70] [--window] [--site=8871] [--tools=9331]
//
// --slow: the host's machine is a weak one, and needs so many ms for each picture.
// --relayed: fail unless all goes over TURN and neither side is told the other's address, as it has to be on the site in public.
// After the fight the host goes, and comes back. Pictures of both sides go to shots/. It needs the net, and a graphics card.
import { browse, option, sleep } from "./browser.mjs";

const seconds = Number(option("seconds", 20));
const weather = option("weather", "");
const slow = Number(option("slow", 0));
const window = process.argv.includes("--window");
const relayed = process.argv.includes("--relayed");
// keeps every connection the page makes, and every address it is given by the other side
const WATCH = `{
	const Real = RTCPeerConnection;
	window.lines = []; window.given = [];
	window.RTCPeerConnection = class extends Real {
		constructor(...a) { super(...a); lines.push(this); }
		setRemoteDescription(d) { given.push(...d.sdp.split(/\\r?\\n/).filter((l) => l.startsWith("a=candidate:"))); return super.setRemoteDescription(d); }
		addIceCandidate(c) { if (c?.candidate) given.push(c.candidate); return super.addIceCandidate(c); }
	};
	window.paths = async () => {
		const all = [];
		for (const l of lines) if (l.connectionState === "connected") {
			const s = await l.getStats();
			for (const t of s.values()) if (t.type === "transport" && t.selectedCandidatePairId) {
				const p = s.get(t.selectedCandidatePairId);
				all.push([s.get(p.localCandidateId).candidateType, s.get(p.remoteCandidateId).candidateType, Math.round(p.currentRoundTripTime * 1000)]);
			}
		}
		return all;
	};
}`;
let bad = 0;
const check = (good, text) => { if (!good) bad = 1; console.log(`${good ? "ok   " : "FAIL "} ${text}`); };

const [a, b] = await Promise.all([browse({ size: [960, 540], window }), browse({ nth: 1, size: [960, 540], window })]);
try {
	const query = `?scene=brawl&care=2${weather ? `&weather=${weather}` : ""}`;
	const host = await a.open(query, `${WATCH}
	{ // lose() is what a driver does that falls over
		const ask = GPUAdapter.prototype.requestDevice;
		GPUAdapter.prototype.requestDevice = async function (...a) {
			const d = await ask.apply(this, a);
			Object.defineProperty(d, "lost", { value: new Promise((r) => { window.lose = () => r({ reason: "unknown", message: "a test" }); }) });
			return d;
		};
		const next = requestAnimationFrame;
		if (${slow}) window.requestAnimationFrame = (f) => next((now) => { f(now); for (const end = performance.now() + ${slow}; performance.now() < end;); });
	}`);
	const [told] = await Promise.all([host.ready(), (async () => { // the guest's browser learns the shader meanwhile
		const early = await b.open("?scene=brawl&care=2&wire=loop");
		await early.ready();
		await early.send("Page.navigate", { url: "about:blank" });
	})()]);
	await host.until("location.hash.includes('room=')", 15000);
	const room = await host.ask("location.hash");
	console.log(`      the shader took ${((told.ready ?? 0) / 1000).toFixed(1)} s`);
	const guest = await b.open(query + room, WATCH);
	await guest.ready();
	const from = Date.now();
	await guest.until("window.prowess.probe('seat') > 0", 30000);
	check(true, `the guest has a seat ${Date.now() - from} ms after his first picture`);
	const both = [host, guest];
	const ask = (name) => Promise.all(both.map((p) => p.ask(`window.prowess.probe('${name}')`)));
	await sleep(1500);
	const [kh, kg] = await ask("kids");
	check(kh === kg && kh >= 3, `${kh} kids at the host, ${kg} at the guest`);
	for (const p of both) {
		await p.front();
		await p.click(480, 270);
		await p.until("document.pointerLockElement !== null").catch(() => check(false, "the mouse was not caught"));
	}
	for (const [i, p] of both.entries()) {
		const [paths, given] = [await p.ask("paths()"), await p.ask("given")];
		const open = given.filter((c) => !/ typ relay( |$)/.test(c) || (/ raddr (\S+)/.exec(c)?.[1] ?? "0.0.0.0") !== "0.0.0.0");
		const text = `${["host", "guest"][i]}: connected ${paths.map(([mine, his, ms]) => `${mine} to ${his}, ${ms} ms there and back`).join("; ")}. He was told ${given.length} addresses, ${open.length} of them no relay's`;
		if (relayed) check(paths.length > 0 && paths.flatMap((w) => w.slice(0, 2)).every((w) => w === "relay") && given.length > 0 && open.length === 0, text);
		else console.log(`      ${text}`);
	}
	// both walk about and flip the mouse
	const start = await Promise.all(both.map((p) => p.told()));
	const begun = Date.now();
	let x = 480, n = 0, apart = [];
	while (Date.now() - begun < seconds * 1000) {
		const t = (Date.now() - begun) / 1000;
		x = 480 + 260 * Math.sin(t * 6);
		await Promise.all(both.map((p, i) => p.mouse("mouseMoved", i ? x : 960 - x, 270 + 60 * Math.sin(t * 9))));
		if (++n % 40 === 0) await Promise.all(both.map((p, i) => p.key(["KeyW", "KeyA", "KeyD"][(n / 40 + i) % 3], n % 80 === 0)));
		if (n === 60 || n === 200) for (const [i, p] of both.entries()) await p.shot(`shots/two_${["host", "guest"][i]}_${n}.png`);
		await sleep(15);
	}
	for (const p of both) for (const k of ["KeyW", "KeyA", "KeyD"]) await p.key(k, false);
	const stop = await Promise.all(both.map((p) => p.told()));
	const took = (Date.now() - begun) / 1000;
	for (const [i, who] of ["host", "guest"].entries()) {
		const rate = (what) => (stop[i][what] - start[i][what]) / took;
		check(Math.abs(rate("tick") - 120) < 4, `${who}: ${rate("tick").toFixed(1)} ticks, ${rate("looked").toFixed(0)} pictures, ${rate("sent").toFixed(0)} letters out and ${rate("got").toFixed(0)} in, each second`);
	}
	await sleep(700);
	const blows = await ask("blows"), points = await ask("points"), splashes = await ask("splashes");
	console.log(`      ${blows[0]} blows and ${splashes[0]} splashes at the host`);
	check(points[0] === points[1], `points: ${points[0]} at the host, ${points[1]} at the guest`);
	for (const [i, p] of both.entries()) check(p.errors.length === 0, `${["host", "guest"][i]}: ${p.errors.length} complaints in the console ${p.errors.slice(0, 3).join(" | ")}`);
	for (const [i, p] of both.entries()) await p.shot(`shots/two_${["host", "guest"][i]}_end.png`);

	// the host's card gives up, he closes the page, and later he opens his own link again
	const gone = Date.now();
	const after = () => `${((Date.now() - gone) / 1000).toFixed(1)} s`;
	await host.ask("lose()");
	await guest.until("/host is gone/.test(document.getElementById('note').textContent)", 5000);
	check(true, `the host's page is sorry, and after ${after()} the guest knows that he is gone`);
	await host.send("Page.close");
	await guest.until("prowess.told().role === 0 && prowess.probe('kids') >= 3 && prowess.probe('seat') >= 0", 25000);
	check(await guest.ask("!document.getElementById('invite').hidden"), `after ${after()} he plays with bots and is offered: ${await guest.ask("document.getElementById('invite').textContent")}`);
	await guest.shot("shots/two_guest_alone.png");
	const again = await a.open(query + room);
	await again.ready();
	await again.until("prowess.told().role !== 0");
	check((await again.told()).role === 1, "whoever made the room is its host in a new tab, too");
	await guest.until("prowess.told().role === 2 && prowess.probe('seat') > 0", 40000);
	check(await guest.ask("document.getElementById('note').hidden && document.getElementById('invite').hidden"), "and the guest is back with him");
	await again.send("Page.close");
	await guest.until("!document.getElementById('invite').hidden", 40000);
	await guest.ask("document.getElementById('invite').click()");
	await guest.until(`window.prowess?.told().role === 1 && !location.hash.includes("${room.slice(-10)}")`, 30000);
	check(true, "or he starts a room of his own");
	check(guest.errors.length === 0, `and of all that his console says nothing ${guest.errors.slice(0, 3).join(" | ")}`);
} catch (why) {
	check(false, why.message);
} finally {
	await Promise.all([a.stop(), b.stop()]);
}
console.log(bad ? "NOT good" : "all good");
process.exit(bad);
