#+build !js
package play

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
@(private = "file")
find :: proc(name: string) -> ^world.Scene {return name == "" || name == "drop" ? &drop : nil}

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
