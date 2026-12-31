package shape

// What a thing is made of: how it looks, what it weighs, how it bounces and how it rings, all in one place. A ball of SILVER is not
// painted silver. It is silver.
Material :: struct {
	name:     string,
	// the look
	color:    Vec3, // linear light, 0..1
	other:    Vec3, // the second colour of its pattern
	pattern:  Pattern,
	scale:    f32, // metres from one repeat to the next
	metal:    f32, // 0 or 1
	rough:    f32, // 0 a mirror, 1 chalk
	glow:     f32, // light of its own
	code:     string, // a look of its own instead of a pattern: lines of WGSL that change `m`, as they find it for the place p. See render/shaders/trace.wgsl, `own`
	// the body
	density:  f32, // kg/m3
	bounce:   f32, // 0..1
	friction: f32,
	roll:     f32, // what slows it when it rolls, 0..1
	// the voice, when it is struck
	pitch:    f32, // Hz, of a lump one metre across. Smaller things are higher, and a solid ball is two octaves over it. How long a blow on it takes comes from this as well
	ring:     f32, // seconds until it is silent, at that size
}

Pattern :: enum u32 {
	Plain,
	Grid, // thin lines
	Checks,
	Rings, // round its upright axis
	Speckle,
	Own, // what `code` says. Comes by itself where there is some
}

Material_Id :: distinct i32

materials: [dynamic]Material

// The ones that come with the engine. A game adds its own with `material`.
PLAIN, SILVER, GOLD, STONE, GLAZE, CHALK, RUBBER, WOOD, LAMP: Material_Id

material :: proc(m: Material) -> Material_Id {
	m := m
	if m.code != "" do m.pattern = .Own
	append(&materials, m)
	return Material_Id(len(materials) - 1)
}

@(init, private)
stock :: proc "contextless" () {
	context = default_context()
	// on the plain heap, whoever makes the first shape: they stay for as long as the program runs
	nodes = make([dynamic]Node)
	materials = make([dynamic]Material)
	PLAIN = material({name = "plain", color = {0.35, 0.35, 0.36}, rough = 0.7, density = 1000, bounce = 0.2, friction = 0.6, roll = 0.01, pitch = 200, ring = 0.1}) // the first: whatever is not painted is made of it
	SILVER = material({name = "silver", color = {0.972, 0.960, 0.915}, metal = 1, rough = 0.02, density = 10490, bounce = 0.72, friction = 0.18, roll = 0.002, pitch = 330, ring = 2.2})
	GOLD = material({name = "gold", color = {1.0, 0.71, 0.29}, metal = 1, rough = 0.12, density = 19300, bounce = 0.35, friction = 0.25, roll = 0.004, pitch = 250, ring = 1.2})
	STONE = material({name = "stone", color = {0.040, 0.039, 0.042}, other = {0.075, 0.073, 0.077}, pattern = .Speckle, scale = 0.012, rough = 0.6, density = 2700, bounce = 0.35, friction = 0.6, roll = 0.04, pitch = 180, ring = 0.10})
	GLAZE = material({name = "glaze", color = {0.006, 0.022, 0.048}, rough = 0.12, density = 2400, bounce = 0.6, friction = 0.25, roll = 0.003, pitch = 210, ring = 0.9})
	CHALK = material({name = "chalk", color = {0.78, 0.76, 0.72}, rough = 1, density = 1500, bounce = 0.2, friction = 0.7, roll = 0.02, pitch = 200, ring = 0.05})
	RUBBER = material({name = "rubber", color = {0.75, 0.07, 0.035}, rough = 0.5, density = 1100, bounce = 0.85, friction = 0.9, roll = 0.01, pitch = 70, ring = 0.12})
	WOOD = material({name = "wood", color = {0.36, 0.19, 0.085}, other = {0.24, 0.115, 0.05}, pattern = .Rings, scale = 0.035, rough = 0.45, density = 700, bounce = 0.4, friction = 0.5, roll = 0.01, pitch = 260, ring = 0.16})
	LAMP = material({name = "lamp", color = {1.0, 0.72, 0.42}, glow = 6, rough = 1, density = 1200, bounce = 0.5, friction = 0.4, roll = 0.01, pitch = 400, ring = 0.4})
}
