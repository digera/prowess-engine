package render

import "vendor:wgpu"

// How long the GPU takes for the lines of sight, as it tells it itself. Where it does not, ms stays 0.
Clock :: struct {
	g:       ^Gpu,
	queries: wgpu.QuerySet,
	buf:     wgpu.Buffer,
	read:    wgpu.Buffer,
	writes:  wgpu.PassTimestampWrites,
	state:   enum {
		Free,
		Asked,
		Waiting,
		Ready,
	},
	ms:      f32,
	count:   int, // how many pictures it has told of
}

@(private)
clock_init :: proc(c: ^Clock, g: ^Gpu) {
	c.g = g
	if !g.stamps do return
	c.queries = wgpu.DeviceCreateQuerySet(g.device, &{type = .Timestamp, count = 2})
	c.buf = wgpu.DeviceCreateBuffer(g.device, &{size = 16, usage = {.QueryResolve, .CopySrc}})
	c.read = wgpu.DeviceCreateBuffer(g.device, &{size = 16, usage = {.MapRead, .CopyDst}})
	c.writes = {querySet = c.queries, beginningOfPassWriteIndex = 0, endOfPassWriteIndex = 1}
}
@(private)
clock_start :: proc(c: ^Clock) -> ^wgpu.PassTimestampWrites {
	if c.queries == nil || c.state != .Free do return nil
	c.state = .Asked
	return &c.writes
}
@(private)
clock_stop :: proc(c: ^Clock, enc: wgpu.CommandEncoder) {
	if c.state != .Asked do return
	wgpu.CommandEncoderResolveQuerySet(enc, c.queries, 0, 2, c.buf, 0)
	wgpu.CommandEncoderCopyBufferToBuffer(enc, c.buf, 0, c.read, 0, 16)
}
@(private)
clock_read :: proc(c: ^Clock) {
	if c.state == .Asked {
		c.state = .Waiting
		wgpu.BufferMapAsync(c.read, {.Read}, 0, 16, {mode = .AllowSpontaneos, userdata1 = c, callback = proc "c" (status: wgpu.MapAsyncStatus, _: string, u1, _: rawptr) {
				(^Clock)(u1).state = status == .Success ? .Ready : .Free
			}})
	}
	if c.queries != nil do wgpu.DevicePoll(c.g.device, false)
	if c.state != .Ready do return
	t := wgpu.BufferGetConstMappedRangeSlice(c.read, 0, 2, u64)
	if t[1] > t[0] {
		c.ms = f32(t[1] - t[0]) * wgpu.QueueGetTimestampPeriod(c.g.queue) * 1e-6
		c.count += 1
	}
	wgpu.BufferUnmap(c.read)
	c.state = .Free
}
