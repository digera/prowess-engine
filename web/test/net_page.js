// The net without the game: says what happens, and answers every word that begins with 1 with the same one that begins with 2.
// Open web/ over http, this page in it, and the link it shows in a second window. net_chrome.mjs does it by itself.
import { Net } from "../net.js"

const began = performance.now()
const log = (window.log = [])
const tell = (what, ...rest) => {
	log.push({ at: Math.round(performance.now() - began), what, rest })
	document.body.append([Math.round(performance.now() - began), what, ...rest].join(" ") + "\n")
}
window.words = [] // [peer, sure, bytes]
window.net = new Net({
	onRole: (role, room, link) => tell("role", role, room, link),
	onCame: (peer) => {
		tell("came", peer)
		net.send(peer, true, new Uint8Array([3, 3, 3]))
	},
	onLeft: (peer) => tell("left", peer),
	onNote: (text) => tell("note", text),
	onWord: (peer, sure, bytes) => {
		words.push([peer, sure, [...bytes.subarray(0, 8)], bytes.length])
		if (bytes[0] === 1) net.send(peer, sure, Uint8Array.from(bytes, (b, i) => (i ? b : 2)))
	},
})
net.start()
