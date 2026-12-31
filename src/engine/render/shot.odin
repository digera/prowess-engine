#+build !js
package render

import "core:c"
import "core:strings"
import "vendor:stb/image"
import "vendor:wgpu"

import "prowess:world"

// A picture in memory, three bytes to a point.
Shot :: struct {
	w, h: int,
	px:   []u8,
}

// Waits for the GPU and hands over what is in a buffer.
@(private)
fetch :: proc(g: ^Gpu, buf: wgpu.Buffer, size: u64) -> (bytes: []u8, ok: bool) {
	state := 0
	wgpu.BufferMapAsync(buf, {.Read}, 0, uint(size), {mode = .AllowSpontaneos, userdata1 = &state, callback = proc "c" (status: wgpu.MapAsyncStatus, _: string, u1, _: rawptr) {
			(^int)(u1)^ = status == .Success ? 1 : 2
		}})
	for state == 0 do wgpu.DevicePoll(g.device, true)
	if state != 1 do return
	return wgpu.BufferGetConstMappedRange(buf, 0, uint(size)), true
}

shoot :: proc(r: ^Renderer, w: ^world.World, size: [2]u32, care: Care, allocator := context.allocator) -> (s: Shot, ok: bool) {
	g := r.g
	t: Target
	target(r, &t, size.x, size.y, g.format, {.RenderAttachment, .CopySrc})
	defer target_end(&t)
	render(r, w, 1, t.view, size, care)
	row := (size.x * 4 + 255) / 256 * 256
	bytes := u64(row) * u64(size.y)
	buf := wgpu.DeviceCreateBuffer(g.device, &{usage = {.MapRead, .CopyDst}, size = bytes})
	defer wgpu.BufferRelease(buf)
	enc := wgpu.DeviceCreateCommandEncoder(g.device)
	wgpu.CommandEncoderCopyTextureToBuffer(enc, &{texture = t.tex, aspect = .All}, &{buffer = buf, layout = {bytesPerRow = row, rowsPerImage = size.y}}, &{size.x, size.y, 1})
	cmd := wgpu.CommandEncoderFinish(enc)
	wgpu.QueueSubmit(g.queue, {cmd})
	wgpu.CommandBufferRelease(cmd)
	wgpu.CommandEncoderRelease(enc)
	src := fetch(g, buf, bytes) or_return
	s = {int(size.x), int(size.y), make([]u8, int(size.x * size.y * 3), allocator)}
	swap := g.format == .BGRA8Unorm
	for y in 0 ..< s.h do for x in 0 ..< s.w {
		from := src[y * int(row) + x * 4:][:3]
		to := s.px[(y * s.w + x) * 3:][:3]
		to[0], to[1], to[2] = swap ? from[2] : from[0], from[1], swap ? from[0] : from[2]
	}
	wgpu.BufferUnmap(buf)
	return s, g.errors == 0
}

// Many pictures of one size on one sheet: a whole test in one look.
sheet :: proc(shots: []Shot, across: int, allocator := context.allocator) -> (s: Shot) {
	if len(shots) == 0 do return
	GAP :: 4
	n := min(across, len(shots))
	rows := (len(shots) + n - 1) / n
	s.w, s.h = n * (shots[0].w + GAP) - GAP, rows * (shots[0].h + GAP) - GAP
	s.px = make([]u8, s.w * s.h * 3, allocator)
	for one, i in shots do for y in 0 ..< one.h {
		at := ((i / n * (one.h + GAP) + y) * s.w + i % n * (one.w + GAP)) * 3
		copy(s.px[at:], one.px[y * one.w * 3:][:one.w * 3])
	}
	return
}

save :: proc(s: Shot, path: string) -> bool {
	return image.write_png(strings.clone_to_cstring(path, context.temp_allocator), i32(s.w), i32(s.h), 3, raw_data(s.px), c.ptrdiff_t(s.w * 3)) != 0
}
