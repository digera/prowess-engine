// The room is a code, and the code is a key. Whoever has the link can read what is said about the room and answer it; a relay that carries
// it sees one tag, which does not lead back to the code, and noise. That matters: an offer holds people's IP addresses.

import { hex } from "./curve.js"

// 32 signs, none of which is taken for another: no I, O, 0 or 1. Ten of them are 50 bits
export const SIGNS = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
export const CODE = 10
const SALT = "prowess brawl 1" // no secret, only another one than other programs have
const ROUNDS = 200000 // about 50 ms, and whoever wants to try all codes needs it for each one
const OLD = 600e3 // ms: older than this is not listened to, nor from further ahead. So far apart may two clocks be

const text = new TextEncoder()

export const makeCode = () => Array.from(crypto.getRandomValues(new Uint8Array(CODE)), (b) => SIGNS[b & 31]).join("")

// What somebody typed or pasted, or "" if it cannot be a code.
export function readCode(s) {
	const code = s.toUpperCase().replace(/[^0-9A-Z]/g, "")
	return code.length === CODE && [...code].every((c) => SIGNS.includes(c)) ? code : ""
}

export class Secret {
	static async of(code) {
		const from = await crypto.subtle.importKey("raw", text.encode(code), "PBKDF2", false, ["deriveBits"])
		const root = await crypto.subtle.deriveBits({ name: "PBKDF2", hash: "SHA-256", salt: text.encode(SALT), iterations: ROUNDS }, from, 256)
		// two that have nothing to do with each other: the tag is there for all to see
		const hkdf = await crypto.subtle.importKey("raw", root, "HKDF", false, ["deriveKey", "deriveBits"])
		const as = (info) => ({ name: "HKDF", hash: "SHA-256", salt: new Uint8Array(), info: text.encode(info) })
		const s = new Secret()
		s.tag = hex(new Uint8Array(await crypto.subtle.deriveBits(as("tag"), hkdf, 128)))
		s.key = await crypto.subtle.deriveKey(as("key"), hkdf, { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"])
		s.seen = new Map() // of each one who speaks, which of his messages have been heard, and until when that matters
		return s
	}

	// m.from says who speaks, and m.n counts what he says: by these two a repeated one is known.
	async seal(m) {
		const iv = crypto.getRandomValues(new Uint8Array(12))
		const plain = text.encode(JSON.stringify({ ...m, t: Date.now() }))
		const secret = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, this.key, plain))
		let s = ""
		for (const b of iv) s += String.fromCharCode(b)
		for (const b of secret) s += String.fromCharCode(b)
		return btoa(s)
	}

	// null for what is not for us, or old, or was here before. No word about it: anybody may write to the tag.
	async open(content) {
		let m
		try {
			const all = Uint8Array.from(atob(content), (c) => c.charCodeAt(0))
			m = JSON.parse(new TextDecoder().decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: all.subarray(0, 12) }, this.key, all.subarray(12))))
		} catch {
			return null
		}
		const now = Date.now()
		if (typeof m?.from !== "string" || !Number.isInteger(m.n) || !(Math.abs(now - m.t) < OLD)) return null
		const which = m.from + "/" + m.n
		if (this.seen.has(which)) return null
		this.seen.set(which, now + 2 * OLD)
		for (const [k, until] of this.seen) {
			if (until > now) break // they are in the order they came
			this.seen.delete(k)
		}
		return m
	}
}
