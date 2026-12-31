#+build !js
package shape

import "core:math/rand"
import "core:testing"

@(private = "file")
some :: proc() -> []Shape {
	list := make([dynamic]Shape, context.temp_allocator)
	append(&list, sphere(0.5), box({0.5, 0.3, 0.2}), box({0.5, 0.3, 0.2}, 0.05), capsule({-0.4, 0, 0}, {0.3, 0.2, 0.1}, 0.12), cylinder(0.4, 0.3), cylinder(0.4, 0.3, 0.06), cone(0.5, 0.2, 0.4))
	append(&list, torus(0.5, 0.12), bowl(0.6, 0, 0.1), bowl(0.6, 0.2, 0.1), bowl(0.6, -0.2, 0.1))
	append(&list, turn(move(box({0.2, 0.4, 0.1}), {0.3, 0, 0}), {1, 2, 3}, 40), swell(box({0.3, 0.2, 0.2}), 0.05))
	append(&list, join(sphere(0.3), move(box({0.2, 0.2, 0.2}), {0.4, 0, 0})), melt(0.1, sphere(0.3), move(sphere(0.2), {0.35, 0, 0}), move(sphere(0.2), {0, 0.35, 0})))
	append(&list, cut(box({0.5, 0.5, 0.1}), cylinder(0.2, 1)), common(move(sphere(0.6), {0, 0, 0.3}), move(sphere(0.6), {0, 0, -0.3})))
	return list[:]
}

@(test)
nothing_sticks_out_of_its_bounds :: proc(t: ^testing.T) {
	for s, i in some() {
		b := bounds(s)
		d := b.hi - b.lo
		for _ in 0 ..< 4000 {
			p := b.lo - d * 0.5 + d * 2 * Vec3{rand.float32(), rand.float32(), rand.float32()}
			inside := p.x >= b.lo.x && p.y >= b.lo.y && p.z >= b.lo.z && p.x <= b.hi.x && p.y <= b.hi.y && p.z <= b.hi.z
			if !inside do testing.expectf(t, distance(s, p) > 0, "shape %d is at %v, outside of %v", i, p, b)
		}
	}
}

// A line of sight walks as far as the distance says. If that is ever too far, it walks through walls.
@(test)
no_distance_is_too_long :: proc(t: ^testing.T) {
	for s, i in some() do for _ in 0 ..< 4000 {
		p := Vec3{rand.float32_range(-1, 1), rand.float32_range(-1, 1), rand.float32_range(-1, 1)}
		q := p + Vec3{rand.float32_range(-0.3, 0.3), rand.float32_range(-0.3, 0.3), rand.float32_range(-0.3, 0.3)}
		testing.expectf(t, abs(distance(s, p) - distance(s, q)) <= length(p - q) * 1.0005 + 1e-5, "shape %d changes faster than one goes, between %v and %v", i, p, q)
	}
}

@(test)
meshes_are_closed_and_near :: proc(t: ^testing.T) {
	for s, i in some() {
		m := mesh(s, SNUG)
		defer {
			delete(m.points)
			delete(m.tris)
		}
		edges := make(map[[2]i32]int, context.temp_allocator)
		volume: f32
		for tri in m.tris {
			for k in 0 ..< 3 do edges[{tri[k], tri[(k + 1) % 3]}] += 1
			volume += dot(m.points[tri[0]], cross(m.points[tri[1]], m.points[tri[2]])) / 6
		}
		for e, n in edges do testing.expectf(t, n == edges[{e.y, e.x}], "the mesh of shape %d has a hole", i)
		full := fill(s).volume
		testing.expectf(t, abs(volume - full) < full * 0.03, "the mesh of shape %d holds %.4f, the shape %.4f. Less than nothing would be inside out", i, volume, full)
	}
}

// Box3D looks at no more than 256 triangles under a body: see thin.odin.
@(test)
flat_walls_have_few_triangles :: proc(t: ^testing.T) {
	m := mesh(cut(box({2, 1, 0.1}), box({0.4, 0.6, 1})), SNUG)
	defer {
		delete(m.points)
		delete(m.tris)
	}
	testing.expectf(t, len(m.tris) < 400, "%d triangles for a wall with a window", len(m.tris))
}

@(test)
what_moves_cannot_be_hollow :: proc(t: ^testing.T) {
	list, why := pieces(bowl(1, 0, 0.1), true)
	defer pieces_delete(list)
	testing.expect(t, why != "", "a bowl that moves should be refused")
	other, fine := pieces(bowl(1, 0, 0.1), false)
	defer pieces_delete(other)
	testing.expect(t, fine == "", fine)
}
