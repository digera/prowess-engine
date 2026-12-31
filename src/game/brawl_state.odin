package game

import "prowess:world"

// What there is to know about a brawl, as the host sends it and as a guest takes it over. brawl.odin plays by it, brawl_net.odin carries it.

SEATS :: 8 // kids at once, at most

// What a player wants, and the only thing that a guest tells the host: never where he is, nor whom he has struck.
Wants :: struct {
	held:   bit_set[world.Act;u32],
	yaw:    f32, // where he looks, as in world.View
	pitch:  f32,
	cursor: world.Vec2, // where in the picture his hand wants to be, never farther from the middle than RIM
}

Motion :: struct {
	at, v: world.Vec3,
	rot:   world.Quat,
	spin:  world.Vec3,
}

Seat :: struct {
	on:    bool,
	bot:   bool,
	hue:   int, // which kid he is, 0..HUES-1: his clothes and his name follow from it
	wants: Wants,
	body:  Motion,
	club:  Motion,
	mode:  Kid_Mode,
	since: f32, // seconds in this mode
	sore:  f32,
	score: int,
	hurt:   f32, // seconds since he was struck
	struck: f32, // and since he struck somebody
}
