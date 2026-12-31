#+build !js
package sound

import "core:c"
import "core:os"
import sdl "vendor:sdl3"

Speaker :: struct {
	stream: ^sdl.AudioStream,
}

speaker_open :: proc(s: ^Speaker, m: ^Mixer) -> bool {
	s.stream = sdl.OpenAudioDeviceStream(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, &sdl.AudioSpec{format = .F32, channels = 2, freq = RATE}, proc "c" (m: rawptr, stream: ^sdl.AudioStream, more, _: c.int) {
		buf: [2048]f32
		left := int(more) / size_of(f32)
		for left > 0 {
			n := min(left, len(buf)) &~ 1
			if n == 0 do break
			mix((^Mixer)(m), buf[:n])
			_ = sdl.PutAudioStreamData(stream, &buf, c.int(n * size_of(f32)))
			left -= n
		}
	}, m)
	return s.stream != nil && sdl.ResumeAudioStreamDevice(s.stream)
}

speaker_close :: proc(s: ^Speaker) {
	if s.stream != nil do sdl.DestroyAudioStream(s.stream)
	s.stream = nil
}

// The same sound into a file, for those who test without ears: 16 bits, stereo.
wav_save :: proc(path: string, samples: []f32) -> bool {
	out := make([dynamic]u8)
	defer delete(out)
	word :: proc(out: ^[dynamic]u8, v: u32) {append(out, u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24))}
	bytes := u32(len(samples) * 2)
	append(&out, "RIFF")
	word(&out, 36 + bytes)
	append(&out, "WAVEfmt ")
	word(&out, 16)
	word(&out, 1 | 2 << 16)
	word(&out, RATE)
	word(&out, RATE * 4)
	word(&out, 4 | 16 << 16)
	append(&out, "data")
	word(&out, bytes)
	for s in samples {
		v := u16(i16(clamp(s, -1, 1) * 32767))
		append(&out, u8(v), u8(v >> 8))
	}
	return os.write_entire_file(path, out[:]) == nil
}

