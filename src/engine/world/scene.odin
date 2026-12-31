package world

import "core:fmt"

// A game, or a piece of one. The list of them is in game/game.odin.
Scene :: struct {
	name:  string,
	about: string, // one line, for --help
	begin: proc(w: ^World), // puts everything into the world
	tick:  proc(w: ^World), // 120 times a second, before Box3D moves things
	draw:  proc(w: ^World), // once a picture: only words, and nothing that changes the world
}

// Letters over the picture. Their place is that of a cursor: from the middle, in halves of the picture's height.
Word :: struct {
	at:    Vec2,
	size:  f32, // the height of a capital
	color: [4]f32,
	mid:   bool, // about at, and not from it
	text:  string, // only until the picture is drawn
}

say :: proc(w: ^World, at: Vec2, size: f32, format: string, args: ..any, color: [4]f32 = {1, 1, 1, 0.9}, mid := false) {
	append(&w.words, Word{at, size, color, mid, fmt.tprintf(format, ..args)})
}

scene_begin :: proc(w: ^World, s: ^Scene, seed: u64) {
	begin(w, seed)
	s.begin(w)
}

scene_tick :: proc(w: ^World, s: ^Scene, input: Input) {
	w.input = input
	if s.tick != nil do s.tick(w)
	step(w)
	w.before = w.input
}
