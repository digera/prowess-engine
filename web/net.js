// How machines find each other. Whoever opens the page makes a room and is its host; the room is in the address, and whoever opens that
// address is a guest. There is no server of ours: the few words it takes until two browsers are connected go over public Nostr relays,
// encrypted with the room's code (net/relays.js, net/secret.js), and from then on they talk to each other alone (net/line.js),
// or over a TURN server, which hides the one's address from the other: the site says which (worker/index.js).
//
//     guest                         relays                         host
//       | offer, every few seconds ->  | ->                          |   he only listens
//       |                           <- | <- answer                   |
//       | <================= WebRTC, two channels ================>  |
//       | leaves the relays                             stays there, for the next one
//
// Of the game this knows nothing. It hands on bytes: src/engine/world/wire.odin says what for.

import { Line, routes } from "./net/line.js"
import { Relays } from "./net/relays.js"
import { CODE, makeCode, readCode, Secret } from "./net/secret.js"
import { hex } from "./net/curve.js"

export const ALONE = 0
export const HOST = 1
export const GUEST = 2

const GUESTS = 7 // SEATS - 1 in src/game/brawl_state.odin
const STUN = [{ urls: "stun:stun.cloudflare.com:3478" }, { urls: "stun:stun.l.google.com:19302" }]
const ICE_FRESH = 1800e3 // ms: what /ice gave is good for 3 hours, and a connection ends with it. So nobody begins with an old one
const ICE_AGAIN = 15e3 // ms, if it gave nothing that may be used. worker/index.js counts how often one address asks
const ICE_WAIT = 5000 // ms
const HOPE = 12000 // ms until a guest is told what may be wrong
const ASKS = [3000, 3000, 3000, 4000, 6000, 9000, 14000, 20000, 30000] // ms from one offer to the next; the last one from then on
const ASKS_FULL = 20000 // ms, once he has heard that there is no room for him
const SEARCH = 900e3 // ms, then he gives up: a page left open must not knock at the relays for ever
const OFFER_FRESH = 45e3 // ms: its addresses are not true for ever, a router forgets them
const JOIN = 12000 // ms from the answer until both channels are open, else it was nothing
const AGAIN = 2000 // ms: an offer that comes again within that is on its way through another relay, and not a question
const TRYING = 12 // guests at once who have been answered and are not there yet
const BARRED = "here all goes over a relay, so that nobody sees your address, and the relay cannot be had now. It is tried again"
const MINE = "prowess.host" // in localStorage: the rooms that were made in this browser, the last one first
const MINE_MOST = 8

export class Net {
	constructor({ onRole, onCame, onLeft, onWord, onNote }) {
		Object.assign(this, { onRole, onCame, onLeft, onWord, onNote })
		this.me = hex(crypto.getRandomValues(new Uint8Array(8)))
		this.said = 0
		this.role = ALONE
		this.lines = new Map() // peer number to Line, of those who are there
		this.calls = new Map() // a host's: who called, by the name he gave himself
		this.strays = new Map() // and what belongs to an offer that has not come yet
		this.last = 0 // peer number given
	}

	async start() {
		if (this.on) return
		this.on = true
		this.begun = Date.now()
		addEventListener("pagehide", this.#hide)
		addEventListener("pageshow", this.#show)
		addEventListener("hashchange", this.#moved)
		addEventListener("online", this.#online)

		const given = new URLSearchParams(location.hash.slice(1)).get("room")
		this.room = given === null ? makeCode() : readCode(given)
		if (!this.room) return this.#alone(`this link is not whole: a room has ${CODE} signs. Ask for it again`, true)
		if (!globalThis.crypto?.subtle) return this.#alone("this page has to come over https, or there is no playing together")
		if (!globalThis.RTCPeerConnection) return this.#alone("this browser has no WebRTC, so there is no playing together")

		const host = given === null || remembered().includes(this.room)
		if (host && (await this.#only())) {
			this.role = HOST
			remember(this.room)
		} else this.role = GUEST
		if (!this.on) return
		const link = new URL(location.href)
		link.hash = "room=" + this.room
		history.replaceState(history.state, "", link)
		this.link = link.href
		this.weather = readWeather(link.searchParams.get("weather"))
		this.onRole(this.role, this.room, this.link)
		this.#note(this.role === HOST ? "opening the room" : "looking for the host")

		this.#routes() // sets out now, and is there when it is needed
		this.secret = await Secret.of(this.room)
		if (!this.on) return
		this.relays = new Relays({ tag: this.secret.tag, onWord: (text, late) => this.#hear(text, late) })
		if (this.role === GUEST) return this.#search()
		this.relays.open()
		this.watch = setInterval(() => this.#hostNote(), 1000)
	}

	// peer 0 is everybody. What is not sure is thrown away rather than sent late.
	send(peer, sure, bytes) {
		if (peer === 0) for (const l of this.lines.values()) l.send(sure, bytes)
		else this.lines.get(peer)?.send(sure, bytes)
	}

	// A page that calls it when it is left may still be shown again: so #show goes on listening.
	stop() {
		if (!this.on) return
		this.on = false
		removeEventListener("pagehide", this.#hide)
		removeEventListener("hashchange", this.#moved)
		removeEventListener("online", this.#online)
		clearInterval(this.watch)
		clearTimeout(this.next)
		this.relays?.close()
		this.#bye()
		this.letGo?.()
	}

	#bye() {
		for (const c of this.calls.values()) this.#hangUp(c, "bye")
		this.calls.clear()
		this.line?.close("bye")
		this.line = null
		this.lines.clear()
	}

	#hide = () => this.#bye()
	// back from where the browser keeps pages it may want again: nothing of what was connected still is
	#show = (e) => {
		if (e.persisted) location.reload()
	}
	// the link of another room, put into the address of this one
	#moved = () => {
		if (readCode(new URLSearchParams(location.hash.slice(1)).get("room") ?? "") !== this.room) location.reload()
	}
	#online = () => {
		if (!this.relays?.on) return
		this.relays.close()
		this.relays.open()
	}

	#note(text) {
		if (text === this.noted) return
		this.noted = text
		this.onNote(text)
	}

	// He plays by himself. room: the link goes to a new room, if that would be of any use.
	#alone(why, room) {
		const own = new URL(location.href)
		own.hash = ""
		this.onRole(ALONE, "", room ? own.href : "")
		this.#note(why)
	}

	// Whoever opens his own link in a second tab would be a second host. The first one has the lock. Of a page that is loaded again the old
	// one may still be letting go of it.
	#only() {
		if (!navigator.locks) return true
		return new Promise((done) => {
			navigator.locks
				.request(MINE + "." + this.room, { signal: AbortSignal.timeout(1500) }, () => {
					done(true)
					return new Promise((r) => (this.letGo = r))
				})
				.catch(() => done(false))
		})
	}

	// How to get through to the others, or null if there is no way that may be used: see routes in net/line.js. STUN tells a browser its own
	// address, and is enough for most. TURN carries everything.
	#routes() {
		if (!this.ice || Date.now() - this.iceAt > (this.barred ? ICE_AGAIN : ICE_FRESH)) {
			this.iceAt = Date.now()
			this.ice = fetch("/ice", { signal: AbortSignal.timeout(ICE_WAIT) })
				.then((r) => (r.ok ? r.json() : null))
				.catch(() => null)
				.then((said) => {
					const how = routes(said, STUN)
					this.barred = !how
					return how
				})
		}
		return this.ice
	}

	async #say(m, keep) {
		const text = await this.secret.seal({ ...m, from: this.me, n: this.said++ })
		if (this.on) await this.relays.say(text, keep)
	}

	async #hear(text, late) {
		const m = await this.secret.open(text)
		if (!m || !this.on || m.from === this.me) return
		// what was said before we were here: whoever still waits says it again
		if (late && Date.now() - m.t > OFFER_FRESH) return
		if (this.role === HOST) {
			if (m.kind === "offer") this.#called(m)
			else if (m.kind === "ways") this.#waysOf(m)
		} else if (m.to === this.me) this.#answered(m)
	}

	// The host's side.

	async #called(m) {
		if (typeof m.sdp !== "string" || typeof m.offer !== "string") return
		// first, so that nothing is waited for between looking whether he is known and writing him down: the same offer comes from five relays
		const how = await this.#routes()
		if (!this.on || !how) return
		let c = this.calls.get(m.from)
		if (c?.offer === m.offer) {
			// he has not heard the answer
			if (c.answer && !c.peer && Date.now() - c.said > AGAIN) this.#answer(c)
			return
		}
		if (c) this.#lost(c) // the same one, from anew: what there was is gone for him
		if (this.lines.size >= GUESTS) return this.#say({ kind: "full", to: m.from })
		if (this.calls.size - this.lines.size >= TRYING) return
		c = { from: m.from, offer: m.offer, peer: 0, answer: "", said: 0 }
		this.calls.set(m.from, c)
		c.line = new Line(how, {
			weather: this.weather,
			onOpen: () => this.#came(c),
			onWord: (sure, bytes) => this.onWord(c.peer, sure, bytes),
			onGone: () => this.#lost(c),
		})
		c.timer = setTimeout(() => this.#lost(c), JOIN + 5000)
		c.line.more(this.strays.get(c.offer) ?? [])
		this.strays.delete(c.offer)
		try {
			c.answer = await c.line.describe(m.sdp, (ways) => this.#say({ kind: "ways", to: c.from, offer: c.offer, ways }))
			this.#answer(c)
		} catch {
			this.#lost(c) // an offer that is none
		}
	}

	// More addresses of his. They may have overtaken the offer.
	#waysOf(m) {
		const c = this.calls.get(m.from)
		if (c?.offer === m.offer) return c.line.more(m.ways)
		this.strays.set(m.offer, m.ways)
		if (this.strays.size > TRYING) this.strays.delete(this.strays.keys().next().value)
	}

	#answer(c) {
		c.said = Date.now()
		this.#say({ kind: "answer", to: c.from, offer: c.offer, sdp: c.answer })
	}

	#came(c) {
		clearTimeout(c.timer)
		if (this.lines.size >= GUESTS) return this.#lost(c, "full")
		c.peer = ++this.last
		this.lines.set(c.peer, c.line)
		this.onCame(c.peer)
		this.#hostNote()
	}

	#hangUp(c, word) {
		clearTimeout(c.timer)
		c.line?.close(word)
	}

	#lost(c, word) {
		this.#hangUp(c, word)
		if (this.calls.get(c.from) === c) this.calls.delete(c.from)
		if (!this.lines.delete(c.peer)) return
		this.onLeft(c.peer)
		this.#hostNote()
	}

	#hostNote() {
		if (this.barred) this.#routes() // now and then, until there is one
		if (this.lines.size) this.#note("")
		else if (this.barred) this.#note(BARRED)
		else if (this.relays.count) this.#note("waiting for friends: send them the link")
		else if (Date.now() - this.begun > HOPE) this.#note("no relay can be reached, so nobody finds this room. Is the net there?")
	}

	// The guest's side.

	#search() {
		this.since = Date.now()
		this.asked = 0
		this.full = this.heard = false
		this.relays.open()
		this.#ask()
	}

	async #ask() {
		clearTimeout(this.next)
		const waited = Date.now() - this.since
		if (waited > SEARCH) {
			this.#note("nobody came. Load the page again to go on looking")
			this.#drop()
			return this.relays.close()
		}
		if (waited > HOPE - 500 && !this.full) this.#alone(this.#why(), true) // he goes on looking meanwhile
		// a little by chance, or all guests of a host who loads his page again would ask in one moment
		const wait = this.full ? ASKS_FULL : ASKS[Math.min(this.asked++, ASKS.length - 1)]
		this.next = setTimeout(() => this.#ask(), wait * (0.9 + Math.random() * 0.2))
		if (!this.line || Date.now() - this.made > OFFER_FRESH) await this.#offer()
		else if (this.sdp) this.#say({ kind: "offer", offer: this.offer, sdp: this.sdp }, true)
	}

	async #offer() {
		this.#drop()
		this.made = Date.now()
		const how = await this.#routes()
		if (!this.on || this.line || !how) return
		const offer = (this.offer = hex(crypto.getRandomValues(new Uint8Array(8))))
		const line = (this.line = new Line(how, {
			weather: this.weather,
			onOpen: () => this.#there(),
			onWord: (sure, bytes) => this.onWord(1, sure, bytes),
			onGone: (why) => this.#away(line, why),
		}))
		try {
			const sdp = await line.describe("", (ways) => this.#say({ kind: "ways", offer, ways }))
			if (this.line !== line) return
			this.sdp = sdp
		} catch {
			if (this.line === line) this.#drop() // the next time we ask it is made anew
			return
		}
		this.#say({ kind: "offer", offer, sdp: this.sdp }, true)
	}

	#drop() {
		this.line?.close()
		this.line = null
		this.sdp = ""
		this.relays.hush()
	}

	async #answered(m) {
		const line = this.line
		if (m.kind === "full") {
			this.#isFull()
		} else if (!line || m.offer !== this.offer) return
		else if (m.kind === "ways") line.more(m.ways)
		else if (m.kind === "answer" && !this.joining && typeof m.sdp === "string") {
			this.joining = true
			this.heard = true
			this.full = false
			this.relays.hush()
			clearTimeout(this.next)
			// if that comes to nothing, from anew and with new addresses
			this.next = setTimeout(() => {
				this.joining = false
				this.#drop()
				this.#ask()
			}, JOIN)
			try {
				await line.accept({ type: "answer", sdp: m.sdp })
			} catch {} // the timer sees to it
		}
	}

	#there() {
		clearTimeout(this.next)
		this.joining = false
		this.relays.close()
		this.lines.set(1, this.line)
		this.onRole(GUEST, this.room, this.link) // he may have played by himself until now
		this.#note("")
		this.onCame(1)
	}

	#away(line, why) {
		if (this.line !== line) return
		this.line = null
		this.sdp = ""
		this.joining = false
		if (this.lines.delete(1)) {
			this.onLeft(1)
			this.#note("the host is gone. Looking for him")
			if (this.on) this.#search()
		} else if (this.on) {
			clearTimeout(this.next)
			this.next = setTimeout(() => this.#ask(), 1000)
		}
		if (why === "full") this.#isFull()
	}

	#isFull() {
		this.full = true
		this.#alone("the island is full. As soon as somebody leaves there is room for you", true)
	}

	#why() {
		if (this.barred) return BARRED
		if (this.heard) return "the host answers, but there is no way through to him: a strict router or firewall is between. Another net may help"
		if (!this.relays.count) return "no relay can be reached. Is the net there, or does something here block it?"
		if (/created_at|future|too old|timestamp/i.test(this.relays.refused)) return "the relays do not take what this machine says: is its clock right?"
		return "nobody answers in this room. The host may have closed his page, or the link is not the right one"
	}
}

// A link that was sent to friends is good for as long as its maker comes back to it. A browser may forbid it. Then a host who loads his page
// again is a guest in his own room, and that is all.
function remembered() {
	try {
		return (localStorage.getItem(MINE) ?? "").split(" ")
	} catch {
		return []
	}
}
function remember(room) {
	try {
		localStorage.setItem(MINE, [room, ...remembered().filter((r) => r !== room)].slice(0, MINE_MOST).join(" "))
	} catch {}
}

// ?weather=LAG,JITTER,LOSS in ms, ms and percent: how it is with friends far away, for whoever tests it beside himself.
function readWeather(text) {
	if (!text) return null
	const [lag, jitter, loss] = text.split(",").map((n) => Math.max(0, Number(n) || 0))
	return { lag, jitter: jitter ?? 0, loss: loss ?? 0 }
}
