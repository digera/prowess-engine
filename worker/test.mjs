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
			assert.deepEqual(JSON.parse(asked[0].body), { ttl: 10800 })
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

// A worker that has counted nothing yet, and Cloudflare with so much on its count. What it is asked goes into asked.
let copies = 0
async function counted(say, run) {
	const { default: fresh } = await import(`./index.js?${++copies}`)
	const [real, log, clock] = [globalThis.fetch, console.error, Date.now]
	const asked = { usage: [], turn: 0, log: [] }
	let later = 0
	Date.now = () => clock() + later
	console.error = (...a) => asked.log.push(a.join(" "))
	globalThis.fetch = async (url, init) => {
		if (url.startsWith("https://rtc.live.cloudflare.com/")) return asked.turn++, Response.json({ iceServers: TURN })
		asked.usage.push({ url, ...init })
		return say.now()
	}
	const env = { ...KEYS, RELAY_ONLY: "yes", TURN_MOST_GB: "500", ACCOUNT_ID: "account", USAGE_TOKEN: "very-secret" }
	const open = async (more) => {
		const r = await fresh.fetch(new Request(SITE + "/ice", { headers: { "sec-fetch-site": "same-origin" } }), { ...env, ...more })
		const said = await r.json()
		assert.equal(said.direct, false)
		return said.iceServers.length > 0
	}
	try {
		await run({ open, asked, wait: (ms) => (later += ms) })
	} finally {
		globalThis.fetch = real
		console.error = log
		Date.now = clock
	}
}
const usage = (...sums) => () => Response.json({ data: { viewer: { accounts: [{ callsTurnUsageAdaptiveGroups: sums.map((egressBytes) => ({ sum: { egressBytes } })) }] } }, errors: null })

test("below the limit there are passwords, from the limit on none, and Cloudflare is not even asked for one", async () => {
	for (const [bytes, good] of [[[], true], [[0], true], [[499.9e9], true], [[500e9], false], [[9e12], false]])
		await counted({ now: usage(...bytes) }, async ({ open, asked }) => {
			assert.equal(await open(), good, String(bytes))
			assert.equal(asked.turn, good ? 1 : 0)
			assert.equal(asked.log.some((l) => /TURN is shut/.test(l)), !good)
		})
})

test("it counts the longest month there is, with a token that goes nowhere else, and not at every question", () =>
	counted({ now: usage(1e9) }, async ({ open, asked, wait }) => {
		for (let i = 0; i < 5; i++) assert.ok(await open())
		assert.equal(asked.usage.length, 1)
		const [{ url, headers, body }] = asked.usage
		assert.equal(url, "https://api.cloudflare.com/client/v4/graphql")
		assert.equal(headers.authorization, "Bearer very-secret")
		const { account, from } = JSON.parse(body).variables
		assert.equal(account, "account")
		assert.equal(Math.round((Date.parse(new Date().toISOString().slice(0, 10)) - Date.parse(from)) / 86400e3), 30)
		wait(301e3)
		assert.ok(await open())
		assert.equal(asked.usage.length, 2)
	}))

test("it shuts within minutes of going over, and opens when that is long ago", async () => {
	const say = { now: usage(499e9) }
	await counted(say, async ({ open, wait }) => {
		assert.ok(await open())
		say.now = usage(501e9)
		wait(301e3)
		assert.ok(!(await open()))
		say.now = usage(20e9)
		wait(301e3)
		assert.ok(await open())
	})
})

test("what cannot be counted is shut, and an old count is good for an hour", async () => {
	const broken = [
		() => new Response("very-secret", { status: 403 }),
		() => new Response("<html>", { status: 200 }),
		() => Response.json({ data: null, errors: [{ message: "very-secret" }] }),
		() => Response.json({ data: { viewer: { accounts: [] } } }),
		usage("many"),
		usage(-1),
		usage(null),
		() => {
			throw new Error("very-secret")
		},
	]
	for (const now of broken)
		await counted({ now }, async ({ open, asked }) => {
			assert.ok(!(await open()))
			assert.ok(!(await open()))
			assert.equal(asked.usage.length, 1, "and it does not ask again at once")
			assert.equal(asked.turn, 0)
			assert.ok(asked.log.length && !asked.log.join().includes("secret"))
		})
	const say = { now: usage(1e9) }
	await counted(say, async ({ open, wait }) => {
		assert.ok(await open())
		say.now = broken[0]
		wait(1800e3)
		assert.ok(await open())
		wait(1801e3)
		assert.ok(!(await open()))
		say.now = usage(1e9)
		wait(31e3)
		assert.ok(await open())
	})
})

test("a limit that is nonsense or cannot be watched shuts, and without one there is none", () =>
	counted({ now: usage(1) }, async ({ open, asked }) => {
		for (const more of [{ TURN_MOST_GB: "" }, { TURN_MOST_GB: "much" }, { USAGE_TOKEN: undefined }, { ACCOUNT_ID: undefined }]) assert.ok(!(await open(more)), JSON.stringify(more))
		const before = asked.usage.length
		assert.ok(await open({ TURN_MOST_GB: undefined, USAGE_TOKEN: undefined }))
		assert.equal(asked.usage.length, before)
	}))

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
