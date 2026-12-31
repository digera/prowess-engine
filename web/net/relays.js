// Nostr, as much of it as two machines need to find each other: NIP-01, some public relays at once, and events of a kind that no relay
// keeps. What is in them is no affair of the relays: secret.js has made it unreadable before it comes here.
//
// The relays belong to others who ask nothing for them. So: few events, small ones, and nothing at all once people have met.

import { anyPair, hex, sha256, sign } from "./curve.js"

// 20000 to 29999 is what is passed along and not kept. This one nobody has laid claim to.
export const KIND = 24817

// Of ten that were tried with events of this kind, from one connection to another, these pass them on soonest, 30 to 300 ms, and want no
// account. Whoever changes them changes worker/_headers as well, or browsers will not let the page go there.
export const RELAYS = ["wss://offchain.pub", "wss://nostr.bitcoiner.social", "wss://relay.snort.social", "wss://relay.primal.net", "wss://nos.lol"]

const AGAIN_FIRST = 1000 // ms until a relay that is gone is tried again, twice as long every time,
const AGAIN_MOST = 60000 // up to this
const SETTLED = 20000 // ms: one that held for so long begins from the start again
const LOOK = 120000 // ms: so often a relay is asked whether it still listens. A socket can be dead and not know it, after a laptop slept
const PATIENCE = 10000 // ms to open, and to answer that
const OLD = 600 // s: what is asked for. Clocks are wrong by minutes, and a relay goes by the time that an event says of itself

const now = () => Math.floor(Date.now() / 1000)

export async function makeEvent(keys, tag, content) {
	const e = { pubkey: hex(keys.open), created_at: now(), kind: KIND, tags: [["t", tag]], content }
	const id = await sha256(new TextEncoder().encode(JSON.stringify([0, e.pubkey, e.created_at, e.kind, e.tags, e.content])))
	return { id: hex(id), ...e, sig: hex(await sign(keys, id)) }
}

export class Relays {
	// onWord(content, late) for every event under the tag, once, whoever brings it. late: it was said before we listened. Most relays
	// keep even this kind for some minutes. Signatures are not looked at: only who knows the room can write what decrypts
	constructor({ tag, onWord, urls = RELAYS }) {
		this.tag = tag
		this.onWord = onWord
		this.keys = anyPair()
		this.seen = new Set()
		this.kept = null // the last thing said, for relays that open later
		this.refused = "" // what a relay had against an event
		this.on = false
		this.all = urls.map((url) => ({ url, socket: null, open: false, wait: AGAIN_FIRST, timer: 0, look: 0, since: 0, late: false }))
	}

	get count() {
		return this.all.filter((r) => r.open).length
	}

	open() {
		if (this.on) return
		this.on = true
		for (const r of this.all) this.#dial(r)
	}

	close() {
		this.on = false
		this.kept = null
		for (const r of this.all) {
			clearTimeout(r.timer)
			clearTimeout(r.look)
			this.#drop(r)
			r.wait = AGAIN_FIRST
		}
	}

	// keep: relays that open later get it as well, until something else is kept or `hush`
	async say(content, keep = false) {
		const event = await makeEvent(this.keys, this.tag, content)
		if (!this.on) return
		this.seen.add(event.id) // our own come back to us
		const text = JSON.stringify(["EVENT", event])
		if (keep) this.kept = text
		for (const r of this.all) if (r.open) r.socket.send(text)
	}

	hush() {
		this.kept = null
	}

	#dial(r) {
		let s
		try {
			s = new WebSocket(r.url)
		} catch {
			return // an address that is none
		}
		r.socket = s
		r.look = setTimeout(() => this.#lost(r, s), PATIENCE)
		s.onopen = () => {
			if (r.socket !== s) return
			clearTimeout(r.look)
			r.open = true
			r.since = Date.now()
			this.#ask(r)
			// in this order, so that who answers finds us listening
			if (this.kept) s.send(this.kept)
		}
		s.onmessage = (m) => {
			if (r.socket === s) this.#hear(r, s, m.data)
		}
		s.onclose = s.onerror = () => this.#lost(r, s)
	}

	#ask(r) {
		const s = r.socket
		r.late = true
		s.send(JSON.stringify(["REQ", "room", { kinds: [KIND], "#t": [this.tag], since: now() - OLD }]))
		clearTimeout(r.look)
		r.look = setTimeout(() => this.#lost(r, s), PATIENCE)
	}

	#hear(r, s, text) {
		let m
		try {
			m = JSON.parse(text)
		} catch {
			return
		}
		if (!Array.isArray(m)) return
		if (m[0] === "EVENT") {
			const e = m[2]
			if (typeof e?.id !== "string" || typeof e.content !== "string" || e.kind !== KIND || this.seen.has(e.id)) return
			this.seen.add(e.id)
			if (this.seen.size > 2000) this.seen.delete(this.seen.values().next().value)
			this.onWord(e.content, r.late)
		} else if (m[0] === "EOSE") {
			r.late = false
			clearTimeout(r.look)
			r.look = setTimeout(() => this.#ask(r), LOOK)
		} else if (m[0] === "OK" && m[2] === false) {
			this.refused = String(m[3] ?? "").slice(0, 200)
		} else if (m[0] === "CLOSED") {
			// it wants an account, or has had enough of us: it is as good as gone, and not asked again soon
			r.wait = AGAIN_MOST
			r.since = Date.now()
			this.#lost(r, s)
		}
	}

	#drop(r) {
		const s = r.socket
		r.socket = null
		r.open = false
		if (!s) return
		s.onopen = s.onmessage = s.onclose = s.onerror = null
		s.close()
	}

	#lost(r, s) {
		if (r.socket !== s) return
		clearTimeout(r.look)
		if (r.open && Date.now() - r.since > SETTLED) r.wait = AGAIN_FIRST
		this.#drop(r)
		if (!this.on) return
		// not all to the same moment: with one relay's restart everybody comes back to it
		r.timer = setTimeout(() => this.#dial(r), r.wait * (0.75 + Math.random() / 2))
		r.wait = Math.min(r.wait * 2, AGAIN_MOST)
	}
}
