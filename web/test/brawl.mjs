// Two real browsers, each with a profile of its own, find each other over the public relays and fight. First .\build.ps1 web or ./build.sh web:
//
//   node web/test/brawl.mjs [--seconds=20] [--weather=60,20,5] [--window]
//
// Pictures of both sides go to shots/. It needs the net, and a graphics card.
import { browse, sleep } from "./browser.mjs";

const option = (name, other) => (process.argv.find((a) => a.startsWith(`--${name}=`)) ?? `=${other}`).split("=")[1];
const seconds = Number(option("seconds", 20));
const weather = option("weather", "");
const window = process.argv.includes("--window");
let bad = 0;
const check = (good, text) => { if (!good) bad = 1; console.log(`${good ? "ok   " : "FAIL "} ${text}`); };

const [a, b] = await Promise.all([browse({ site: 8871, tools: 9331, size: [960, 540], window }), browse({ site: 8873, tools: 9333, size: [960, 540], window })]);
try {
	const query = `?scene=brawl&care=2${weather ? `&weather=${weather}` : ""}`;
	const host = await a.open(query);
	const [told] = await Promise.all([host.ready(), (async () => { // the guest's browser learns the shader meanwhile
		const early = await b.open("?scene=brawl&care=2&wire=loop");
		await early.ready();
		await early.send("Page.navigate", { url: "about:blank" });
	})()]);
	await host.until("location.hash.includes('room=')", 15000);
	const room = await host.ask("location.hash");
	console.log(`      the shader took ${((told.ready ?? 0) / 1000).toFixed(1)} s`);
	const guest = await b.open(query + room);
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
} catch (why) {
	check(false, why.message);
} finally {
	await Promise.all([a.stop(), b.stop()]);
}
console.log(bad ? "NOT good" : "all good");
process.exit(bad);
