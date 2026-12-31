// "The picture is the collider" is a claim. This measures it. For every shape in a scene there are three that have to say the same:
//
//   the tree, in Odin     what the game asks
//   the tree, in WGSL     what is seen
//   the body, in Box3D    what is hit
//
// Points are put on the surface of the first. The GPU is asked how far from it they are, and rays are cast at the body to see where that is.
package agree

import "core:fmt"
import "core:strings"

import "prowess:render"
import "prowess:sea"
import "prowess:shape"
import "prowess:world"

POINTS :: 3000
SEEN_MOST :: f32(0.0005) // of its size: how far the GPU may be off
HIT_MOST :: f32(0.012) // of its size: how far the body may be off

Found :: struct {
	name:      string,
	size:      f32, // metres across
	hit, mean: f32, // how far the body is from it at worst, and on average. Metres
	missed:    int, // places where something is seen and there is nothing to be hit anywhere near
	seen:      f32, // how far the GPU is from it at worst. -1: there was none to ask
	rays:      int,
	water:     bool,
	ok:        bool,
}

// g: nil asks no GPU.
scene :: proc(s: ^world.Scene, r: ^render.Renderer, allocator := context.allocator) -> (list: [dynamic]Found) {
	list.allocator = allocator
	w := new(world.World)
	defer free(w)
	world.scene_begin(w, s, 1)
	defer world.end(w)
	for _ in 0 ..< world.TICK_HZ do world.scene_tick(w, s, {}) // for what comes only after a while
	done := make(map[shape.Shape]bool, context.temp_allocator)
	for &t in w.things do if t.on && !t.ghost && !done[t.shape] {
		done[t.shape] = true
		append(&list, one(&t, r))
	}
	if w.sea.on && r != nil { // and the water: what is seen, against what carries
		points: [2000]shape.Vec3
		for &p in points do p = {world.chance(w, -40, 40), w.sea.level, world.chance(w, -40, 40)}
		seen := render.ask_sea(r, &w.sea, points[:], context.temp_allocator)
		f := Found{name = "water", size = 80, water = true}
		for p, i in points do f.seen = max(f.seen, abs(seen[i] - sea.height(&w.sea, p.x, p.z)))
		f.ok = f.seen < 0.001
		append(&list, f)
	}
	return
}

@(private)
one :: proc(t: ^world.Thing, r: ^render.Renderer) -> (f: Found) {
	b := shape.bounds(t.shape)
	d := (b.hi - b.lo) * t.size
	f.name, f.size, f.seen = strings.clone(t.name), max(d.x, d.y, d.z), -1
	w := new(world.World)
	defer free(w)
	world.begin(w)
	defer world.end(w)
	_ = world.put(w, {name = t.name, shape = t.shape, size = t.size, moves = t.moves})
	points := make([dynamic]shape.Vec3, context.temp_allocator)
	sum: f64
	for tries := 0; len(points) < POINTS && tries < POINTS * 20; tries += 1 {
		at := shape.Vec3{world.chance(w, b.lo.x, b.hi.x), world.chance(w, b.lo.y, b.hi.y), world.chance(w, b.lo.z, b.hi.z)}
		p := shape.onto(t.shape, at) or_continue
		append(&points, p)
		n := shape.normal(t.shape, p)
		back := f32(0.02) * f.size / t.size
		if shape.distance(t.shape, p + n * back) < 0.9 * back do continue // in a crease: something else is as near
		from := (p + n * back) * t.size
		way := -n * back * 2.5 * t.size
		hit, met := world.ray(w, from, way)
		f.rays += 1
		if !met {
			// It went by, at an edge. How far from here is the body then?
			gap := world.nearest(w, p * t.size, f.size * 0.2)
			if gap >= f.size * 0.2 do f.missed += 1
			f.hit = max(f.hit, gap)
			sum += f64(gap)
			continue
		}
		gap := abs(hit.far - back * t.size)
		// a ray that comes down beside an edge goes far before it meets a slanted side: what counts is how near that side is
		if hit.far > back * t.size && gap > 0.002 * f.size do gap = min(gap, world.nearest(w, p * t.size, gap))
		f.hit = max(f.hit, gap)
		sum += f64(gap)
	}
	f.mean = f32(sum / f64(max(f.rays - f.missed, 1)))
	if r != nil {
		// half of them on the surface, half of them anywhere near
		for &p, i in points do if i % 2 == 1 do p += {world.chance(w, -0.2, 0.2), world.chance(w, -0.2, 0.2), world.chance(w, -0.2, 0.2)} * f.size / t.size
		far := render.ask_shape(r, t.shape, points[:], context.temp_allocator)
		f.seen = 0
		for p, i in points do f.seen = max(f.seen, abs(far[i] - shape.distance(t.shape, p)) * t.size)
	}
	f.ok = f.rays > POINTS / 4 && f.missed == 0 && f.hit <= HIT_MOST * f.size && f.seen <= SEEN_MOST * f.size
	return
}

tell :: proc(f: Found) -> string {
	if f.water do return fmt.tprintf("%-10s what is seen stands within %.3f mm of what carries", f.name, f.seen * 1000)
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "%-10s %7.0f mm across: body within %.2f mm, %.2f on average", f.name, f.size * 1000, f.hit * 1000, f.mean * 1000)
	if f.missed > 0 do fmt.sbprintf(&b, ", AND NOTHING TO HIT AT %d OF %d PLACES", f.missed, f.rays)
	if f.seen >= 0 do fmt.sbprintf(&b, "; picture within %.4f mm", f.seen * 1000)
	else do fmt.sbprint(&b, "; no GPU to ask for the picture")
	return strings.to_string(b)
}
