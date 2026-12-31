package world

import "core:fmt"
import "core:strings"

// A game, or a piece of one. The list of them is in game/game.odin.
Scene :: struct {
	name:  string,
	about: string, // one line, for --help
	begin: proc(w: ^World), // puts everything into the world
	tick:  proc(w: ^World), // 120 times a second, before Box3D moves things
	pose:  proc(w: ^World), // after Box3D has moved things, in the same tick: puts ghosts where they belong now, with `place`. A body's limbs
	draw:  proc(w: ^World), // once a picture: only words, and nothing that changes the world
	// For whoever tests it without looking, and that is most of the time an agent. Leave them out as long as there is nothing to say
	tell:  proc(w: ^World, b: ^strings.Builder), // its own lines for `state` in a play: what one has to know and cannot see from where things are
	ask:   proc(w: ^World, what: string) -> (v: f32, ok: bool), // its own words for `expect`, where a probe for each would be too many: "bongo.sore"
	own:   proc(n: int) -> []u8, // the n-th of the package variables that belong to one world, nil after the last: so that a play can have several worlds
	grabs: bool, // it wants the mouse for itself: the cursor is not shown, and goes on where the picture ends. How far it went in a tick is `slide`
}

// Letters over the picture. Their place is that of a cursor: from the middle, in halves of the picture's height.
Word :: struct {
	at:    Vec2,
	size:  f32, // the height of a capital
	color: [4]f32,
	mid:   bool, // about at, and not from it
	text:  string, // only until the picture is drawn
	round: f32, // no word at all, but a circle about at, with this radius
	line:  f32, // how thick its line is. 0: a patch of fog, dense in the middle
	soft:  f32, // how far the line fades out to both sides. 0 is sharp
}

say :: proc(w: ^World, at: Vec2, size: f32, format: string, args: ..any, color: [4]f32 = {1, 1, 1, 0.9}, mid := false) {
	append(&w.words, Word{at = at, size = size, color = color, mid = mid, text = fmt.tprintf(format, ..args)})
}

// A circle over the picture, or with no line a patch of fog. Seen on light and on dark, as letters are. All in halves of the picture's height.
circle :: proc(w: ^World, at: Vec2, radius: f32, line: f32 = 0, soft: f32 = 0, color: [4]f32 = {1, 1, 1, 0.5}) {
	append(&w.words, Word{at = at, round = radius, line = line, soft = soft, color = color})
}

scene_begin :: proc(w: ^World, s: ^Scene, seed: u64) {
	begin(w, seed)
	s.begin(w)
	if s.pose != nil do s.pose(w)
	for &t in w.things do t.was, t.rot_was = t.at, t.rot
	w.view_was = w.view
}

scene_tick :: proc(w: ^World, s: ^Scene, input: Input) {
	w.input, w.view_was = input, w.view
	if s.tick != nil do s.tick(w)
	step(w)
	if s.pose != nil do s.pose(w)
	w.before = w.input
}
