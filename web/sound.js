// From the mixer to the sound card. All of the game has only one thread here, so nobody is there to answer when the card asks for more: it is
// made a little ahead of time instead.
const RATE = 48000; // samples a second, as in src/engine/sound
const AHEAD = 0.06; // seconds. Longer than from one picture to the next, or it stutters; and no longer, or one hears it late
const AHEAD_MOST = 0.25; // so much on a machine that is slow to draw
const MOST = 2048; // samples a call

export class Sound {
	constructor(game) {
		this.game = game;
		this.made = 0; // up to this sample
		this.ahead = AHEAD; // seconds
		this.last = 0; // when it was asked for the last time
	}

	// To be called from a press: before that a page may not make a sound.
	async start() {
		if (this.card) return this.card.state === "running" || this.card.resume();
		this.card = new AudioContext({ sampleRate: RATE, latencyHint: "interactive" });
		try {
			await this.card.audioWorklet.addModule("speaker.js");
			this.speaker = new AudioWorkletNode(this.card, "speaker", { numberOfInputs: 0, outputChannelCount: [2] });
			this.speaker.connect(this.card.destination);
		} catch (why) {
			console.warn("playing without sound:", why);
		}
	}

	// After the ticks: makes what is still wanting.
	push() {
		const on = this.speaker && this.card.state === "running";
		this.game.hear(on ? 1 : 0);
		if (!on) return;
		const now = Math.floor(this.card.currentTime * RATE);
		this.made = Math.max(this.made, now);
		const gap = (now - this.last) / RATE;
		this.last = now;
		// at once if pictures come slowly, and back again without haste
		this.ahead = Math.min(Math.max(AHEAD, gap * 1.4, this.ahead - gap * 0.02), AHEAD_MOST);
		while (this.made < now + this.ahead * RATE) {
			const count = Math.min(MOST, Math.ceil(now + this.ahead * RATE - this.made));
			const at = this.game.mix(count);
			const wave = new Float32Array(this.game.memory.buffer, at, count * 2).slice();
			this.speaker.port.postMessage({ at: this.made, wave }, [wave.buffer]);
			this.made += count;
		}
	}
}
