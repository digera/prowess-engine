// Signing as Nostr wants it: BIP-340, Schnorr over secp256k1. A relay passes nothing along that is not signed, so every page makes up a key,
// signs with it and forgets it. Nothing hangs on that key, no money and no name: that is why this may take its time by the bits of it, which
// a wallet must not.

const P = 2n ** 256n - 2n ** 32n - 977n // of the field
const N = 0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141n // of the points
const G = [
	0x79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798n,
	0x483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8n,
	1n,
]
const NOWHERE = [0n, 1n, 0n]

const mod = (a, m = P) => {
	const r = a % m
	return r < 0n ? r + m : r
}

function inverse(a, m = P) {
	let [r, s, x, y] = [mod(a, m), m, 1n, 0n]
	while (r > 1n) {
		const q = s / r;
		[r, s] = [s - q * r, r];
		[x, y] = [y - q * x, x]
	}
	return mod(x, m)
}

// Points are [X, Y, Z] for (X/Z^2, Y/Z^3): then only the last step has to divide.
function twice([x, y, z]) {
	if (z === 0n || y === 0n) return NOWHERE
	const yy = mod(y * y)
	const s = mod(4n * x * yy)
	const m = mod(3n * x * x)
	const x3 = mod(m * m - 2n * s)
	return [x3, mod(m * (s - x3) - 8n * yy * yy), mod(2n * y * z)]
}

function add(a, b) {
	if (a[2] === 0n) return b
	if (b[2] === 0n) return a
	const [za, zb] = [mod(a[2] * a[2]), mod(b[2] * b[2])]
	const [ua, ub] = [mod(a[0] * zb), mod(b[0] * za)]
	const [sa, sb] = [mod(a[1] * zb * b[2]), mod(b[1] * za * a[2])]
	const [h, r] = [mod(ub - ua), mod(sb - sa)]
	if (h === 0n) return r === 0n ? twice(a) : NOWHERE
	const hh = mod(h * h)
	const hhh = mod(h * hh)
	const v = mod(ua * hh)
	const x = mod(r * r - hhh - 2n * v)
	return [x, mod(r * (v - x) - sa * hhh), mod(a[2] * b[2] * h)]
}

function times(p, k) {
	let sum = NOWHERE
	for (; k > 0n; k >>= 1n, p = twice(p)) if (k & 1n) sum = add(sum, p)
	return sum
}

function flat([x, y, z]) {
	const i = inverse(z)
	const ii = mod(i * i)
	return [mod(x * ii), mod(y * ii * i)]
}

export const hex = (bytes) => Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("")
export const unhex = (text) => Uint8Array.from(text.match(/../g) ?? [], (b) => parseInt(b, 16))
const number = (bytes) => BigInt("0x" + (hex(bytes) || "0"))
const bytes32 = (n) => unhex(n.toString(16).padStart(64, "0"))

function join(...parts) {
	const all = new Uint8Array(parts.reduce((n, p) => n + p.length, 0))
	let at = 0
	for (const p of parts) {
		all.set(p, at)
		at += p.length
	}
	return all
}

export const sha256 = async (bytes) => new Uint8Array(await crypto.subtle.digest("SHA-256", bytes))

async function hash(name, ...parts) {
	const tag = await sha256(new TextEncoder().encode(name))
	return sha256(join(tag, tag, ...parts))
}

// The secret number, and the public one that goes with it. BIP-340 wants the point whose y is even, so the secret may have to turn over.
export function pair(secret) {
	const d = number(secret)
	if (d === 0n || d >= N) throw new Error("not a key")
	const [x, y] = flat(times(G, d))
	return { d: y & 1n ? N - d : d, open: bytes32(x) }
}

export function anyPair() {
	for (;;) {
		try {
			return pair(crypto.getRandomValues(new Uint8Array(32)))
		} catch {} // one time in 2^128
	}
}

export async function sign(keys, message, salt = crypto.getRandomValues(new Uint8Array(32))) {
	const mask = await hash("BIP0340/aux", salt)
	const t = bytes32(keys.d).map((b, i) => b ^ mask[i])
	const once = mod(number(await hash("BIP0340/nonce", t, keys.open, message)), N)
	if (once === 0n) throw new Error("no luck")
	const [x, y] = flat(times(G, once))
	const k = y & 1n ? N - once : once
	const r = bytes32(x)
	const e = mod(number(await hash("BIP0340/challenge", r, keys.open, message)), N)
	return join(r, bytes32(mod(k + e * keys.d, N)))
}

export async function holds(open, message, signature) {
	if (open.length !== 32 || signature.length !== 64) return false
	const x = number(open)
	const r = number(signature.subarray(0, 32))
	const s = number(signature.subarray(32))
	if (x >= P || r >= P || s >= N) return false
	const cube = mod(x * x * x + 7n)
	let y = 1n
	for (let base = cube, k = (P + 1n) / 4n; k > 0n; k >>= 1n, base = mod(base * base)) if (k & 1n) y = mod(y * base)
	if (mod(y * y) !== cube) return false
	const e = mod(number(await hash("BIP0340/challenge", signature.subarray(0, 32), open, message)), N)
	const p = add(times(G, s), times([x, y & 1n ? P - y : y, 1n], N - e))
	if (p[2] === 0n) return false
	const [px, py] = flat(p)
	return !(py & 1n) && px === r
}
