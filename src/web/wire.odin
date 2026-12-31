package main

import "core:strings"

import "prowess:world"

// The scene that plays with others, by its name. Every other one plays alone, and nothing is opened for it.
WIRED :: "brawl"

// One end of the wire is world.Wire, the other is web/net.js. In between lie only the box and these few calls.
wire: world.Wire
sent, got: int // letters
shown: string // the note, as the page has it

foreign import page "prowess"
@(default_calling_convention = "contextless")
foreign page {
	send :: proc(peer: u32, sure: b32, data: rawptr, size: i32) ---
	show :: proc(text: rawptr, size: i32) ---
}

// After every tick: what came has been read, and what was written goes out.
carry :: proc() {
	if w.wire == nil do return
	clear(&wire.inbox)
	for &l in wire.outbox {
		send(u32(l.peer), b32(l.sure), &l.data, i32(l.size))
		sent += 1
	}
	clear(&wire.outbox)
	// the page writes the note, and the game does: what stands there in the end is what is shown
	if wire.note != shown {
		delete(shown)
		shown = strings.clone(wire.note)
		show(raw_data(shown), i32(len(shown)))
	}
}

// The room's name lies in the box.
@(export)
role :: proc "c" (role: world.Role, size: i32) {
	context = ctx
	wire.role = role
	delete(wire.room)
	wire.room = strings.clone(string(box[:size]))
}

@(export)
note :: proc "c" (size: i32) {
	context = ctx
	delete(wire.note)
	wire.note = strings.clone(string(box[:size]))
}

// What was said lies in the box. kind is that of world.Letter: 0 a word, 1 this one came, 2 he left.
@(export)
letter :: proc "c" (peer: u32, kind: u32, sure: b32, size: i32) {
	context = ctx
	if size < 0 || size > world.LETTER_MOST || kind > 2 do return
	l := world.Letter{peer = world.Peer(peer), sure = bool(sure), size = int(size)}
	l.kind = type_of(l.kind)(kind)
	copy(l.data[:], box[:size])
	append(&wire.inbox, l)
	got += 1
}

// As if the scene had written what lies in the box: for web/test, so that the wire can be tried without a game.
@(export)
try :: proc "c" (peer: u32, sure: b32, size: i32) -> b32 {
	context = ctx
	return b32(world.post(w, world.Peer(peer), box[:clamp(size, 0, len(box))], bool(sure)))
}
