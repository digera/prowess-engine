// The world: things, and Box3D under them. `put` takes one shape and makes of it what is seen, what is hit and what it weighs. There is no
// call that makes only one of them, except by asking for a ghost.
package world

import "base:runtime"
import "core:fmt"
import "core:hash"
import "core:mem"
import b3 "vendor:box3d"

import "prowess:sea"
import "prowess:shape"

Vec2 :: [2]f32
Vec3 :: [3]f32
Quat :: quaternion128

TICK_HZ :: 120
DT :: f32(1.0) / TICK_HZ
SUBSTEPS :: 4
G :: f32(9.81)
// Box3D lets things rest a little apart or a little inside each other, 5 mm where a unit is a metre. On a table that is a gap one can
// see. With a quarter as much it is about 1 mm, and everything else in it that is a length goes with it.
LENGTH_UNIT :: f32(0.25)

// Which thing. It stays right when others come and go; of one that is gone, `get` says nil.
Id :: struct {
	at:  u16,
	gen: u16,
}

Thing :: struct {
	id:           Id,
	on:           bool,
	name:         string, // things may share one: "ball"
	shape:        shape.Shape,
	size:         f32, // times as big as the shape
	moves, ghost: bool,
	tint:         Vec3, // times its colour
	at, was:      Vec3, // now, and a tick ago
	rot, rot_was: Quat,
	body:         b3.BodyId,
	meshes:       [dynamic]^b3.MeshData,
	drag:         f32,
	wet:          f32, // how much of it is under water, 0..1
	user:         [4]f32, // the game's own
	look:         [4]f32, // the game's own as well, and handed to the WGSL of its materials: a face that blinks. See shape.Material.code
	unseen:       bool, // is hit and weighs, but is not in the picture. Can be changed at any time
}

Put :: struct {
	name:   string,
	shape:  shape.Shape,
	at:     Vec3,
	rot:    Quat, // 0 is as good as none
	size:   f32, // 0 is 1
	moves:  bool, // else it stands still for ever
	ghost:  bool, // is seen, but nothing touches it
	tint:   Vec3, // 0 is 1
	speed:  Vec3,
	spin:   Vec3,
	drag:   f32, // in water, along the way it goes: 0 is 1, that of a lump. A hull slips through with less
	unseen: bool, // the other way round from a ghost: the one body of somebody who is drawn as many ghosts, put where his limbs are by Scene.pose
	group:  i32, // things of one group, less than 0, go through each other: somebody and what he holds. 0 is none
}

// Two things have met.
Hit :: struct {
	a, b:  Id,
	at:    Vec3,
	way:   Vec3, // from a to b
	speed: f32, // m/s, toward each other
	late:  f32, // seconds from the beginning of the tick until they met, less than 0 if that was before it. Eyes do not need it, ears do
	of:    [2]shape.Material_Id,
}

// What is all round, and where the light comes from: render/shaders/sky.wgsl.
Sky :: enum u32 {
	Studio,
	Day,
}

World :: struct {
	id:      b3.WorldId,
	things:  [dynamic]Thing,
	free:    [dynamic]u16,
	hits:    [dynamic]Hit, // of the tick just done
	tick:    int,
	seed:    u64, // of everything here that is left to chance
	made:    int, // goes up whenever a thing is made: a new shape may have to be sent to the GPU
	view:    View,
	view_was: View, // a tick ago
	input:   Input, // of this tick
	before:  Input, // and the one before
	hand:    Hand,
	probes:  [dynamic]Probe,
	words:   [dynamic]Word, // over the picture
	sea:     sea.Sea, // off unless a scene makes one: sea.make_sea
	fills:   map[shape.Shape]^shape.Fill,
	sky:     Sky,
	lowest:  f32, // the hand goes no deeper
	wire:    ^Wire, // to other machines, or nil: wire.odin
}

begin :: proc(w: ^World, seed: u64 = 1) {
	w^ = {wire = w.wire}
	w.seed = seed
	w.lowest = 0.02
	b3.SetLengthUnitsPerMeter(LENGTH_UNIT)
	wd := b3.DefaultWorldDef()
	wd.gravity = {0, -G, 0}
	wd.restitutionThreshold = 0.25
	wd.hitEventThreshold = 0.12
	wd.workerCount = 1
	w.id = b3.CreateWorld(wd)
	w.view = {
		at    = {0, 0.4, 0},
		yaw   = 0.6,
		pitch = 0.6,
		far   = 5,
		fov   = 0.7,
	}
	hand_begin(w)
}

end :: proc(w: ^World) {
	if b3.World_IsValid(w.id) do b3.DestroyWorld(w.id)
	for &t in w.things {
		for m in t.meshes do b3.DestroyMesh(m)
		delete(t.meshes)
	}
	delete(w.things)
	delete(w.free)
	delete(w.hits)
	delete(w.probes)
	delete(w.words)
	for _, f in w.fills do free(f)
	delete(w.fills)
	w^ = {wire = w.wire}
}

get :: proc(w: ^World, id: Id) -> ^Thing {
	if int(id.at) >= len(w.things) || id.gen == 0 do return nil
	t := &w.things[id.at]
	return t.on && t.id.gen == id.gen ? t : nil
}

put :: proc(w: ^World, p: Put) -> Id {
	t := Thing {
		on    = true,
		name  = p.name,
		shape = p.shape,
		size  = p.size == 0 ? 1 : p.size,
		moves = p.moves,
		ghost = p.ghost,
		unseen = p.unseen,
		tint  = p.tint == {} ? 1 : p.tint,
		at    = p.at,
		rot   = p.rot == 0 ? 1 : p.rot,
		drag  = p.drag == 0 ? 1 : p.drag,
	}
	t.was, t.rot_was = t.at, t.rot
	if n := len(w.free); n > 0 {
		t.id = {pop(&w.free), 0}
		t.id.gen = w.things[t.id.at].id.gen + 1
	} else {
		assert(len(w.things) < 65535)
		t.id = {u16(len(w.things)), 0}
		append(&w.things, Thing{})
	}
	if t.id.gen == 0 do t.id.gen = 1
	if !t.ghost do body(w, &t, p)
	w.things[t.id.at] = t
	w.made += 1
	return t.id
}

take :: proc(w: ^World, id: Id) {
	t := get(w, id)
	if t == nil do return
	if w.hand.holds == id do hand_open(w)
	if !t.ghost do b3.DestroyBody(t.body)
	for m in t.meshes do b3.DestroyMesh(m)
	delete(t.meshes)
	t^ = {id = t.id}
	append(&w.free, id.at)
}

// The body is made of the same tree as the picture: see shape/pieces.odin.
@(private)
body :: proc(w: ^World, t: ^Thing, p: Put) {
	list, why := shape.pieces(t.shape, t.moves)
	defer shape.pieces_delete(list)
	if why != "" do die(t.name, "cannot be put into the world:", why)
	bd := b3.DefaultBodyDef()
	bd.type = t.moves ? .dynamicBody : .staticBody
	bd.position, bd.rotation = t.at, t.rot
	bd.linearVelocity, bd.angularVelocity = p.speed, p.spin
	bd.userData = pack(t.id)
	t.body = b3.CreateBody(w.id, bd)
	for piece in list {
		m := shape.materials[max(piece.mat, 0)]
		sd := b3.DefaultShapeDef()
		sd.density = m.density
		sd.baseMaterial.friction, sd.baseMaterial.restitution, sd.baseMaterial.rollingResistance = m.friction, m.bounce, m.roll
		sd.baseMaterial.userMaterialId = u64(max(piece.mat, 0))
		sd.enableHitEvents = true
		sd.filter.groupIndex = p.group
		switch piece.kind {
		case .Ball:
			_ = b3.CreateSphereShape(t.body, sd, &{piece.a * t.size, piece.r * t.size})
		case .Capsule:
			_ = b3.CreateCapsuleShape(t.body, sd, &{piece.a * t.size, piece.b * t.size, piece.r * t.size})
		case .Hull:
			for &v in piece.points do v *= t.size
			hull := b3.CreateHull(raw_data(piece.points), i32(len(piece.points)), shape.HULL_POINTS)
			if hull == nil do hull = b3.CreateHull(raw_data(piece.points), i32(len(piece.points)), 24)
			if hull == nil do die(t.name, "cannot be put into the world: Box3D makes no hull of one of its pieces. Is it very thin, or very small?")
			_ = b3.CreateHullShape(t.body, sd, hull)
			b3.DestroyHull(hull)
		case .Mesh:
			for &v in piece.points do v *= t.size
			mesh := b3.CreateMesh({
				vertices      = raw_data(piece.points),
				vertexCount   = i32(len(piece.points)),
				indices       = raw_data(mem.slice_data_cast([]i32, piece.tris)),
				triangleCount = i32(len(piece.tris)),
				identifyEdges = true,
			}, nil, 0)
			if mesh == nil do die(t.name, "cannot be put into the world: Box3D makes no mesh of it")
			_ = b3.CreateMeshShape(t.body, sd, mesh, 1)
			append(&t.meshes, mesh)
		}
	}
}

// One tick. What the game does in it comes first, then the hand, then Box3D.
step :: proc(w: ^World) {
	hand_step(w)
	float(w)
	b3.World_Step(w.id, DT, SUBSTEPS)
	w.tick += 1
	for &t in w.things do if t.on {
		t.was, t.rot_was = t.at, t.rot
		if t.moves && !t.ghost do t.at, t.rot = b3.Body_GetPosition(t.body), b3.Body_GetRotation(t.body)
	}
	clear(&w.hits)
	ev := b3.World_GetContactEvents(w.id)
	for h in ev.hitEvents[:ev.hitCount] {
		a, b := whose(h.shapeIdA), whose(h.shapeIdB)
		// how far apart they were when the tick began, or how far into each other already, at the speed they had
		late: f32
		if b3.Contact_IsValid(h.contactId) {
			apart := max(f32)
			c := b3.Contact_GetData(h.contactId)
			for &m in c.manifolds[:c.manifoldCount] do for q in m.points[:m.pointCount] do if q.totalNormalImpulse > 0 do apart = min(apart, q.separation)
			if apart < max(f32) do late = clamp(apart / max(h.approachSpeed, 0.01), -DT, DT)
		}
		append(&w.hits, Hit{a, b, h.point, h.normal, h.approachSpeed, late, {shape.Material_Id(h.userMaterialIdA), shape.Material_Id(h.userMaterialIdB)}})
	}
}

speed :: proc(t: ^Thing) -> Vec3 {return t.moves && !t.ghost ? b3.Body_GetLinearVelocity(t.body) : {}}
spin :: proc(t: ^Thing) -> Vec3 {return t.moves && !t.ghost ? b3.Body_GetAngularVelocity(t.body) : {}}
set_speed :: proc(t: ^Thing, v: Vec3) {if t.moves && !t.ghost do b3.Body_SetLinearVelocity(t.body, v)}
mass :: proc(t: ^Thing) -> f32 {return t.moves && !t.ghost ? b3.Body_GetMass(t.body) : 0}
// How many others lean on it, up to eight.
touching :: proc(t: ^Thing) -> int {
	if !t.moves || t.ghost do return 0
	some: [8]b3.ContactData
	return int(b3.Body_GetContactData(t.body, raw_data(&some), len(some)))
}

// Somewhere else, at once.
move_to :: proc(t: ^Thing, at: Vec3, rot: Quat = 1, v: Vec3 = {}) {
	t.at, t.was, t.rot, t.rot_was = at, at, rot, rot
	if t.ghost do return
	b3.Body_SetTransform(t.body, at, rot)
	if !t.moves do return
	b3.Body_SetLinearVelocity(t.body, v)
	b3.Body_SetAngularVelocity(t.body, {})
	b3.Body_SetAwake(t.body, true)
}

// A ghost, where it is now, on its way from where it was a tick ago. For Scene.pose.
place :: proc(t: ^Thing, at: Vec3, rot: Quat) {if t.ghost do t.at, t.rot = at, rot}

// The first thing that a line meets. wide: how near is near enough, for a finger that is thicker than a line.
Ray :: struct {
	id:   Id,
	at:   Vec3,
	out:  Vec3,
	far:  f32,
}
ray :: proc(w: ^World, from, way: Vec3, wide: f32 = 0) -> (r: Ray, ok: bool) {
	if h := b3.World_CastRayClosest(w.id, from, way, b3.DefaultQueryFilter()); h.hit do r, ok = {whose(h.shapeId), h.point, h.normal, h.fraction * shape.length(way)}, true
	if wide <= 0 || (ok && moves(w, r.id)) do return
	Best :: struct {
		w:    ^World,
		r:    Ray,
		f:    f32,
		full: f32,
	}
	// what stands in front hides what is behind it, for a finger too
	best := Best{w = w, f = ok ? min(r.far / shape.length(way) + 0.5 * wide / shape.length(way), 1) : 1, full = shape.length(way)}
	origin: Vec3
	_ = b3.World_CastShape(w.id, from, {points = &origin, count = 1, radius = wide}, way, b3.DefaultQueryFilter(), proc "c" (s: b3.ShapeId, point: b3.Pos, normal: b3.Vec3, fraction: f32, _: u64, _, _: i32, ctx: rawptr) -> f32 {
		context = runtime.default_context()
		best := (^Best)(ctx)
		id := whose(s)
		if fraction > best.f || !moves(best.w, id) do return -1 // go on as if it were not there
		best.r, best.f = {id, point, normal, fraction * best.full}, fraction
		return fraction
	}, &best)
	if best.r.id.gen != 0 do return best.r, true
	return
}

// How far a place is from the nearest body, 0 inside of one, and most if there is none within that.
nearest :: proc(w: ^World, at: Vec3, most: f32) -> f32 {
	touches :: proc(w: ^World, at: Vec3, r: f32) -> bool {
		origin: Vec3
		found := false
		_ = b3.World_OverlapShape(w.id, at, {points = &origin, count = 1, radius = r}, b3.DefaultQueryFilter(), proc "c" (_: b3.ShapeId, ctx: rawptr) -> bool {
			(^bool)(ctx)^ = true
			return false
		}, &found)
		return found
	}
	if !touches(w, at, most) do return most
	lo, hi := f32(0), most
	for _ in 0 ..< 16 {
		mid := (lo + hi) / 2
		if touches(w, at, mid) do hi = mid
		else do lo = mid
	}
	return hi
}

moves :: proc(w: ^World, id: Id) -> bool {
	t := get(w, id)
	return t != nil && t.moves
}

// All of the world in one number. Two runs that agree on it agree on everything that moves, to the last bit.
fingerprint :: proc(w: ^World) -> u64 {
	h := u64(0xcbf29ce484222325)
	for &t in w.things do if t.on && t.moves && !t.ghost {
		part := struct {
			p, v, o: Vec3,
			q:       Quat,
		}{b3.Body_GetPosition(t.body), b3.Body_GetLinearVelocity(t.body), b3.Body_GetAngularVelocity(t.body), b3.Body_GetRotation(t.body)}
		h = hash.fnv64a(mem.ptr_to_bytes(&part), h)
	}
	return h
}

// Chance that is the same every time: never use another kind in a tick.
chance :: proc(w: ^World, lo: f32 = 0, hi: f32 = 1) -> f32 {
	w.seed += 0x9E3779B97F4A7C15
	z := w.seed
	z = (z ~ (z >> 30)) * 0xBF58476D1CE4E5B9
	z = (z ~ (z >> 27)) * 0x94D049BB133111EB
	z ~= z >> 31
	return lo + (hi - lo) * f32(z >> 40) / f32(1 << 24)
}

// A number the game shows to whoever tests it: `expect balls_out < 3` in a play. Say it again whenever it changes.
Probe :: struct {
	name:  string,
	value: f32,
}
probe :: proc(w: ^World, name: string, value: f32) {
	for &p in w.probes do if p.name == name {
		p.value = value
		return
	}
	append(&w.probes, Probe{name, value})
}

@(private)
pack :: proc "contextless" (id: Id) -> rawptr {return rawptr(uintptr(id.at) | uintptr(id.gen) << 16)}
@(private)
whose :: proc "contextless" (s: b3.ShapeId) -> Id {
	v := uintptr(b3.Body_GetUserData(b3.Shape_GetBody(s)))
	return {u16(v & 0xFFFF), u16(v >> 16)}
}
@(private)
die :: proc(args: ..any) -> ! {
	fmt.eprintln(..args)
	runtime.exit(1)
}
