package render

import "core:time"
import "vendor:wgpu"

// How long the GPU takes for the lines of sight, as it tells it itself. Where it does not, ms stays 0; in a browser it is then the time from
// handing in a picture until word comes that it is done, less what that word takes on its way. There is often some waiting for the screen in
// that, now more and now less; so the least of the last pictures is what one costs.
WAY_BACK :: f32(3) // ms: what is told of a picture that costs nothing, in Chrome
WAITS :: 20 // pictures of which the least counts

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
	asked:   time.Tick,
	wrong:   int, // and how often it told nonsense
	waits:   [WAITS]f32, // ms, of the last pictures, where it is measured from outside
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
	when ODIN_OS == .JS do if c.queries == nil {
		if c.state != .Free do return
		c.state, c.asked = .Waiting, time.tick_now()
		wgpu.QueueOnSubmittedWorkDone(c.g.queue, {userdata1 = c, callback = proc "c" (status: wgpu.QueueWorkDoneStatus, _: string, u1, _: rawptr) {
				c := (^Clock)(u1)
				c.state = .Free
				if status != .Success do return
				c.waits[c.count % WAITS] = max(f32(time.duration_milliseconds(time.tick_diff(c.asked, time.tick_now()))) - WAY_BACK, 0.1)
				c.count += 1
				c.ms = c.waits[0]
				for ms in c.waits[1:min(c.count, WAITS)] do c.ms = min(c.ms, ms)
			}})
		return
	}
	if c.state == .Asked {
		c.state = .Waiting
		wgpu.BufferMapAsync(c.read, {.Read}, 0, 16, {mode = .AllowSpontaneos, userdata1 = c, callback = proc "c" (status: wgpu.MapAsyncStatus, _: string, u1, _: rawptr) {
				(^Clock)(u1).state = status == .Success ? .Ready : .Free
			}})
	}
	when ODIN_OS != .JS do if c.queries != nil do wgpu.DevicePoll(c.g.device, false) // a browser calls back by itself
	if c.state != .Ready do return
	t := wgpu.BufferGetConstMappedRangeSlice(c.read, 0, 2, u64)
	if t[1] > t[0] {
		beat: f32 = 1 // nanoseconds: in a browser it is always that
		when ODIN_OS != .JS do beat = wgpu.QueueGetTimestampPeriod(c.g.queue)
		if ms := f32(t[1] - t[0]) * beat * 1e-6; ms < 1000 {
			c.ms = ms
			c.count += 1
		} else do c.wrong += 1
	}
	wgpu.BufferUnmap(c.read)
	c.state = .Free
	// Chrome on some cards of Intel often loses the hour at which a picture was begun. Then its word is worth nothing
	when ODIN_OS == .JS do if c.wrong > 20 do c.queries = nil
}

// From the quickest picture to the finest. Which one is drawn is found out while it runs. The last number is how many points it has at most: a
// share of a very fine screen is still a lot, and a weak card has to get down from there. On a screen of 1920x1080 it changes nothing.
CARES := [?]Care{{0.4, 1, 2, 0.35e6}, {0.5, 1, 3, 0.55e6}, {0.67, 1, 3, 0.95e6}, {0.8, 1, 4, 1.35e6}, {1, 1, 4, 2.1e6}, {1, 2, 4, 2.7e6}, {1, 4, 5, 3.7e6}}

Ladder :: struct {
	level: int, // of CARES
	wait:  int,
	told:  int,
	slow:  int, // pictures in a row that took too long
}

SLOW_MOST :: 4

// Finer if there is time for it, quicker if there is not. Up only after a while, down soon; but one slow picture says nothing.
climb :: proc(l: ^Ladder, c: ^Clock) {
	if c.count == l.told do return
	l.told = c.count
	l.slow = c.ms > 11 ? l.slow + 1 : 0
	if l.slow >= SLOW_MOST && l.level > 0 do l.level, l.wait, l.slow = l.level - 1, -90, 0
	else if c.ms < 4.2 && l.level < len(CARES) - 1 {
		l.wait += 1
		if l.wait > 60 do l.level, l.wait = l.level + 1, 0
	} else do l.wait = min(l.wait, 0)
}
