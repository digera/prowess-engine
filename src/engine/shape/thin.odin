package shape

import "core:slice"

// A mesh with as few triangles as will do. That is not to save time: Box3D looks at no more than 256 triangles under one body and leaves the
// rest out, so a body on a mesh that is too fine falls through it. A wall that is flat needs two.
//
// Corners are drawn into their neighbours, one after the other, wherever the triangles that are left still lie on the surface. How far off
// it they are need not be guessed, since the shape itself can be asked.
@(private)
thin :: proc(s: Shape, m: ^Piece, most: f32, allocator := context.allocator) {
	around := make([][dynamic]i32, len(m.points)) // the triangles at each corner
	defer {
		for a in around do delete(a)
		delete(around)
	}
	for t, i in m.tris do for c in t do append(&around[c], i32(i))
	gone := make([]bool, len(m.tris))
	defer delete(gone)
	near_u, near_v: [dynamic]i32
	defer {
		delete(near_u)
		delete(near_v)
	}
	neighbours :: proc(m: ^Piece, around: [dynamic]i32, u: i32, out: ^[dynamic]i32) {
		clear(out)
		for t in around do for c in m.tris[t] do if c != u && !slice.contains(out[:], c) do append(out, c)
	}
	for _ in 0 ..< 12 {
		changed := 0
		for u in 0 ..< i32(len(m.points)) {
			if len(around[u]) == 0 do continue
			neighbours(m, around[u], u, &near_u)
			best, least := i32(-1), most
			for v in near_u {
				neighbours(m, around[v], v, &near_v)
				both := 0
				for c in near_u do if slice.contains(near_v[:], c) do both += 1
				if both != 2 || len(near_u) + len(near_v) > 16 do continue // it would fold, or become a star
				if off, ok := without(s, m, around[u][:], u, v, least); ok do best, least = v, off
			}
			if best < 0 do continue
			for t in around[u] {
				tri := &m.tris[t]
				if tri[0] == best || tri[1] == best || tri[2] == best {
					gone[t] = true
					for c in tri do if c != u {
						at, found := slice.linear_search(around[c][:], t)
						if found do unordered_remove(&around[c], at)
					}
					continue
				}
				for &c in tri do if c == u do c = best
				append(&around[best], t)
			}
			clear(&around[u])
			changed += 1
		}
		if changed * 200 < len(m.points) do break
	}
	// close the gaps in both lists
	where_ := make([]i32, len(m.points))
	defer delete(where_)
	points := make([dynamic]Vec3, allocator)
	tris := make([dynamic][3]i32, allocator)
	for p, i in m.points do if len(around[i]) > 0 {
		where_[i] = i32(len(points))
		append(&points, p)
	}
	for t, i in m.tris do if !gone[i] do append(&tris, [3]i32{where_[t[0]], where_[t[1]], where_[t[2]]})
	delete(m.points, allocator)
	delete(m.tris, allocator)
	m.points, m.tris = points[:], tris[:]
}

// How far off the surface the triangles round u would lie if it were drawn into v. ok is false where that is more than most, or where one
// would turn over or become a needle.
@(private)
without :: proc(s: Shape, m: ^Piece, around: []i32, u, v: i32, most: f32) -> (worst: f32, ok: bool) {
	for t in around {
		tri := m.tris[t]
		if tri[0] == v || tri[1] == v || tri[2] == v do continue
		a, b, c := m.points[tri[0]], m.points[tri[1]], m.points[tri[2]]
		old := cross(b - a, c - a)
		for &x in tri do if x == u do x = v
		a, b, c = m.points[tri[0]], m.points[tri[1]], m.points[tri[2]]
		new := cross(b - a, c - a)
		if dot(old, new) < 0.85 * length(old) * length(new) do return
		long := max(dot(b - a, b - a), dot(c - b, c - b), dot(a - c, a - c))
		if length(new) < 0.08 * long do return
		for p in ([4]Vec3{(a + b + c) / 3, (a + b) / 2, (b + c) / 2, (c + a) / 2}) {
			worst = max(worst, abs(distance(s, p)))
			if worst > most do return
		}
	}
	return worst, true
}
