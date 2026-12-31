// A shape is one tree of simple solids. Everything else about a thing is worked out from that tree, and from nowhere else:
//
//   eval      the distance to it, in Odin        (this file)
//   wgsl      the same distance, for the GPU      (wgsl.odin)
//   pieces    what Box3D collides with            (pieces.odin)
//   bounds    the box it fits in                  (this file)
//
// To add a solid: a name in Op, a maker, and a case in distance, bounds, wgsl and pieces. `prowess agree` then tells you, in millimetres,
// whether those four say the same thing.
package shape

import "core:math"
import "core:math/linalg"

Vec2 :: [2]f32
Vec3 :: [3]f32
Quat :: quaternion128

KIDS :: 8
UNPAINTED :: Material_Id(-1)

// A handle. Shapes are never freed: they are art, made once when a scene begins.
Shape :: distinct i32

Op :: enum u8 {
	Sphere, // r
	Box, // v: half its size, r: how round its edges are, inside that size
	Capsule, // from v to w, r
	Cylinder, // upright. v.x radius, v.y half its height, r: round edges, inside that size
	Cone, // upright. v.x radius below, v.y half its height, v.z radius above
	Torus, // lies flat. v.x radius of the ring, r: of its tube
	Bowl, // v.x radius, v.y height of the rim above the middle, r: half the thickness of its wall. Opens upward
	Move, // by v
	Turn, // by q
	Swell, // by r, all round
	Paint, // with mat
	Join,
	Melt, // like Join, but the seams flow together over r
	Cut, // the first without the others. Where another one is painted, the cut face has its paint
	Common, // only where all of them are
}

Node :: struct {
	op:   Op,
	v, w: Vec3,
	r:    f32,
	q:    Quat,
	mat:  Material_Id,
	kid:  [KIDS]Shape,
	kids: int,
}

nodes: [dynamic]Node

@(private)
add :: proc(n: Node) -> Shape {
	append(&nodes, n)
	return Shape(len(nodes) - 1)
}

@(private)
group :: proc(op: Op, r: f32, kids: []Shape) -> Shape {
	assert(len(kids) >= 1 && len(kids) <= KIDS, "one to eight shapes: put groups into groups for more")
	n := Node{op = op, r = r, kids = len(kids)}
	copy(n.kid[:], kids)
	return add(n)
}

sphere :: proc(r: f32) -> Shape {return add({op = .Sphere, r = r})}
box :: proc(half: Vec3, round: f32 = 0) -> Shape {return add({op = .Box, v = half, r = min(round, half.x, half.y, half.z)})}
capsule :: proc(a, b: Vec3, r: f32) -> Shape {return add({op = .Capsule, v = a, w = b, r = r})}
cylinder :: proc(r, half: f32, round: f32 = 0) -> Shape {return add({op = .Cylinder, v = {r, half, 0}, r = min(round, r, half)})}
cone :: proc(below, above, half: f32) -> Shape {return add({op = .Cone, v = {below, half, above}})}
torus :: proc(ring, tube: f32) -> Shape {return add({op = .Torus, v = {ring, 0, 0}, r = tube})}
bowl :: proc(r, rim, wall: f32) -> Shape {return add({op = .Bowl, v = {r, rim, 0}, r = wall / 2})}

move :: proc(s: Shape, by: Vec3) -> Shape {return add({op = .Move, v = by, kid = {0 = s}, kids = 1})}
swell :: proc(s: Shape, by: f32) -> Shape {return add({op = .Swell, r = by, kid = {0 = s}, kids = 1})}
paint :: proc(s: Shape, m: Material_Id) -> Shape {return add({op = .Paint, mat = m, kid = {0 = s}, kids = 1})}
turn :: proc(s: Shape, axis: Vec3, degrees: f32) -> Shape {
	return add({op = .Turn, q = linalg.quaternion_angle_axis_f32(math.to_radians(degrees), linalg.normalize(axis)), kid = {0 = s}, kids = 1})
}

join :: proc(kids: ..Shape) -> Shape {return group(.Join, 0, kids)}
melt :: proc(over: f32, kids: ..Shape) -> Shape {return group(.Melt, max(over, 1e-4), kids)}
cut :: proc(kids: ..Shape) -> Shape {return group(.Cut, 0, kids)}
common :: proc(kids: ..Shape) -> Shape {return group(.Common, 0, kids)}

// How far p is from the shape, negative inside, and what it is made of there. Never more than the true distance.
eval :: proc "contextless" (s: Shape, p: Vec3) -> (d: f32, m: Material_Id) {
	n := &nodes[s]
	m = UNPAINTED
	switch n.op {
	case .Sphere:
		d = length(p) - n.r
	case .Box:
		q := Vec3{abs(p.x), abs(p.y), abs(p.z)} - n.v + n.r
		d = length({max(q.x, 0), max(q.y, 0), max(q.z, 0)}) + min(max(q.x, q.y, q.z), 0) - n.r
	case .Capsule:
		pa, ba := p - n.v, n.w - n.v
		h := clamp(dot(pa, ba) / max(dot(ba, ba), 1e-12), 0, 1)
		d = length(pa - ba * h) - n.r
	case .Cylinder:
		q := Vec2{length2({p.x, p.z}) - n.v.x + n.r, abs(p.y) - n.v.y + n.r}
		d = min(max(q.x, q.y), 0) + length2({max(q.x, 0), max(q.y, 0)}) - n.r
	case .Cone:
		q := Vec2{length2({p.x, p.z}), p.y}
		k1 := Vec2{n.v.z, n.v.y}
		k2 := Vec2{n.v.z - n.v.x, 2 * n.v.y}
		ca := Vec2{q.x - min(q.x, q.y < 0 ? n.v.x : n.v.z), abs(q.y) - n.v.y}
		h := clamp(((k1.x - q.x) * k2.x + (k1.y - q.y) * k2.y) / (k2.x * k2.x + k2.y * k2.y), 0, 1)
		cb := q - k1 + k2 * h
		d = math.sqrt(min(ca.x * ca.x + ca.y * ca.y, cb.x * cb.x + cb.y * cb.y))
		if cb.x < 0 && ca.y < 0 do d = -d
	case .Torus:
		d = length2({length2({p.x, p.z}) - n.v.x, p.y}) - n.r
	case .Bowl:
		q := Vec2{length2({p.x, p.z}), p.y}
		w := math.sqrt(max(n.v.x * n.v.x - n.v.y * n.v.y, 0)) // the rim's radius
		if n.v.y * q.x > w * q.y do d = abs(length2(q) - n.v.x) - n.r
		else do d = length2(q - {w, n.v.y}) - n.r
	case .Move:
		return eval(n.kid[0], p - n.v)
	case .Turn:
		return eval(n.kid[0], unturn(n.q, p))
	case .Swell:
		d, m = eval(n.kid[0], p)
		d -= n.r
	case .Paint:
		d, m = eval(n.kid[0], p)
		if m == UNPAINTED do m = n.mat
	case .Join, .Melt, .Common, .Cut:
		d, m = eval(n.kid[0], p)
		for k in n.kid[1:n.kids] {
			e, o := eval(k, p)
			#partial switch n.op {
			case .Join:
				if e < d do d, m = e, o
			case .Common:
				if e > d do d, m = e, o
			case .Cut:
				if -e > d {
					d = -e
					if o != UNPAINTED do m = o
				}
			case .Melt:
				h := max(n.r - abs(d - e), 0) / n.r
				if e < d do m = o
				d = min(d, e) - h * h * n.r * 0.25
			}
		}
	}
	return
}

distance :: proc "contextless" (s: Shape, p: Vec3) -> f32 {
	d, _ := eval(s, p)
	return d
}

// The way out of it.
normal :: proc "contextless" (s: Shape, p: Vec3, h: f32 = 1e-3) -> Vec3 {
	e := [4]Vec3{{1, -1, -1}, {-1, -1, 1}, {-1, 1, -1}, {1, 1, 1}}
	n: Vec3
	for v in e do n += v * distance(s, p + v * h)
	l := length(n)
	return l > 0 ? n / l : {0, 1, 0}
}

// The nearest place on its surface, found by walking there.
onto :: proc "contextless" (s: Shape, at: Vec3, h: f32 = 1e-3) -> (p: Vec3, ok: bool) {
	p = at
	for _ in 0 ..< 12 {
		d := distance(s, p)
		if abs(d) < 1e-5 do return p, true
		p -= normal(s, p, h) * d
	}
	return p, abs(distance(s, p)) < 1e-4
}

Bounds :: struct {
	lo, hi: Vec3,
}

bounds :: proc(s: Shape) -> (b: Bounds) {
	n := nodes[s]
	switch n.op {
	case .Sphere:
		b = {-n.r, n.r}
	case .Box:
		b = {-n.v, n.v}
	case .Capsule:
		b = {linalg.min(n.v, n.w) - n.r, linalg.max(n.v, n.w) + n.r}
	case .Cylinder:
		b.hi = {n.v.x, n.v.y, n.v.x}
		b.lo = -b.hi
	case .Cone:
		r := max(n.v.x, n.v.z)
		b.hi = {r, n.v.y, r}
		b.lo = -b.hi
	case .Torus:
		r := n.v.x + n.r
		b = {{-r, -n.r, -r}, {r, n.r, r}}
	case .Bowl:
		r := n.v.x + n.r
		b = {{-r, -r, -r}, {r, n.v.y + n.r, r}}
	case .Move:
		b = bounds(n.kid[0])
		b.lo += n.v
		b.hi += n.v
	case .Turn:
		b = turned(bounds(n.kid[0]), n.q)
	case .Swell:
		b = bounds(n.kid[0])
		b.lo -= n.r
		b.hi += n.r
	case .Paint, .Cut:
		b = bounds(n.kid[0])
	case .Join, .Melt, .Common:
		b = bounds(n.kid[0])
		for k in n.kid[1:n.kids] {
			o := bounds(k)
			if n.op == .Common do b = {linalg.max(b.lo, o.lo), linalg.min(b.hi, o.hi)}
			else do b = {linalg.min(b.lo, o.lo), linalg.max(b.hi, o.hi)}
		}
		// where many flow together at one place, each adds up to a quarter of the seam
		if n.op == .Melt {
			b.lo -= n.r * 0.25 * f32(n.kids - 1)
			b.hi += n.r * 0.25 * f32(n.kids - 1)
		}
	}
	return
}

// The upright box round one that is turned.
turned :: proc "contextless" (b: Bounds, q: Quat) -> Bounds {
	mid, half := (b.lo + b.hi) / 2, (b.hi - b.lo) / 2
	x, y, z := rotate(q, {half.x, 0, 0}), rotate(q, {0, half.y, 0}), rotate(q, {0, 0, half.z})
	c := rotate(q, mid)
	e := Vec3{abs(x.x) + abs(y.x) + abs(z.x), abs(x.y) + abs(y.y) + abs(z.y), abs(x.z) + abs(y.z) + abs(z.z)}
	return {c - e, c + e}
}

// Is there one of those anywhere in it?
has :: proc(s: Shape, op: Op) -> bool {
	n := nodes[s]
	if n.op == op do return true
	for k in n.kid[:n.kids] do if has(k, op) do return true
	return false
}

// A plain ball, however it is painted: the GPU meets those without marching.
is_ball :: proc(s: Shape) -> (r: f32, ok: bool) {
	n := nodes[s]
	#partial switch n.op {
	case .Sphere:
		return n.r, true
	case .Paint:
		return is_ball(n.kid[0])
	case .Swell:
		r, ok = is_ball(n.kid[0])
		return r + n.r, ok
	}
	return 0, false
}

dot :: #force_inline proc "contextless" (a, b: Vec3) -> f32 {return a.x * b.x + a.y * b.y + a.z * b.z}
length :: #force_inline proc "contextless" (v: Vec3) -> f32 {return math.sqrt(dot(v, v))}
length2 :: #force_inline proc "contextless" (v: Vec2) -> f32 {return math.sqrt(v.x * v.x + v.y * v.y)}
cross :: #force_inline proc "contextless" (a, b: Vec3) -> Vec3 {return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}}
rotate :: #force_inline proc "contextless" (q: Quat, v: Vec3) -> Vec3 {
	u := Vec3{q.x, q.y, q.z}
	t := 2 * cross(u, v)
	return v + q.w * t + cross(u, t)
}
unturn :: #force_inline proc "contextless" (q: Quat, v: Vec3) -> Vec3 {return rotate(conj(q), v)}
