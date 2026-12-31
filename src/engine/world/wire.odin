package world

// Letters from and to other machines. The game writes into `outbox` and reads `inbox`, both in its tick and nowhere else; who carries the
// letters, and how, it does not know. In a browser that is WebRTC: src/web. In a test it is a loop with bad weather in it. A world without a
// wire plays alone.
//
// What comes in is as little known beforehand as what a hand on a mouse does, but it is not kept in a session: a game over a wire cannot be
// replayed.
Wire :: struct {
	role:   Role,
	room:   string, // what others have to know to come in. For the eyes only
	note:   string, // how it is going, in a few words, for the eyes only: "looking for the host"
	inbox:  [dynamic]Letter, // emptied after every tick
	outbox: [dynamic]Letter, // the same, once they are on their way
}

Role :: enum i32 {
	Alone,
	Host, // his world is what is true
	Guest,
}

// Another machine. For a guest the host is HOST; a host counts his guests from 1, and gives no number twice.
Peer :: distinct u32
HOST :: Peer(1)
EVERYBODY :: Peer(0) // only to send to

LETTER_MOST :: 1100 // bytes: what goes through the net in one piece

Letter :: struct {
	peer: Peer,
	kind: enum u8 {
		Word,
		Came, // this one is there from now on. Nothing in it
		Left, // and now no more
	},
	sure: bool, // it gets there, and in order, but late if the net is bad. Else it is lost sometimes, and may overtake another
	size: int,
	data: [LETTER_MOST]u8,
}

// Nothing happens in a world without a wire. False if it is too long.
post :: proc(w: ^World, to: Peer, data: []u8, sure := false) -> bool {
	if len(data) > LETTER_MOST do return false
	if w.wire == nil || w.wire.role == .Alone do return true
	l := Letter{peer = to, sure = sure, size = len(data)}
	copy(l.data[:], data)
	append(&w.wire.outbox, l)
	return true
}
