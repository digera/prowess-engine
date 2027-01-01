// node --test web/test/net.test.mjs
// What of the net can be tried without a browser and without a relay: signing, the code of a room, and relays that behave badly.
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"

import { hex, holds, pair, sign, unhex } from "../net/curve.js"
import { relayed, routes } from "../net/line.js"
import { KIND, RELAYS, Relays } from "../net/relays.js"
import { makeCode, readCode, Secret, SIGNS } from "../net/secret.js"

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))

// the official ones: github.com/bitcoin/bips, bip-0340/test-vectors.csv
test("signs and checks as BIP-340 says", async () => {
	const rows = readFileSync(new URL("net_bip340.csv", import.meta.url), "utf8").trim().split(/\r?\n/).slice(1)
	assert.equal(rows.length, 19)
	for (const row of rows) {
		const [index, secret, open, salt, message, signature, good] = row.split(",")
		assert.equal(await holds(unhex(open), unhex(message), unhex(signature)), good === "TRUE", "row " + index)
		if (!secret) continue
		const keys = pair(unhex(secret))
		assert.equal(hex(keys.open).toUpperCase(), open, "row " + index)
		assert.equal(hex(await sign(keys, unhex(message), unhex(salt))).toUpperCase(), signature, "row " + index)
	}
})

test("a code is ten signs that cannot be mixed up, however it is typed", () => {
	assert.equal(new Set(SIGNS).size, 32)
	for (let i = 0; i < 200; i++) assert.equal(readCode(makeCode()).length, 10)
	assert.equal(readCode(" abcde-fghjk "), "ABCDEFGHJK")
	for (const bad of ["", "ABCDEFGHJ", "ABCDEFGHJKL", "ABCDEFGHI2", "ABCDEFGHJ0"]) assert.equal(readCode(bad), "")
})

test("only who knows the room reads it, and only once, and only while it is new", async () => {
	const [a, b, other] = await Promise.all([Secret.of("ABCDEFGHJK"), Secret.of("ABCDEFGHJK"), Secret.of("ABCDEFGHJL")])
	assert.equal(a.tag, b.tag)
	assert.notEqual(a.tag, other.tag)
	const said = await a.seal({ kind: "offer", from: "me", n: 0, sdp: "candidate 192.168.1.17" })
	const clear = Buffer.from(said, "base64").toString("latin1")
	for (const s of ["192.168", "ABCDEFGHJK", "offer"]) assert.ok(!said.includes(s) && !clear.includes(s) && !a.tag.includes(s))
	assert.equal(await other.open(said), null)
	assert.equal((await b.open(said)).sdp, "candidate 192.168.1.17")
	assert.equal(await b.open(said), null, "a second time")
	const bent = Buffer.from(said, "base64")
	bent[20] ^= 1
	for (const bad of ["", "?", "AAAA", bent.toString("base64"), said.slice(0, 30)]) assert.equal(await b.open(bad), null)
	const real = Date.now
	try {
		Date.now = () => real() - 700e3
		const old = await a.seal({ from: "me", n: 1 })
		Date.now = () => real() + 700e3
		const early = await a.seal({ from: "me", n: 2 })
		Date.now = real
		assert.equal(await b.open(old), null)
		assert.equal(await b.open(early), null)
	} finally {
		Date.now = real
	}
})

// Relays in the same process: "dead" never opens, "rude" says rubbish, "strict" shuts the door, "late" opens after the others.
test("an event comes once, whoever brings it, and one bad relay does no harm", async () => {
	const subs = new Set()
	const real = globalThis.WebSocket
	let dials = 0
	globalThis.WebSocket = class {
		constructor(url) {
			this.url = url
			dials++
			if (url === "dead") setTimeout(() => this.onerror?.(), 5)
			else setTimeout(() => this.onopen?.(), url === "late" ? 80 : 5)
		}
		back(...m) {
			setTimeout(() => this.onmessage?.({ data: JSON.stringify(m) }), 1)
		}
		send(text) {
			const m = JSON.parse(text)
			if (this.url === "rude") for (const data of ["{", "null", "7", '["EVENT"]', '["EVENT","room",{"id":4}]']) this.onmessage?.({ data })
			if (this.url === "strict") return this.back("CLOSED", "room", "auth-required")
			if (m[0] === "REQ") {
				subs.add(this)
				this.tag = m[2]["#t"][0]
				this.back("EOSE", "room")
			} else for (const s of subs) if (s.url === this.url && s.tag === m[1].tags[0][1]) s.back("EVENT", "room", m[1])
		}
		close() {
			subs.delete(this)
		}
	}
	try {
		const urls = ["dead", "rude", "strict", "one", "late"]
		const heard = []
		const own = []
		const a = new Relays({ tag: "x", urls, onWord: (w) => own.push(w) })
		const b = new Relays({ tag: "x", urls, onWord: (w, late) => heard.push([w, late]) })
		b.open()
		await sleep(150)
		a.open()
		await sleep(30)
		await a.say("hello", true)
		await sleep(150)
		assert.deepEqual(heard, [["hello", false]])
		assert.deepEqual(own, [], "nobody hears himself")
		assert.equal(a.count, 3)
		const before = dials
		await sleep(1400)
		assert.ok(dials > before, "what is dead is tried again")
		a.close()
		b.close()
		const after = dials
		await sleep(2600)
		assert.equal(dials, after, "but not once it is closed")
	} finally {
		globalThis.WebSocket = real
	}
})

test("nobody is met directly unless the site says so", () => {
	const stun = [{ urls: "stun:a" }]
	const turn = { urls: ["stun:b", "turn:b?transport=udp", "turns:b"], username: "u", credential: "c" }
	assert.deepEqual(routes({ iceServers: [], direct: true }, stun), { iceServers: stun })
	assert.deepEqual(routes({ iceServers: [turn], direct: true }, stun), { iceServers: [turn] })
	const hidden = { iceServers: [{ ...turn, urls: ["turn:b?transport=udp", "turns:b"] }], iceTransportPolicy: "relay" }
	assert.deepEqual(routes({ iceServers: [{ urls: "stun:b" }, turn], direct: false }, stun), hidden)
	assert.deepEqual(routes({ iceServers: [turn] }, stun), hidden)
	for (const said of [null, undefined, "", [], {}, { iceServers: [] }, { iceServers: [], direct: false }, { direct: "true" }, { iceServers: [null, {}, { urls: "stun:b" }] }]) assert.equal(routes(said, stun), null, JSON.stringify(said))
})

test("and then no address leaves the page but the relay's", () => {
	const host = "candidate:1 1 udp 2122260223 192.168.1.17 5000 typ host generation 0"
	const seen = "candidate:2 1 udp 1686052607 203.0.113.9 5000 typ srflx raddr 192.168.1.17 rport 5000"
	const relay = "candidate:3 1 udp 41885439 198.51.100.4 6000 typ relay raddr 203.0.113.9 rport 5000 generation 0"
	const clean = relay.replace("203.0.113.9 rport 5000", "0.0.0.0 rport 0")
	assert.equal(relayed(host), "")
	assert.equal(relayed(seen), "")
	assert.equal(relayed(relay), clean)
	const sdp = ["v=0", "c=IN IP4 198.51.100.4", ...[host, seen, relay].map((c) => "a=" + c), "a=mid:0", ""].join("\r\n")
	assert.equal(relayed(sdp), ["v=0", "c=IN IP4 198.51.100.4", "a=" + clean, "a=mid:0", ""].join("\r\n"))
})

test("the page may go to every relay, and to nothing that is none", () => {
	const headers = readFileSync(new URL("../_headers", import.meta.url), "utf8")
	assert.deepEqual(headers.match(/wss:\/\/[^\s;]+/g).sort(), [...RELAYS].sort())
	assert.ok(KIND >= 20000 && KIND < 30000)
})
