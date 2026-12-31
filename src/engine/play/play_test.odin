#+build !js
package play

import "core:mem"
import "core:strings"
import "core:testing"

import "prowess:shape"
import "prowess:world"

@(private = "file")
drop := world.Scene {
	name = "drop",
	begin = proc(w: ^world.World) {
		_ = world.put(w, {name = "floor", shape = shape.box({5, 0.5, 5}), at = {0, -0.5, 0}})
		for i in 0 ..< 3 do _ = world.put(w, {name = "ball", shape = shape.paint(shape.sphere(0.2), shape.CHALK), at = {f32(i) - 1, 1, 0}, moves = true})
	},
}

// Two who tell each other how long they have held a key. What they count is kept outside of the world, as games do.
@(private = "file")
count: struct {
	mine, heard: u8,
}
@(private = "file")
talk := world.Scene {
	name = "talk",
	begin = proc(w: ^world.World) {count = {}},
	tick = proc(w: ^world.World) {
		if world.down(w, .Use) do count.mine += 1
		if w.wire == nil do return
		for &l in w.wire.inbox do if l.kind == .Word do count.heard = max(count.heard, l.data[0])
		world.post(w, world.EVERYBODY, {count.mine})
	},
	ask = proc(w: ^world.World, what: string) -> (f32, bool) {
		return what == "mine" ? f32(count.mine) : f32(count.heard), what == "mine" || what == "heard.it"
	},
	own = proc(n: int) -> []u8 {return n == 0 ? mem.ptr_to_bytes(&count) : nil},
}
@(private = "file")
find :: proc(name: string) -> ^world.Scene {return name == "" || name == "drop" ? &drop : name == "talk" ? &talk : nil}

@(test)
a_hand_takes_carries_and_lets_go :: proc(t: ^testing.T) {
	r := run("t", "wait 1s\naim ball:2\nhold grab\nexpect held = 1\ndrag 0 0.3 over 0.5s\nexpect ball:2.y > 0.5\nexpect ball:0.y < 0.3\nlet grab\nexpect held = 0\nuntil ball:2.y < 0.21 within 2s", find)
	testing.expectf(t, r.ok, "line %d: %s", r.line, r.why)
	testing.expect_value(t, r.checks, 5)
}

@(test)
what_is_wrong_is_said :: proc(t: ^testing.T) {
	Case :: struct {
		play, why: string,
		line:      int,
	}
	for c in ([?]Case{{"wait 1s\nexpect ball.y > 5", "it is 0.1", 2}, {"scene nowhere", "no such scene", 1}, {"\n# a remark\njump high", "no such word", 3}, {"expect cube.y > 1", "there is no cube", 1}, {"wait soon", "wants a time", 1}, {"until count ball > 3 within 0.1s", "within 0.1 s", 1}}) {
		r := run("t", c.play, find)
		defer delete(r.why)
		testing.expect(t, !r.ok, c.play)
		testing.expectf(t, strings.contains(r.why, c.why), "%s: %s", c.play, r.why)
		testing.expect_value(t, r.line, c.line)
	}
}

@(test)
several_play_in_one :: proc(t: ^testing.T) {
	r := run("t", "scene talk\nhold use\nwait 9\nlet use\nguest 50 0 0\nexpect mine = 0\nwait 1\nexpect heard.it = 0\nuntil heard.it = 10 within 0.2s\nhold use\nwait 2\nlet use\nexpect mine = 3\nexpect differ mine = 7\nat host\nexpect mine = 10\nexpect lost = 0\nuntil heard.it = 3 within 0.2s\nleave guest\nwait 0.2s", find)
	testing.expectf(t, r.ok, "line %d: %s", r.line, r.why)
	bad := "scene talk\nguest 60 20 30\nwait 2s\nexpect lost > 40\nexpect letters > 100"
	a, b := run("t", bad, find), run("t", bad, find)
	testing.expectf(t, a.ok && b.ok && a.print == b.print, "line %d: %s", a.line, a.why)
}
