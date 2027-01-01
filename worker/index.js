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
// They are kept by Cloudflare and are nowhere in this repository. For `wrangler dev` they go into .dev.vars, which git does not see.

const LIFE = 6 * 3600 // s: longer than anybody plays, and too short to be worth passing on
const PATIENCE = 4000 // ms: the page waits for no more than 5 s

const answer = (body, status = 200) =>
	new Response(JSON.stringify(body), {
		status,
		headers: { "content-type": "application/json", "cache-control": "no-store", "x-content-type-options": "nosniff" },
	})

// What goes over TURN is paid for by whoever owns the key, so only our own page is to have it. Browsers say where a question comes from,
// and a page cannot make them lie. A program can. LIMIT in
// wrangler.toml bounds how many passwords it gets, but not how much goes over each of them: whoever puts a key here looks at its usage in the
// dashboard now and then, and deletes it there if somebody else has found it.
function ours(request, url) {
	const site = request.headers.get("sec-fetch-site")
	if (site) return site === "same-origin"
	const from = request.headers.get("origin") ?? request.headers.get("referer")
	return from !== null && URL.canParse(from) && new URL(from).origin === url.origin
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
