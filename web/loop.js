// A wire between the tabs of one browser, for trying a game without any net: ?wire=loop. Who is there first is the host. It is asked and answers
// just as web/net.js does.
const ROLE = { alone: 0, host: 1, guest: 2 };
const HOST = 1; // what a guest calls the host

export class Net {
	constructor(ears) {
		this.ears = ears;
		this.me = crypto.randomUUID();
		this.guests = new Map(); // from a tab's name to its number
		this.last = 0;
	}

	start() {
		const room = new URLSearchParams(location.search).get("room") || "loop";
		this.tie = new BroadcastChannel("prowess " + room);
		this.tie.onmessage = ({ data }) => this.hear(data);
		this.tie.postMessage({ is: "anybody", from: this.me });
		this.ears.onNote("looking for the host");
		this.wait = setTimeout(() => {
			this.role = ROLE.host;
			this.ears.onRole(ROLE.host, room, location.href);
			this.ears.onNote("waiting for others");
		}, 400); // ms: a tab next door answers sooner
	}

	hear({ is, from, to, sure, bytes }) {
		if (to && to !== this.me) return;
		if (is === "anybody" && this.role === ROLE.host) {
			this.guests.set(from, ++this.last);
			this.tie.postMessage({ is: "welcome", from: this.me, to: from });
			this.ears.onCame(this.last);
			this.ears.onNote("");
		} else if (is === "welcome" && !this.role) {
			clearTimeout(this.wait);
			this.role = ROLE.guest;
			this.host = from;
			this.ears.onRole(ROLE.guest, "loop", "");
			this.ears.onCame(HOST);
			this.ears.onNote("");
		} else if (is === "word") {
			const peer = this.role === ROLE.guest ? HOST : this.guests.get(from);
			if (peer) this.ears.onWord(peer, sure, bytes);
		} else if (is === "bye") {
			if (this.role === ROLE.guest && from === this.host) this.ears.onLeft(HOST);
			if (this.guests.has(from)) {
				this.ears.onLeft(this.guests.get(from));
				this.guests.delete(from);
			}
		}
	}

	send(peer, sure, bytes) {
		const word = (to) => this.tie.postMessage({ is: "word", from: this.me, to, sure, bytes });
		if (this.role === ROLE.guest) word(this.host);
		else for (const [who, number] of this.guests) if (!peer || peer === number) word(who);
	}

	stop() {
		clearTimeout(this.wait);
		this.tie?.postMessage({ is: "bye", from: this.me });
		this.tie?.close();
	}
}
