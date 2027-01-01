// One other machine: a WebRTC connection with two channels in it. One is sure and in order, the other loses what is late, and that is right
// for a game: a place that is a tenth of a second old is worth nothing once the next one is there.
//
// Words are bytes. What the two ends have to say to each other themselves goes over the sure channel as text, so the two are never mixed up.

const GATHER_MOST = 1500 // ms: so long an offer waits for the addresses it is to carry. What is found later goes in one more message
const GATHER_QUIET = 250 // ms: and only so long after the last one, once the way out is known. A dead network card can hold up the end for 10 s
const LATE = 2500 // ms until that message
const BUFFER_MOST = 64 * 1024 // bytes that wait to go out. Unsure ones are not put behind so many
const PING = 2000 // ms
const SILENT = 6000 // ms without a sound, and the connection says itself that it is not well
const SILENT_MOST = 20000 // ms, though it says it is. A page can be stopped for a while when nobody looks at it, or compile shaders, and
// the browser goes on answering for it: that one is not gone
const SLEPT = 3500 // ms: a timer that comes so late was asleep, and has no say in who was silent meanwhile

// What /ice said, made into what a connection may do, or null if there is to be none. Only a site that says `direct` lets the players'
// machines talk straight to each other, and so learn each other's addresses. Silence, nonsense and a relay that is gone are no such word:
// then nobody is met, rather than an address given away.
export function routes(said, stun) {
	const servers = Array.isArray(said?.iceServers) ? said.iceServers : []
	if (said?.direct === true) return { iceServers: servers.length ? servers : stun }
	const relays = []
	for (const s of servers) {
		const urls = [s?.urls ?? []].flat().filter((u) => /^turns?:/i.test(u))
		if (urls.length) relays.push({ ...s, urls })
	}
	return relays.length ? { iceServers: relays, iceTransportPolicy: "relay" } : null
}

// A description or a single candidate with nothing in it but relays. The browser should see to that by itself. But it is a promise to
// the players, and some browsers write beside the relay's address the one that it was reached from.
export function relayed(text) {
	return text
		.split(/\r?\n/)
		.filter((l) => !/^(a=)?candidate:/i.test(l) || / typ relay( |$)/i.test(l))
		.map((l) => l.replace(/ raddr \S+ rport \d+/i, " raddr 0.0.0.0 rport 0"))
		.join("\r\n")
}

export class Line {
	// how: see routes. onOpen when both channels are, onWord(sure, bytes) only after that, onGone(why) once, unless it is closed from here
	constructor(how, { onOpen, onWord, onGone, weather }) {
		Object.assign(this, { onOpen, onWord, onGone, weather })
		this.open = false
		this.over = false
		this.early = [] // words that came while the other channel was still opening
		this.ways = [] // and addresses that came before the description they belong to
		this.found = [] // our own, after the description was sent
		this.pc = new RTCPeerConnection(how)
		this.hidden = how.iceTransportPolicy === "relay"
		// both ends know of them beforehand, so none has to wait for the other to name them
		this.sure = this.pc.createDataChannel("sure", { negotiated: true, id: 0 })
		this.quick = this.pc.createDataChannel("quick", { negotiated: true, id: 1, ordered: false, maxRetransmits: 0 })
		for (const c of [this.sure, this.quick]) {
			c.binaryType = "arraybuffer"
			c.onopen = () => this.#opened()
			c.onclose = () => this.#gone("closed")
			c.onmessage = (m) => this.#hear(c === this.sure, m.data)
		}
		this.pc.onconnectionstatechange = () => {
			if (this.pc.connectionState === "failed") this.#gone("failed")
		}
	}

	// What to send to the other end: the offer, or the answer if there is an offer. onLate(ways) comes at most once.
	async describe(offer, onLate) {
		if (offer) await this.accept({ type: "offer", sdp: offer })
		const ready = this.#gathered(onLate)
		await this.pc.setLocalDescription()
		await ready
		const { sdp } = this.pc.localDescription
		return this.hidden ? relayed(sdp) : sdp
	}

	async accept(description) {
		await this.pc.setRemoteDescription(description)
		const ways = this.ways
		this.ways = null
		for (const w of ways) await this.#way(w)
	}

	async more(ways) {
		if (!Array.isArray(ways)) return
		for (const w of ways.slice(0, 40)) {
			if (this.ways) this.ways.push(w)
			else await this.#way(w)
		}
	}

	async #way(w) {
		try {
			await this.pc.addIceCandidate(w)
		} catch {} // one that this browser cannot use
	}

	#gathered(onLate) {
		return new Promise((done) => {
			let quiet = 0
			let sent = false
			const send = () => {
				if (sent) return
				sent = true
				clearTimeout(quiet)
				clearTimeout(most)
				done()
				if (this.pc.iceGatheringState !== "complete") this.late = setTimeout(late, LATE)
			}
			const late = () => {
				clearTimeout(this.late)
				if (this.found.length && !this.open && !this.over) onLate?.(this.found)
				this.found = []
				this.pc.onicecandidate = null
			}
			const most = setTimeout(send, GATHER_MOST)
			this.pc.onicecandidate = ({ candidate }) => {
				if (!candidate) return sent ? late() : send()
				const way = candidate.toJSON()
				if (this.hidden && !(way.candidate = relayed(way.candidate))) return
				if (sent) return this.found.push(way)
				if (candidate.type === "host") return
				clearTimeout(quiet)
				quiet = setTimeout(send, GATHER_QUIET)
			}
		})
	}

	#opened() {
		if (this.open || this.over || this.sure.readyState !== "open" || this.quick.readyState !== "open") return
		this.open = true
		this.heard = this.looked = this.asked = Date.now()
		this.beat = setInterval(() => this.#look(), 1000)
		this.onOpen()
		for (const [sure, data] of this.early.splice(0)) if (!this.over) this.onWord(sure, data)
	}

	#hear(sure, data) {
		if (this.over) return
		this.heard = Date.now()
		if (typeof data === "string") {
			// answered from here and not from a timer: timers of a page that is not looked at come seldom, messages do not
			if (data === "ping") this.text("pong")
			else if (data === "bye" || data === "full") this.#gone(data)
			return
		}
		const bytes = new Uint8Array(data)
		const w = this.weather
		if (sure || !w) return this.#word(sure, bytes)
		if (Math.random() * 100 >= w.loss) setTimeout(() => this.#word(sure, bytes), w.lag + Math.random() * w.jitter)
	}

	#word(sure, bytes) {
		if (this.over) return
		if (this.open) this.onWord(sure, bytes)
		else if (this.early.length < 100) this.early.push([sure, bytes])
	}

	#look() {
		const now = Date.now()
		if (now - this.looked > SLEPT) this.heard = now
		this.looked = now
		const silent = now - this.heard
		if (silent > SILENT_MOST || (silent > SILENT && this.pc.connectionState !== "connected")) return this.#gone("silent")
		if (now - this.asked < PING) return
		this.asked = now
		this.text("ping")
	}

	text(s) {
		try {
			this.sure.send(s)
		} catch {}
	}

	send(sure, bytes) {
		if (!this.open || this.over) return
		const c = sure ? this.sure : this.quick
		if (!sure && c.bufferedAmount > BUFFER_MOST) return
		try {
			c.send(bytes)
		} catch {} // closing: onclose will tell
	}

	#gone(why) {
		if (this.over) return
		this.close()
		this.onGone(why)
	}

	// word: what the other end is told as the last thing. Closing at once could overtake it.
	close(word) {
		if (this.over) return
		this.over = true
		clearInterval(this.beat)
		clearTimeout(this.late)
		if (word && this.open) {
			this.text(word)
			setTimeout(() => this.pc.close(), 200)
		} else this.pc.close()
	}
}
