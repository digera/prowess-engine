// STAND-IN. The real one finds others by Nostr and speaks to them by WebRTC; this one only says that nobody is there. What it is asked, and
// what it answers, is the same: see src/engine/world/wire.odin.
export class Net {
	constructor(ears) { this.ears = ears; }
	start() { this.ears.onRole(0, "", ""); }
	send() {}
	stop() {}
}
