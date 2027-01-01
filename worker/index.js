// The site is files; this answers the one question that files cannot: GET /ice, where is a TURN server, and what is today's password for it?
//
// With RELAY_ONLY = "yes" in wrangler.toml, and so it is there, the pages meet over TURN and in no other way: then no player learns
// another's address, and without a key nobody meets anybody. Without that line they talk straight to each other, and see each other's
// addresses. TURN is then only for those behind routers that let nothing through directly.
//
// Whoever puts the site up makes a TURN key in Cloudflare's dashboard (Realtime, TURN Server) and gives this worker both halves of it:
//
//     npx wrangler secret put TURN_KEY_ID
//     npx wrangler secret put TURN_KEY_API_TOKEN
//
// Cloudflare has no limit for what TURN may cost. So there is one here: with TURN_MOST_GB in wrangler.toml no password is given out any more
// once so much has gone over TURN in the last 31 days. To see how much that is, the worker needs two more secrets:
//
//     npx wrangler secret put ACCOUNT_ID       which account: `npx wrangler whoami` says it
//     npx wrangler secret put USAGE_TOKEN      an API token that may do nothing but read: Account, Account Analytics, Read
//
// If it cannot see how much it is, it gives none out either. Whoever does not want all that takes TURN_MOST_GB out.
// What it cannot do is to take back what it gave: those passwords are good until LIFE is over.
//
// They are kept by Cloudflare and are nowhere in this repository. For `wrangler dev` they go into .dev.vars, which git does not see.

const LIFE = 3 * 3600 // s. Who plays on for longer is cut off, and is back by himself some seconds later. Longer, and a stolen one is worth more
const PATIENCE = 2500 // ms, and
const PATIENCE_USAGE = 2000 // ms before that: the page waits for no more than 5 s
const USAGE_FRESH = 300e3 // ms: so long a count is good
const USAGE_STALE = 3600e3 // ms: and so long if there is no newer one to be had
const USAGE_AGAIN = 30e3 // ms after one that failed. Cloudflare answers 300 such questions in 5 minutes
const DAYS = 30 // before today: with today that is the longest month there is, so no bill can hold more than what is counted

const answer = (body, status = 200) =>
	new Response(JSON.stringify(body), {
		status,
		headers: { "content-type": "application/json", "cache-control": "no-store", "x-content-type-options": "nosniff" },
	})

// What goes over TURN is paid for by whoever owns the key, so only our own page is to have it. Browsers say where a question comes from,
// and a page cannot make them lie. A program can. LIMIT in
// wrangler.toml bounds how many passwords it gets, but not how much goes over each of them. TURN_MOST_GB bounds what comes of it.
function ours(request, url) {
	const site = request.headers.get("sec-fetch-site")
	if (site) return site === "same-origin"
	const from = request.headers.get("origin") ?? request.headers.get("referer")
	return from !== null && URL.canParse(from) && new URL(from).origin === url.origin
}

// How many bytes TURN has sent to anybody in this account: that is what is paid for. Kept as long as this copy of the worker lives; another
// one counts for itself.
const count = { bytes: 0, at: -Infinity, tried: -Infinity }

class Unread extends Error {} // with words of our own, that may go into the log

async function readUsage(env) {
	const r = await fetch("https://api.cloudflare.com/client/v4/graphql", {
		method: "POST",
		headers: { authorization: `Bearer ${env.USAGE_TOKEN}`, "content-type": "application/json" },
		body: JSON.stringify({
			query: "query ($account: string!, $from: Date!) { viewer { accounts(filter: { accountTag: $account }) { callsTurnUsageAdaptiveGroups(limit: 1, filter: { date_geq: $from }) { sum { egressBytes } } } } }",
			variables: { account: env.ACCOUNT_ID, from: new Date(Date.now() - DAYS * 86400e3).toISOString().slice(0, 10) },
		}),
		signal: AbortSignal.timeout(PATIENCE_USAGE),
	})
	if (!r.ok) throw new Unread(`status ${r.status}`)
	const { data, errors } = await r.json()
	const groups = data?.viewer?.accounts?.[0]?.callsTurnUsageAdaptiveGroups
	if (errors?.length || !Array.isArray(groups)) throw new Unread("no count in the answer")
	const bytes = groups.length ? groups[0]?.sum?.egressBytes : 0 // nothing went over it yet
	if (!Number.isFinite(bytes) || bytes < 0) throw new Unread("the count is no number")
	return bytes
}

// May another password be given out? If that cannot be known, no.
async function withinMeans(env) {
	if (env.TURN_MOST_GB === undefined) return true
	if (!env.USAGE_TOKEN || !env.ACCOUNT_ID) {
		console.error("TURN is shut: TURN_MOST_GB needs USAGE_TOKEN and ACCOUNT_ID")
		return false
	}
	if (Date.now() - count.at > USAGE_FRESH && Date.now() - count.tried > USAGE_AGAIN) {
		// two who come at once both ask: here nobody may wait for what another's question has begun
		try {
			const bytes = await readUsage(env)
			Object.assign(count, { bytes, at: Date.now() })
		} catch (e) {
			count.tried = Date.now()
			console.error("TURN usage cannot be read:", e instanceof Unread ? e.message : e?.name)
		}
	}
	if (Date.now() - count.at > USAGE_STALE) return false
	const most = Number(env.TURN_MOST_GB) * 1e9
	if (count.bytes < most) return true
	console.error(`TURN is shut: ${(count.bytes / 1e9).toFixed(1)} GB in ${DAYS + 1} days, and TURN_MOST_GB is ${env.TURN_MOST_GB}`)
	return false
}

export default {
	async fetch(request, env) {
		const url = new URL(request.url)
		if (url.pathname !== "/ice") return new Response("not here", { status: 404 })
		if (request.method !== "GET") return new Response(null, { status: 405, headers: { allow: "GET" } })
		// direct: may the players' machines talk straight to each other? The page takes only a plain yes for one
		const servers = (iceServers, status) => answer({ iceServers, direct: env.RELAY_ONLY !== "yes" }, status)
		if (!ours(request, url)) return servers([], 403)
		if (!env.TURN_KEY_ID || !env.TURN_KEY_API_TOKEN) return servers([])
		try {
			if (env.LIMIT && !(await env.LIMIT.limit({ key: request.headers.get("cf-connecting-ip") ?? "" })).success) return servers([], 429)
			if (!(await withinMeans(env))) return servers([])
			const r = await fetch(`https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(env.TURN_KEY_ID)}/credentials/generate-ice-servers`, {
				method: "POST",
				headers: { authorization: `Bearer ${env.TURN_KEY_API_TOKEN}`, "content-type": "application/json" },
				body: JSON.stringify({ ttl: LIFE }),
				signal: AbortSignal.timeout(PATIENCE),
			})
			if (!r.ok) {
				console.error("TURN says", r.status) // for the owner's log. The page only hears that there is none
				return servers([])
			}
			const { iceServers } = await r.json()
			return servers(Array.isArray(iceServers) ? iceServers : [])
		} catch (e) {
			console.error("TURN does not answer:", e?.name)
			return servers([])
		}
	},
}
