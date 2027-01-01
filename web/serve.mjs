// A small server to try the site with: node web/serve.mjs [port] [folder]. Only this machine can reach it. Not part of the site.
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { extname, join, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const port = Number(process.argv[2] ?? 8000);
const root = resolve(process.argv[3] ?? fileURLToPath(new URL("../bin/web", import.meta.url)));
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".wasm": "application/wasm", ".json": "application/json", ".svg": "image/svg+xml" };

// The same headers as over there, above all the policy of what the page may do: else it is only found out in public that something is forbidden
const rules = await readFile(join(root, "_headers"), "utf8").catch(() => "");
const HEADERS = Object.fromEntries([...rules.matchAll(/^ {2}([\w-]+): (.*?)\r?$/gm)].map(([, name, value]) => [name.toLowerCase(), value]));

createServer(async (ask, answer) => {
	let path;
	try {
		path = join(root, decodeURIComponent(new URL(ask.url, "http://x").pathname));
	} catch {
		return answer.writeHead(400).end();
	}
	if (path === join(root, "ice")) return answer.writeHead(200, { "content-type": "application/json" }).end('{"iceServers":[],"direct":true}'); // what worker/index.js says without a key and without RELAY_ONLY
	if (path !== root && !path.startsWith(root + sep)) return answer.writeHead(403).end();
	if (path.endsWith(sep) || path === root) path = join(path, "index.html");
	try {
		const bytes = await readFile(path);
		answer.writeHead(200, { "cache-control": "no-cache", ...HEADERS, "content-type": TYPES[extname(path)] ?? "application/octet-stream" }).end(bytes);
	} catch {
		answer.writeHead(404, { "content-type": "text/plain" }).end("not here\n");
	}
}).listen(port, "127.0.0.1", () => console.log(`http://127.0.0.1:${port}/  from ${root}`));
