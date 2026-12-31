// Plays what the mixer has made ahead (see web/sound.js). Every piece says at which sample of the card's clock it begins, so nobody has to count
// who is how far, and what comes too late is left out.
const LONG = 1 << 15; // samples, 0.7 s: more is never made ahead

registerProcessor("speaker", class extends AudioWorkletProcessor {
	constructor() {
		super();
		this.ring = [new Float32Array(LONG), new Float32Array(LONG)];
		this.until = 0; // there is sound up to this sample
		this.open = 0; // 0..1: a gap is not a click, it fades out and in again
		this.last = [0, 0];
		this.port.onmessage = ({ data: { at, wave } }) => {
			for (let i = 0; i < wave.length / 2; i++) {
				const k = (at + i) % LONG;
				this.ring[0][k] = wave[i * 2];
				this.ring[1][k] = wave[i * 2 + 1];
			}
			this.until = at + wave.length / 2;
		};
	}
	process(_, [out]) {
		for (let i = 0; i < out[0].length; i++) {
			const now = currentFrame + i, there = now < this.until;
			this.open = Math.min(1, Math.max(0, this.open + (there ? 1 : -1) / 128));
			for (let c = 0; c < 2; c++) {
				if (there) this.last[c] = this.ring[c][now % LONG];
				if (out[c]) out[c][i] = this.last[c] * this.open;
			}
		}
		return true;
	}
});
