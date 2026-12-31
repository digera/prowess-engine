package render

import "core:math"
import "core:math/linalg"
import "core:slice"

import "prowess:shape"
import "prowess:world"

Vec2 :: [2]f32
Vec3 :: [3]f32
Vec4 :: [4]f32

// The same as in common.wgsl.
Gpu_Thing :: struct {
	turn:    Vec4,
	at:      Vec3,
	size:    f32,
	lo:      Vec3,
	shape:   u32,
	hi:      Vec3,
	ball:    f32,
	tint:    Vec3,
	_:       f32,
	look:    Vec4,
}
Gpu_Node :: struct {
	lo:    Vec3,
	first: u32,
	hi:    Vec3,
	count: u32,
}
#assert(size_of(Gpu_Thing) == 96 && size_of(Gpu_Node) == 32)

THINGS_MOST :: 4096
LEAF :: 2 // things in the last boxes

// What is in the world, and a tree of boxes round it, so that a line need not be held against everything. Made anew for every picture:
// for a few hundred things that takes less than a tenth of a millisecond.
Tree :: struct {
	things: [dynamic]Gpu_Thing,
	sorted: [dynamic]Gpu_Thing,
	nodes:  [dynamic]Gpu_Node,
	boxes:  [dynamic]shape.Bounds,
	order:  [dynamic]u32,
}

// share: how far the picture is from the last tick to this one, 0..1.
tree_build :: proc(t: ^Tree, w: ^world.World, r: ^Renderer, share: f32) {
	clear(&t.things)
	clear(&t.boxes)
	clear(&t.order)
	clear(&t.nodes)
	clear(&t.sorted)
	for &o in w.things do if o.on && !o.unseen && len(t.things) < THINGS_MOST {
		which, _ := slice.linear_search(r.shapes[:], o.shape)
		at := linalg.lerp(o.was, o.at, share)
		q := o.moves ? linalg.quaternion_nlerp(o.rot_was, o.rot, share) : o.rot
		b := r.bounds[which]
		g := Gpu_Thing {
			turn  = {-q.x, -q.y, -q.z, q.w},
			at    = at,
			size  = o.size,
			lo    = b.lo,
			hi    = b.hi,
			shape = u32(which),
			tint  = o.tint,
			look  = o.look,
		}
		box: shape.Bounds
		if ball, ok := shape.is_ball(o.shape); ok {
			g.shape |= 1 << 31
			g.ball = ball
			box = {at - ball * o.size, at + ball * o.size}
		} else {
			box = shape.turned({b.lo * o.size, b.hi * o.size}, q)
			box.lo += at
			box.hi += at
		}
		append(&t.order, u32(len(t.things)))
		append(&t.things, g)
		append(&t.boxes, box)
	}
	append(&t.nodes, Gpu_Node{})
	node(t, 0, t.order[:])
}

@(private)
node :: proc(t: ^Tree, at: int, these: []u32) {
	n := Gpu_Node{lo = 1e9, hi = -1e9}
	mids := shape.Bounds{1e9, -1e9}
	for i in these {
		b := t.boxes[i]
		n.lo, n.hi = linalg.min(n.lo, b.lo), linalg.max(n.hi, b.hi)
		mids.lo, mids.hi = linalg.min(mids.lo, b.lo + b.hi), linalg.max(mids.hi, b.lo + b.hi)
	}
	if len(these) > 0 && len(these) <= LEAF {
		n.first, n.count = u32(len(t.sorted)), u32(len(these))
		for i in these do append(&t.sorted, t.things[i])
		t.nodes[at] = n
		return
	}
	n.first = u32(len(t.nodes))
	append(&t.nodes, Gpu_Node{lo = 1e9, hi = -1e9}, Gpu_Node{lo = 1e9, hi = -1e9})
	t.nodes[at] = n
	if len(these) == 0 do return // an empty world: two boxes that no line goes through
	d := mids.hi - mids.lo
	axis := d.x > d.y ? (d.x > d.z ? 0 : 2) : (d.y > d.z ? 1 : 2)
	context.user_ptr = &t.boxes
	context.user_index = axis
	slice.sort_by(these, proc(a, b: u32) -> bool {
		boxes := (^[dynamic]shape.Bounds)(context.user_ptr)
		k := context.user_index
		u, v := boxes[a].lo[k] + boxes[a].hi[k], boxes[b].lo[k] + boxes[b].hi[k]
		return u < v || (u == v && a < b)
	})
	// where it costs least: how big each half is, times how many are in it
	best, half := f32(math.F32_MAX), len(these) / 2
	if len(these) > 4 {
		right := make([]f32, len(these) + 1, context.temp_allocator)
		b := shape.Bounds{1e9, -1e9}
		for i := len(these) - 1; i > 0; i -= 1 {
			o := t.boxes[these[i]]
			b = {linalg.min(b.lo, o.lo), linalg.max(b.hi, o.hi)}
			right[i] = area(b) * f32(len(these) - i)
		}
		b = {1e9, -1e9}
		for i in 1 ..< len(these) {
			o := t.boxes[these[i - 1]]
			b = {linalg.min(b.lo, o.lo), linalg.max(b.hi, o.hi)}
			if c := area(b) * f32(i) + right[i]; c < best do best, half = c, i
		}
	}
	node(t, int(n.first), these[:half])
	node(t, int(n.first) + 1, these[half:])
}

@(private)
area :: proc "contextless" (b: shape.Bounds) -> f32 {
	d := b.hi - b.lo
	return d.x * d.y + d.y * d.z + d.z * d.x
}
