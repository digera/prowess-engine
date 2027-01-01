// node web/test/net_chrome.mjs [--full]      in about a minute: real pages in a real Chrome find each other over the real relays
//
// Needs the net, and Chrome: its path in CHROME if it is not where it is on Windows. --full: seven guests and one too many as well.
import { spawn } from "node:child_process"
import { createReadStream, existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs"
import { createServer } from "node:http"
import { tmpdir } from "node:os"
import { extname, join, normalize } from "node:path"
import { fileURLToPath } from "node:url"

import { KIND, RELAYS } from "../net/relays.js"
import { Secret } from "../net/secret.js"

const WEB = fileURLToPath(new URL("..", import.meta.url))
const CHROME = process.env.CHROME ?? "C:/Program Files/Google/Chrome/Application/chrome.exe"
const PORT = 8872
const DEVTOOLS = 9332
const PAGE = `http://127.0.0.1:${PORT}/test/net.html`
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))

let bad = 0
const say = (good, what) => {
	if (!good) bad++
	console.log((good ? "ok    " : "FAIL  ") + what)
}

// the site, with the headers it will have at Cloudflare
const csp = readFileSync(join(WEB, "_headers"), "utf8").match(/Content-Security-Policy: (.*)/)[1].trim()
const types = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript" }
const site = createServer((q, a) => {
	const path = normalize(join(WEB, decodeURIComponent(new URL(q.url, PAGE).pathname)))
	// ?ice=none and ?ice=dead: a site where all is to go over TURN, and there is none, or one that does not answer
	const ice = new URL(q.headers.referer ?? PAGE).searchParams.get("ice")
	const dead = [{ urls: "stun:stun.cloudflare.com:3478" }, { urls: "turn:127.0.0.1:9?transport=udp", username: "u", credential: "c" }]
	if (q.url === "/ice") return a.writeHead(200, { "content-type": "application/json" }).end(JSON.stringify({ iceServers: ice === "dead" ? dead : [], direct: !ice }))
	if (!path.startsWith(normalize(WEB)) || !extname(path) || !existsSync(path)) return a.writeHead(404).end()
	a.writeHead(200, { "content-type": types[extname(path)] ?? "application/octet-stream", "cache-control": "no-cache", "content-security-policy": csp })
	createReadStream(path).pipe(a)
}).listen(PORT, "127.0.0.1")

const dir = mkdtempSync(join(process.env.SCRATCH ?? tmpdir(), "net_chrome_"))
const chrome = spawn(CHROME, ["--headless=new", `--user-data-dir=${dir}`, `--remote-debugging-port=${DEVTOOLS}`, "--no-first-run", "--disable-gpu", "about:blank"], { stdio: "ignore" })

async function connect() {
	for (let i = 0; i < 100; i++) {
		try {
			const j = await (await fetch(`http://127.0.0.1:${DEVTOOLS}/json/version`)).json()
			const s = new WebSocket(j.webSocketDebuggerUrl)
			await new Promise((ok, no) => ((s.onopen = ok), (s.onerror = no)))
			return s
		} catch {
			await sleep(100)
		}
	}
	throw new Error("Chrome does not start")
}
const socket = await connect()
const waiting = new Map()
let count = 0
socket.onmessage = ({ data }) => {
	const m = JSON.parse(data)
	if (!m.id) return
	const w = waiting.get(m.id)
	waiting.delete(m.id)
	if (m.error) w.no(new Error(m.error.message))
	else w.ok(m.result)
}
const call = (method, params = {}, sessionId) =>
	new Promise((ok, no) => {
		waiting.set(++count, { ok, no })
		socket.send(JSON.stringify({ id: count, method, params, sessionId }))
	})

// every page in a profile of its own, as if it were another machine
class Page {
	static async open(url) {
		const p = new Page()
		const { browserContextId } = await call("Target.createBrowserContext")
		p.began = Date.now()
		p.target = (await call("Target.createTarget", { url, browserContextId })).targetId
		p.session = (await call("Target.attachToTarget", { targetId: p.target, flatten: true })).sessionId
		return p
	}
	async run(expression) {
		const r = await call("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true }, this.session)
		if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text)
		return r.result.value
	}
	// ms on the page's own clock at which it was so, or null
	async until(what, most, from = 0) {
		for (const end = Date.now() + most; Date.now() < end; await sleep(50)) {
			const hit = await this.run(`(window.log ?? []).slice(${from}).find((l) => (${what})(l)) ?? null`).catch(() => null)
			if (hit) return hit
		}
		return null
	}
	came = (most = 20000, from = 0) => this.until("(l) => l.what === 'came'", most, from)
	left = (most = 20000, from = 0) => this.until("(l) => l.what === 'left'", most, from)
	length = () => this.run("log.length")
	reload = () => call("Page.reload", {}, this.session)
	close = () => call("Target.closeTarget", { targetId: this.target })
}

// Somebody who only listens at a relay, and knows the tag but not the room.
async function spy(tag) {
	const heard = []
	const sockets = RELAYS.map((url) => {
		const s = new WebSocket(url)
		s.onopen = () => s.send(JSON.stringify(["REQ", "spy", { kinds: [KIND], "#t": [tag], since: Math.floor(Date.now() / 1000) - 60 }]))
		s.onmessage = ({ data }) => JSON.parse(data)[0] === "EVENT" && heard.push(data)
		s.onerror = () => {}
		return s
	})
	return { heard, close: () => sockets.forEach((s) => s.close()) }
}

try {
	const host = await Page.open(PAGE + "?keep=1")
	const role = await host.until("(l) => l.what === 'role'", 5000)
	const [, room, link] = role.rest
	say(role.rest[0] === 1 && /^[2-9A-HJ-NP-Z]{10}$/.test(room), "who opens the page makes a room and is its host")
	say(link === `${PAGE}?keep=1#room=${room}` && (await host.run("location.href")) === link, "the room is in the address, and what else was there still is")
	const secret = await Secret.of(room)
	const ear = await spy(secret.tag)
	await host.until("(l) => l.what === 'note' && /waiting/.test(l.rest[0])", 8000)

	const a = await Page.open(link)
	const cameA = await a.came()
	say(cameA, `a guest is there ${cameA?.at} ms after his page began`)
	const b = await Page.open(link)
	const cameB = await b.came()
	say(cameB, `a second one after ${cameB?.at} ms`)
	say((await host.run("log.filter((l) => l.what === 'came').map((l) => l.rest[0]).join()")) === "1,2", "the host counts them 1, 2")
	say((await a.run("log.find((l) => l.what === 'role').rest[0]")) === 2 && cameA?.rest[0] === 1, "a guest calls the host 1")

	// words, both ways, on both channels
	await a.run("words.length = 0; for (let i = 0; i < 20; i++) { net.send(1, true, new Uint8Array([1, i, 7])); net.send(1, false, new Uint8Array([1, i, 8])) }; net.send(0, false, new Uint8Array(1100).fill(9))")
	await host.run("words.length = 0; net.send(0, true, new Uint8Array([1, 200])); net.send(2, false, new Uint8Array([1, 201])); net.send(99, true, new Uint8Array(1))")
	await sleep(600)
	const [wa, wb, wh] = await Promise.all([a, b, host].map((p) => p.run("words")))
	const back = (sure, last) => wa.filter((w) => w[1] === sure && w[2][0] === 2 && w[2][2] === last).map((w) => w[2][1])
	say(back(true, 7).join() === [...Array(20).keys()].join(), "20 sure words come back in order")
	say(back(false, 8).length >= 15, `${back(false, 8).length} of 20 unsure ones come back`)
	say(wa.some((w) => w[2][1] === 200) && wb.some((w) => w[2][1] === 200), "the host speaks to all")
	say(!wa.some((w) => w[2][1] === 201) && wb.some((w) => w[2][1] === 201), "and to one")
	say(wh.some((w) => w[2][1] === 200 && w[0] === 1) && wh.some((w) => w[2][1] === 200 && w[0] === 2), "and knows who answers")

	// quiet: nobody says anything to the relays now
	await sleep(3000) // more addresses may still be on their way
	const said = ear.heard.length
	await sleep(6000)
	say(ear.heard.length === said, "once they have met the relays hear nothing more")

	// what a relay saw
	const all = [...new Map(ear.heard.map((t) => [JSON.parse(t)[2].id, JSON.parse(t)[2]])).values()]
	const plain = all.map((e) => JSON.stringify(e) + Buffer.from(e.content, "base64").toString("latin1")).join("\n")
	const inside = (await Promise.all(all.map((e) => secret.open(e.content)))).filter(Boolean)
	const ips = [...new Set(inside.flatMap((m) => [...JSON.stringify(m).matchAll(/ (\d+\.\d+\.\d+\.\d+|[0-9a-f-]+\.local|[0-9a-f]+(?::[0-9a-f]*){3,}) \d+ typ/g)].map((x) => x[1])))]
	say(ips.length > 0 && inside.length === all.length, `${all.length} events in all, of ${all.map((e) => e.content.length).join(", ")} bytes, with ${ips.length} addresses in them for who knows the room`)
	say(!ips.some((ip) => plain.includes(ip)) && !/candidate|\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}/.test(plain) && !plain.includes(room), "of which a relay can read none, nor the room")

	// a guest leaves, and one whose machine dies
	let mark = await host.length()
	let t = Date.now()
	await a.close()
	say((await host.left(12000, mark))?.rest[0] === 1, `a guest who closes his page is gone after ${Date.now() - t} ms`)

	// a page that stands still, as when it compiles shaders, is not gone
	mark = await b.length()
	const markHost = await host.length()
	await host.run("{ const end = Date.now() + 9000; while (Date.now() < end); }")
	await sleep(500)
	say((await b.length()) === mark && (await host.length()) === markHost, "a host that stands still for 9 s loses nobody")

	// the host loads his page again
	t = Date.now()
	await host.reload()
	const again = await b.came(30000, mark)
	const events = await b.run(`log.slice(${mark}).map((l) => l.what).join()`)
	say(again && events.includes("left"), `the host loads his page again, and the guest is back after ${Date.now() - t} ms: ${events}`)
	say((await host.run("log.find((l) => l.what === 'role').rest.slice(0, 2).join()")) === `1,${room}`, "and he is still the host, of the same room")

	// nobody there
	const other = (room[0] === "A" ? "B" : "A") + room.slice(1)
	const lost = await Page.open(`${PAGE}#room=${other}`)
	const cut = await Page.open(`${PAGE}#room=${room.slice(0, 7)}`)
	const note = await lost.until("(l) => l.what === 'note' && /nobody/.test(l.rest[0])", 16000)
	say(note && !(await lost.came(1)), `another code finds nobody, and after ${note?.at} ms he hears: ${note?.rest[0]}`)
	say((await cut.until("(l) => l.what === 'role'", 100))?.rest[0] === 0, "a link that was cut off is alone, and hears: " + (await cut.run("log.at(-1).rest[0]")))
	await lost.close()
	await cut.close()

	// one whose browser dies without a word
	mark = await host.length()
	t = Date.now()
	call("Page.crash", {}, b.session).catch(() => {})
	say(await host.left(25000, mark), `a guest whose page crashes is gone after ${Date.now() - t} ms`)

	// bad weather, at one who asks for it
	const c = await Page.open(`${PAGE}?weather=300,100,30#room=${room}`)
	await c.came()
	const took = await c.run(`(async () => {
		words.length = 0
		const t = performance.now()
		for (let i = 0; i < 100; i++) net.send(1, false, new Uint8Array([1, i]))
		net.send(1, true, new Uint8Array([1, 0]))
		const first = {}
		while (performance.now() - t < 700) {
			for (const w of words) first[w[1]] ??= Math.round(performance.now() - t)
			await new Promise((r) => setTimeout(r, 5))
		}
		return [first[true], first[false], words.filter((w) => !w[1]).length]
	})()`)
	say(took[0] < 100 && took[1] >= 295 && took[2] > 45 && took[2] < 90, `?weather=300,100,30: a sure word takes ${took[0]} ms, an unsure one ${took[1]}, and ${took[2]} of 100 come`)
	await c.close()

	// where nobody is to see an address, none is told, not even to who knows the room, and nobody is met
	const shut = async (ice) => {
		const shy = await Page.open(`${PAGE}?ice=${ice}`)
		const [, hidden, way] = (await shy.until("(l) => l.what === 'role'", 5000)).rest
		const key = await Secret.of(hidden)
		const listener = await spy(key.tag)
		const friend = await Page.open(way)
		const sorry = await friend.until("(l) => l.what === 'note' && /relay cannot be had|nobody answers|no way through/.test(l.rest[0])", 20000)
		const came = await friend.came(1000)
		const told = (await Promise.all([...new Set(listener.heard.map((t) => JSON.parse(t)[2].content))].map((t) => key.open(t)))).filter(Boolean)
		const leaks = told.filter((m) => /candidate:|\.local/.test(JSON.stringify(m)))
		say(!came && !leaks.length && (ice === "none" ? !told.length : told.length), `a relay that is ${ice}: nobody is met, and ${told.length} letters give ${leaks.length} addresses away. After ${sorry?.at} ms the guest hears: ${sorry?.rest[0]}`)
		say(sorry && (ice === "dead" || (/relay cannot be had/.test(sorry.rest[0]) && (await shy.until("(l) => l.what === 'note' && /relay cannot be had/.test(l.rest[0])", 3000)))), "and is told why, and so is the host if there is no relay at all")
		listener.close()
		await shy.close()
		await friend.close()
	}
	await Promise.all(["none", "dead"].map(shut))

	if (process.argv.includes("--full")) {
		const many = await Promise.all(Array.from({ length: 7 }, () => Page.open(link)))
		const times = await Promise.all(many.map((p) => p.came(30000)))
		say(times.every(Boolean), `seven at once are there after ${times.map((x) => x?.at).join(", ")} ms`)
		const eighth = await Page.open(link)
		const full = await eighth.until("(l) => l.what === 'note' && /full/.test(l.rest[0])", 15000)
		say(full && !(await eighth.came(1)), `the eighth hears after ${full?.at} ms: ${full?.rest[0]}`)
		await many[3].close()
		const late = await eighth.came(45000)
		say(late, `and is let in after ${late?.at} ms, once somebody has left`)
	}
	ear.close()
} catch (e) {
	bad++
	console.log("FAIL ", e.stack)
} finally {
	await call("Browser.close").catch(() => {})
	await sleep(500)
	chrome.kill()
	site.close()
	site.closeAllConnections()
	try {
		rmSync(dir, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 })
	} catch {}
}
console.log(bad ? `${bad} NOT good` : "all good")
process.exit(bad ? 1 : 0)
