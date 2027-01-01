package shape

import "core:fmt"
import "core:math"

// What Box3D collides with, worked out from the tree.
//
// Box3D knows spheres, capsules, convex hulls and triangle meshes. It has no signed distance fields, so "the picture is the collider" has
// to be earned: balls and capsules are exact, flat-sided solids are exact, round ones are hulls of points on their surface, and whatever
// is hollow is a mesh whose every corner was walked onto the surface. How far each is from the tree is measured, not promised: `agree`.
//
// Only what stands still may be a mesh; that is Box3D's rule. So what moves has to come apart into convex pieces.
Piece_Kind :: enum {
	Ball,
	Capsule,
	Hull,
	Mesh,
}

Piece :: struct {
	kind:   Piece_Kind,
	mat:    Material_Id,
	a, b:   Vec3, // the middle, or the two ends
	r:      f32,
	points: []Vec3, // of a hull or a mesh
	tris:   [][3]i32, // of a mesh, seen from outside counterclockwise
}

HULL_POINTS :: 40 // Box3D holds a hull to 128 edges, and 40 points with triangles between them have 114
SNUG :: f32(0.0005) // how near a mesh has to be, for its size: half a millimetre for a thing one metre across
MESH_MOST :: 192 // but never with more cells than this along its longest side
HULL_MOST :: 48 // and this if only a hull is made of it: that keeps no more than HULL_POINTS of its corners

@(private)
Place :: struct {
	p: Vec3,
	q: Quat,
	r: f32, // swollen by so much on the way here
	m: Material_Id,
}

// moves: it will be thrown about. why says what is wrong with it if it cannot be done.
pieces :: proc(s: Shape, moves: bool, allocator := context.allocator) -> (list: [dynamic]Piece, why: string) {
	list.allocator = allocator
	why = split(s, {q = 1, m = UNPAINTED}, moves, &list)
	return
}

pieces_delete :: proc(list: [dynamic]Piece) {
	for p in list {
		delete(p.points, list.allocator)
		delete(p.tris, list.allocator)
	}
	delete(list)
}

@(private)
split :: proc(s: Shape, at: Place, moves: bool, out: ^[dynamic]Piece) -> (why: string) {
	n := nodes[s]
	put :: proc(at: Place, v: Vec3) -> Vec3 {return at.p + rotate(at.q, v)}
	at := at
	switch n.op {
	case .Move:
		at.p = put(at, n.v)
		return split(n.kid[0], at, moves, out)
	case .Turn:
		at.q = at.q * n.q
		return split(n.kid[0], at, moves, out)
	case .Swell:
		at.r += n.r
		return split(n.kid[0], at, moves, out)
	case .Paint:
		at.m = n.mat
		return split(n.kid[0], at, moves, out)
	case .Join:
		for k in n.kid[:n.kids] do if why = split(k, at, moves, out); why != "" do return
		return
	case .Sphere:
		append(out, Piece{kind = .Ball, mat = at.m, a = at.p, r = n.r + at.r})
		return
	case .Capsule:
		append(out, Piece{kind = .Capsule, mat = at.m, a = put(at, n.v), b = put(at, n.w), r = n.r + at.r})
		return
	case .Box:
		pts := make([dynamic]Vec3, out.allocator)
		round := n.r + at.r
		for i in 0 ..< 8 {
			sign := Vec3{i & 1 != 0 ? 1 : -1, i & 2 != 0 ? 1 : -1, i & 4 != 0 ? 1 : -1}
			corner := sign * (n.v - n.r)
			if round <= 0 {
				append(&pts, put(at, corner))
				continue
			}
			// three where the round edges begin and one in the middle of the corner
			append(&pts, put(at, corner + {sign.x * round, 0, 0}), put(at, corner + {0, sign.y * round, 0}), put(at, corner + {0, 0, sign.z * round}))
			append(&pts, put(at, corner + sign * round / math.SQRT_THREE))
		}
		append(out, Piece{kind = .Hull, mat = at.m, points = pts[:]})
		return
	case .Cylinder, .Cone:
		// A prism has 3 edges to a side, and with every edge round 9
		pts := make([dynamic]Vec3, out.allocator)
		low, high := n.v.x + at.r, (n.op == .Cone ? n.v.z : n.v.x) + at.r
		tall := n.v.y + at.r
		round := n.op == .Cone ? 0 : n.r + at.r
		sides := round > 0 ? 12 : 40
		ring :: proc(pts: ^[dynamic]Vec3, at: Place, r, y: f32, sides: int) {
			if r <= 1e-4 {
				append(pts, put(at, {0, y, 0}))
				return
			}
			for i in 0 ..< sides {
				// out as far as the round one is on average, not inside it everywhere
				e := r * (1 + (1 - math.cos(math.PI / f32(sides))) / 2)
				a := f32(i) * math.TAU / f32(sides)
				append(pts, put(at, {e * math.cos(a), y, e * math.sin(a)}))
			}
		}
		if round > 0 {
			for y in ([2]f32{-1, 1}) {
				ring(&pts, at, low - round * 0.6, y * tall, 10)
				ring(&pts, at, low, y * (tall - round * 0.6), 10)
			}
		} else {
			ring(&pts, at, low, -tall, sides)
			ring(&pts, at, high, tall, sides)
		}
		append(out, Piece{kind = .Hull, mat = at.m, points = pts[:]})
		return
	case .Torus:
		if !moves do break
		LINKS :: 16
		for i in 0 ..< LINKS {
			on :: proc(ring: f32, i: int) -> Vec3 {
				a := f32(i) * math.TAU / LINKS
				return {ring * math.cos(a), 0, ring * math.sin(a)}
			}
			append(out, Piece{kind = .Capsule, mat = at.m, a = put(at, on(n.v.x, i)), b = put(at, on(n.v.x, i + 1)), r = n.r + at.r})
		}
		return
	case .Melt:
		if !moves do break
		for k in n.kid[:n.kids] do if why = split(k, at, moves, out); why != "" do return
		return
	case .Common:
		if !moves do break
		for k in n.kid[:n.kids] do if !convex(k) do return "it moves, and is what several shapes have in common, not all of them convex. Box3D cannot throw that about: join convex shapes instead"
		m := mesh(s, SNUG * 4, out.allocator, HULL_MOST)
		delete(m.tris, out.allocator)
		for &p in m.points {
			if at.r != 0 do p += normal(s, p) * at.r
			p = put(at, p)
		}
		append(out, Piece{kind = .Hull, mat = at.m, points = m.points})
		return
	case .Cut, .Bowl:
		if moves do return fmt.tprintf("it moves, and has a %v in it. What is hollow can only stand still in Box3D: join convex shapes instead", n.op)
	}
	// It stands still, so it may be anything
	m := mesh(s, SNUG, out.allocator)
	if len(m.tris) == 0 do return "there is nothing of it: its shape is empty, or far thinner than it is wide"
	for &p in m.points {
		if at.r != 0 do p += normal(s, p) * at.r
		p = put(at, p)
	}
	m.kind, m.mat = .Mesh, at.m
	append(out, m)
	return
}

convex :: proc(s: Shape) -> bool {
	n := nodes[s]
	switch n.op {
	case .Sphere, .Box, .Capsule, .Cylinder, .Cone:
		return true
	case .Move, .Turn, .Swell, .Paint:
		return convex(n.kid[0])
	case .Common:
		for k in n.kid[:n.kids] do if !convex(k) do return false
		return true
	case .Join, .Melt, .Cut, .Torus, .Bowl:
	}
	return false
}

// A mesh of any shape. Each cell the surface runs through has one corner, and that is walked onto the surface; so what is left is only how
// far a flat triangle stands off a round wall, a quarter as much with cells half the size.
mesh :: proc(s: Shape, snug: f32, allocator := context.allocator, finest := MESH_MOST) -> (best: Piece) {
	b := bounds(s)
	size := b.hi - b.lo
	most := max(size.x, size.y, size.z)
	for cells := 24; cells <= finest; cells *= 2 {
		delete(best.points, allocator)
		delete(best.tris, allocator)
		best = net(s, b, most / f32(cells), allocator)
		worst: f32
		for t in best.tris {
			p := (best.points[t[0]] + best.points[t[1]] + best.points[t[2]]) / 3
			worst = max(worst, abs(distance(s, p)))
		}
		if len(best.tris) > 0 && worst <= snug * most * 0.6 do break
	}
	if len(best.tris) > 0 do thin(s, &best, snug * most, allocator)
	return
}

@(private)
net :: proc(s: Shape, b: Bounds, cell: f32, allocator := context.allocator) -> (out: Piece) {
	from := b.lo - cell * 1.37 // off the round numbers that flat walls like to stand on
	n := [3]int{int((b.hi.x - from.x) / cell) + 3, int((b.hi.y - from.y) / cell) + 3, int((b.hi.z - from.z) / cell) + 3}
	field := make([]f32, n.x * n.y * n.z)
	defer delete(field)
	id := make([]i32, n.x * n.y * n.z)
	defer delete(id)
	index :: #force_inline proc "contextless" (n: [3]int, x, y, z: int) -> int {return x + n.x * (y + n.y * z)}
	// Blocks that lie wholly off the surface are filled in without a look inside
	B :: 6
	for z0 := 0; z0 < n.z; z0 += B do for y0 := 0; y0 < n.y; y0 += B do for x0 := 0; x0 < n.x; x0 += B {
		x1, y1, z1 := min(x0 + B, n.x), min(y0 + B, n.y), min(z0 + B, n.z)
		mid := distance(s, from + (Vec3{f32(x0), f32(y0), f32(z0)} + (B - 1) * 0.5) * cell)
		far := abs(mid) > (B + 2) * 0.5 * math.SQRT_THREE * cell
		for z in z0 ..< z1 do for y in y0 ..< y1 do for x in x0 ..< x1 {
			field[index(n, x, y, z)] = far ? mid : distance(s, from + Vec3{f32(x), f32(y), f32(z)} * cell)
		}
	}
	points := make([dynamic]Vec3, allocator)
	tris := make([dynamic][3]i32, allocator)
	for z in 0 ..< n.z - 1 do for y in 0 ..< n.y - 1 do for x in 0 ..< n.x - 1 {
		at, way: [12]Vec3 // where the surface crosses an edge of the cell, and which way it faces there
		count := 0
		corner: [8]f32
		for &c, i in corner do c = field[index(n, x + i & 1, y + i >> 1 & 1, z + i >> 2)]
		for e in ([12][2]int{{0, 1}, {2, 3}, {4, 5}, {6, 7}, {0, 2}, {1, 3}, {4, 6}, {5, 7}, {0, 4}, {1, 5}, {2, 6}, {3, 7}}) {
			u, v := corner[e[0]], corner[e[1]]
			if (u < 0) == (v < 0) do continue
			t := u / (u - v)
			pu := Vec3{f32(e[0] & 1), f32(e[0] >> 1 & 1), f32(e[0] >> 2)}
			pv := Vec3{f32(e[1] & 1), f32(e[1] >> 1 & 1), f32(e[1] >> 2)}
			at[count] = from + (Vec3{f32(x), f32(y), f32(z)} + pu + (pv - pu) * t) * cell
			way[count] = normal(s, at[count], cell * 0.02)
			count += 1
		}
		if count == 0 do continue
		// from their middle to where all those little walls would meet: on an edge that is the edge, and on a flat wall it goes nowhere
		p: Vec3
		for a in at[:count] do p += a / f32(count)
		mid := p
		for _ in 0 ..< 24 {
			pull: Vec3
			for a, i in at[:count] do pull += way[i] * dot(way[i], a - p)
			p += pull * (1.6 / f32(count))
		}
		if length(p - mid) > cell * 1.2 do p = mid
		if q, ok := onto(s, p, cell * 0.05); ok && length(q - p) < cell do p = q
		id[index(n, x, y, z)] = i32(len(points))
		append(&points, p)
	}
	for z in 1 ..< n.z - 1 do for y in 1 ..< n.y - 1 do for x in 1 ..< n.x - 1 {
		here := field[index(n, x, y, z)] < 0
		for axis in 0 ..< 3 {
			o, u, v: [3]int
			o[axis], u[(axis + 1) % 3], v[(axis + 2) % 3] = 1, 1, 1
			if here == (field[index(n, x + o.x, y + o.y, z + o.z)] < 0) do continue
			at :: #force_inline proc "contextless" (id: []i32, n, p: [3]int) -> i32 {return id[index(n, p.x, p.y, p.z)]}
			p := [3]int{x, y, z}
			c := [4]i32{at(id, n, p - u - v), at(id, n, p - v), at(id, n, p), at(id, n, p - u)}
			if !here do c[1], c[3] = c[3], c[1]
			// along the shorter of the two ways across
			if length(points[c[0]] - points[c[2]]) <= length(points[c[1]] - points[c[3]]) do append(&tris, [3]i32{c[0], c[1], c[2]}, [3]i32{c[0], c[2], c[3]})
			else do append(&tris, [3]i32{c[0], c[1], c[3]}, [3]i32{c[1], c[2], c[3]})
		}
	}
	return {kind = .Mesh, points = points[:], tris = tris[:]}
}
