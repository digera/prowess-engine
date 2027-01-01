// node --test worker/test.mjs
import assert from "node:assert/strict"
import { test } from "node:test"

import worker from "./index.js"

const SITE = "https://brawl.example"
const KEYS = { TURN_KEY_ID: "id-of-the-key", TURN_KEY_API_TOKEN: "very-secret" }
const TURN = [{ urls: ["stun:a"] }, { urls: ["turn:a"], username: "u", credential: "c" }]
const ask = (env, headers = { "sec-fetch-site": "same-origin" }, path = "/ice", method = "GET") =>
	worker.fetch(new Request(SITE + path, { headers, method }), env)

// answers instead of Cloudflare, and says how it was asked
async function withTurn(reply, run) {
	const [real, log] = [globalThis.fetch, console.error]
	const asked = []
	globalThis.fetch = async (url, init) => {
		asked.push({ url, ...init })
		return reply()
	}
	console.error = (...a) => asked.push({ log: a.join(" ") })
	try {
		await run(asked)
	} finally {
		globalThis.fetch = real
		console.error = log
	}
}

test("without a key there is no TURN, and nobody is asked", () =>
	withTurn(null, async (asked) => {
		for (const env of [{}, { TURN_KEY_ID: "x" }, { TURN_KEY_API_TOKEN: "x" }]) {
			const r = await ask(env)
			assert.equal(r.status, 200)
			assert.deepEqual(await r.json(), { iceServers: [], direct: true })
		}
		assert.equal(asked.length, 0)
	}))

test("with one it hands on what Cloudflare gives, for some hours, and nobody keeps it", () =>
	withTurn(
		() => Response.json({ iceServers: TURN }, { status: 201 }),
		async (asked) => {
			const r = await ask(KEYS)
			assert.equal(r.headers.get("cache-control"), "no-store")
			assert.deepEqual(await r.json(), { iceServers: TURN, direct: true })
			assert.equal(asked[0].url, "https://rtc.live.cloudflare.com/v1/turn/keys/id-of-the-key/credentials/generate-ice-servers")
			assert.equal(asked[0].method, "POST")
			assert.equal(asked[0].headers.authorization, "Bearer very-secret")
			assert.deepEqual(JSON.parse(asked[0].body), { ttl: 21600 })
		},
	))

test("where all is to go over the relay, no answer allows anything else, whatever goes wrong", async () => {
	const env = { ...KEYS, RELAY_ONLY: "yes" }
	const none = { iceServers: [], direct: false }
	await withTurn(
		() => Response.json({ iceServers: TURN }),
		async () => {
			assert.deepEqual(await (await ask(env)).json(), { iceServers: TURN, direct: false })
			assert.deepEqual(await (await ask({ RELAY_ONLY: "yes" })).json(), none)
			assert.deepEqual(await (await ask(env, {})).json(), none)
			assert.deepEqual(await (await ask({ ...env, LIMIT: { limit: async () => ({ success: false }) } })).json(), none)
		},
	)
	await withTurn(() => new Response("", { status: 500 }), async () => assert.deepEqual(await (await ask(env)).json(), none))
})

test("only our own page may ask", () =>
	withTurn(
		() => Response.json({ iceServers: TURN }),
		async (asked) => {
			const bad = [{}, { "sec-fetch-site": "cross-site" }, { "sec-fetch-site": "same-site" }, { "sec-fetch-site": "none" }, { origin: "https://other.example" }, { referer: SITE + ".evil.example/" }, { origin: "null" }]
			for (const h of bad) assert.equal((await ask(KEYS, h)).status, 403, JSON.stringify(h))
			assert.equal(asked.length, 0)
			for (const h of [{ origin: SITE }, { referer: SITE + "/?x=1" }]) assert.equal((await ask(KEYS, h)).status, 200, JSON.stringify(h))
			assert.equal((await ask(KEYS, undefined, "/ice", "POST")).status, 405)
			assert.equal((await ask(KEYS, undefined, "/other")).status, 404)
			assert.equal((await ask({ ...KEYS, LIMIT: { limit: async () => ({ success: false }) } })).status, 429)
		},
	))

test("what goes wrong with the key stays in the owner's log", async () => {
	const replies = [
		() => new Response("token very-secret is revoked", { status: 401 }),
		() => new Response("<html>", { status: 200 }),
		() => Response.json({ errors: ["very-secret"] }),
		() => {
			throw new Error("very-secret")
		},
	]
	for (const reply of replies)
		await withTurn(reply, async (asked) => {
			const r = await ask(KEYS)
			const text = await r.text()
			assert.equal(r.status, 200)
			assert.deepEqual(JSON.parse(text), { iceServers: [], direct: true })
			assert.ok(!JSON.stringify(asked.filter((a) => a.log)).includes("secret"))
		})
})
