// The game in a browser. What src/main/window.odin does with a window, this does with a page: it keeps the hours, draws, and hands on what the
// player does. It is the page that calls (web/main.js), since here nobody may wait for anything; so all of it hangs on `game_`, and there is
// one thread for everything, the sound too.
package main

import "core:math"
import "core:strings"
import "base:runtime"
import "vendor:wgpu"

import "../game"
import "prowess:render"
import "prowess:sound"
import "prowess:world"

ctx: runtime.Context
gpu: render.Gpu
ren: render.Renderer
scene: ^world.Scene
w: ^world.World
input: world.Input
tapped: bit_set[world.Act;u32] // pressed since the last tick, if only for a moment
owed: f32 // seconds that the world is behind
pace: f32 // seconds from picture to picture
ladder: render.Ladder
pinned: bool // the player has said how fine it is to be
numbers: bool

// Words and letters between here and the page lie in here, for as long as one call lasts.
box: [4096]u8

main :: proc() {
	ctx = context
	w = new(world.World)
	mixer = new(sound.Mixer)
	mixer.volume = LOUDNESS
}

@(export)
box_at :: proc "c" () -> rawptr {return &box}

// Which scene, before there is anything to draw it with: the page has to know what to say. Its name lies in the box; if that is empty, or if
// nobody knows it, the brawl begins, or if there is none, the first there is. Back come bits: 1, it grabs the mouse; 2, it wants a wire.
@(export)
scene_pick :: proc "c" (size: i32) -> i32 {
	context = ctx
	scene = size > 0 ? game.find(string(box[:size])) : nil
	if scene == nil do scene = game.find(WIRED)
	if scene == nil do scene = game.find("")
	return (scene.grabs ? 1 : 0) | (scene.name == WIRED ? 2 : 0)
}

// The card is there, and its name in the box. care: one of render.CARES, from 1 on, or 0 for what the card can do.
@(export)
open :: proc "c" (device: wgpu.Device, surface: wgpu.Surface, stamps: b32, size: i32, seed: u32, care: i32, wired: b32) {
	context = ctx
	render.gpu_take(&gpu, device, surface, string(box[:size]), bool(stamps))
	render.renderer_init(&ren, &gpu)
	ladder.level = 3
	if care > 0 do ladder.level, pinned = min(int(care), len(render.CARES)) - 1, true
	if wired do w.wire = &wire
	world.scene_begin(w, scene, u64(seed))
	render.renderer_shapes(&ren, w) // so that it is compiled while the page loads the rest
	free_all(context.temp_allocator)
}

@(export)
resize :: proc "c" (wide, high: u32) {
	context = ctx
	render.gpu_resize(&gpu, wide, high)
}

// Time has passed. The world goes on by it, and is drawn if anybody can see it. False as long as there is nothing to draw with: until then
// nothing happens in the world, or its beginning would be over before the first picture.
@(export)
step :: proc "c" (seconds: f32, look: b32) -> b32 {
	context = ctx
	defer free_all(context.temp_allocator)
	defer clear(&w.words)
	if ren.trace_pipe == nil do return false
	alone := w.wire == nil || w.wire.role == .Alone // who plays with others cannot make time go slowly
	// After a stall the game goes on from there and does not run after the time that was lost. But with others it does: their clocks went on,
	// and to them a host who loses time is one who pulls them back
	owed += min(seconds, alone ? 0.05 : 0.5) * (alone && .Slow in input.held ? 0.2 : 1)
	for owed >= world.DT {
		owed -= world.DT
		this := input
		this.held += tapped
		world.scene_tick(w, scene, this)
		if hearing do sound.hear(mixer, w)
		carry()
		tapped, input.turn, input.zoom = {}, {}, 0
	}
	if look {
		pace = seconds
		draw()
	}
	return true
}

draw :: proc() {
	wide, high := gpu.config.width, gpu.config.height
	if wide == 0 || high == 0 do return
	if !pinned do render.climb(&ladder, &ren.clock)
	care := render.CARES[ladder.level]
	if scene.draw != nil do scene.draw(w)
	if numbers {
		// lower where the page itself has something to say in that corner
		world.say(w, {-f32(wide) / f32(high) + 0.05, w.wire == nil ? 0.92 : 0.76}, 0.035, "%.1f ms a picture, %.1f on the GPU, %.0f%% of the lines, %d to a point, %d things", pace * 1000, ren.clock.ms, care.scale * 100, care.samples, len(w.things) - len(w.free))
	}
	tex := render.gpu_acquire(&gpu)
	view := wgpu.TextureCreateView(tex)
	render.render(&ren, w, owed / world.DT, view, {wide, high}, care)
	wgpu.TextureViewRelease(view)
	wgpu.TextureRelease(tex)
}

// A number that the game shows with world.probe, by the name in the box. For the tests as well: nothing if it shows none of that name.
@(export)
probe :: proc "c" (size: i32) -> f32 {
	context = ctx
	for p in w.probes do if p.name == string(box[:size]) do return p.value
	return math.nan_f32()
}

// What the scene has to say of itself, as `state` does in a play. How long it is; it lies in the box.
@(export)
state :: proc "c" () -> i32 {
	context = ctx
	if scene.tell == nil do return 0
	b := strings.builder_make(context.temp_allocator)
	scene.tell(w, &b)
	return i32(copy(box[:], strings.to_string(b)))
}

// How it is going, for the tests in web/test and for whoever looks from the console.
Told :: struct {
	tick, level, ms, built, sent, got, things, role, cursor_x, cursor_y, held: f64,
}
told: Told

@(export)
tell :: proc "c" () -> ^Told {
	told = {f64(w.tick), f64(ladder.level + 1), f64(ren.clock.ms), f64(ren.built), f64(sent), f64(got), f64(len(w.things) - len(w.free)), f64(wire.role), f64(input.cursor.x), f64(input.cursor.y), f64(transmute(u32)input.held)}
	return &told
}
