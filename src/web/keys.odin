package main

import "prowess:world"

// Which key does what: the same as in src/main/window.odin, by the names a browser has for the places of the keys.
keys := [world.Act][2]string {
	.Grab  = {},
	.More  = {"Space", ""},
	.Reset = {"KeyR", ""},
	.Slow  = {"ShiftLeft", ""},
	.Left  = {"KeyA", "ArrowLeft"},
	.Right = {"KeyD", "ArrowRight"},
	.Forth = {"KeyW", "ArrowUp"},
	.Back  = {"KeyS", "ArrowDown"},
	.Jump  = {"Space", ""},
	.Use   = {"KeyE", ""},
	.Bots  = {"KeyB", ""},
}

LOOK :: f32(0.005) // radians a point the mouse is dragged

// A key, its name in the box. Is it one that the game uses? Then the page may not scroll by it.
@(export)
key :: proc "c" (size: i32, down: b32) -> b32 {
	name := string(box[:size])
	used: b32
	for k, a in keys do if name != "" && (name == k[0] || name == k[1]) {
		used = true
		if down {
			input.held += {a}
			tapped += {a}
		} else do input.held -= {a}
	}
	switch name {
	case "F3":
		if down do numbers = !numbers
		used = true
	case "KeyM":
		if down do mute()
		used = true
	}
	return used
}

@(export)
button :: proc "c" (down: b32) {
	if down {
		input.held += {.Grab}
		tapped += {.Grab}
	} else do input.held -= {.Grab}
}

// Nobody is at the keys any more.
@(export)
let_go :: proc "c" () {input.held = {}}

// Where the mouse is, in halves of the picture's height from its middle, y up.
@(export)
point :: proc "c" (x, y: f32) {input.cursor = {x, y}}

// How far it went, in the same measure, when it is the scene's alone and knows no edge.
@(export)
slide :: proc "c" (x, y: f32) {input.cursor += {x, y}}

// Dragged with the right button: so many points to the right and down.
@(export)
turn :: proc "c" (x, y: f32) {input.turn += {-x, y} * LOOK}

@(export)
wheel :: proc "c" (clicks: f32) {input.zoom += clicks}
