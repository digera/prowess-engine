// The picture: a world goes in, light comes out. Nothing in here changes the world.
package render

import "core:fmt"
import "core:math"
import "core:slice"
import "core:strings"
import "vendor:wgpu"

import "prowess:sea"
import "prowess:shape"
import "prowess:world"

@(private)
SOLIDS := #load("shaders/solids.wgsl", string)
@(private)
COMMON := #load("shaders/common.wgsl", string)
@(private)
SKY := #load("shaders/sky.wgsl", string)
@(private)
WATER := #load("shaders/sea.wgsl", string)
@(private)
TRACE := #load("shaders/trace.wgsl", string)
@(private)
POST := #load("shaders/post.wgsl", string)
@(private)
WORDS := #load("shaders/words.wgsl", string)

HDR :: wgpu.TextureFormat.RGBA16Float
SPILLS :: 5
LETTERS_MOST :: 2048

Frame :: struct {
	eye:     Vec3,
	time:    f32,
	right:   Vec3,
	samples: f32,
	up:      Vec3,
	things:  f32,
	fwd:     Vec3,
	bounces: f32,
	size:    Vec2,
	full:    Vec2,
	lamp:    Vec3,
	wide:    f32,
	shine:   Vec3,
	sky:     world.Sky,
	sea:     Vec4,
}

Light :: struct {
	lamp:  Vec3, // the way to it, of length one
	wide:  f32, // how soft its shadows are
	shine: Vec3,
}
lights := [world.Sky]Light {
	.Studio = {{0.4313, 0.8086, 0.4002}, 0.16, {3.1, 2.75, 2.35}},
	.Day    = {{-0.5963, 0.5000, -0.6280}, 0.05, {3.3, 2.75, 2.05}},
}

Gpu_Material :: struct {
	color:   Vec3,
	metal:   f32,
	other:   Vec3,
	rough:   f32,
	glow:    f32,
	scale:   f32,
	pattern: u32,
	_:       f32,
}

Letter :: struct {
	box:   Vec4,
	uv:    Vec2,
	step:  f32,
	scale: f32,
	color: Vec4,
	half:  f32,
	round: f32, // points: the radius, if it is a circle and no letter
	line:  f32, // points, and 0 is fog
	soft:  f32, // points
}

Target :: struct {
	tex:  wgpu.Texture,
	view: wgpu.TextureView,
	w, h: u32,
}

// How much work goes into a picture.
Care :: struct {
	scale:   f32, // of its lines, 0..1
	samples: int, // lines of sight to a point
	bounces: int, // from mirror to mirror
	most:    f32, // points at most, if the picture has more than that. 0: as many as it has
}

Renderer :: struct {
	g:            ^Gpu,
	shapes:       [dynamic]shape.Shape, // which ones the GPU knows, in its order
	bounds:       [dynamic]shape.Bounds,
	tree:         Tree,
	letters:      [dynamic]Letter,
	frame:        wgpu.Buffer,
	things:       wgpu.Buffer,
	nodes:        wgpu.Buffer,
	materials:    wgpu.Buffer,
	waves:        wgpu.Buffer,
	post:         [SPILLS + 2]wgpu.Buffer,
	sheet:        wgpu.Buffer,
	letter_buf:   wgpu.Buffer,
	smp:          wgpu.Sampler,
	font:         Target,
	trace_layout: wgpu.BindGroupLayout,
	trace_pipe:   wgpu.RenderPipeline, // nil until there are shapes
	trace_group:  wgpu.BindGroup,
	post_layout:  wgpu.BindGroupLayout,
	halve, double_, show, words: wgpu.RenderPipeline,
	words_group:  wgpu.BindGroup,
	light:        Target,
	spill:        [SPILLS]Target,
	groups:       [SPILLS * 2]wgpu.BindGroup, // down, then up
	show_group:   wgpu.BindGroup,
	full:         [2]u32,
	built:        int, // times the shapes were compiled
	known:        int, // so many of the shapes are in trace_pipe
	coming:       int, // and so many in the one that is being compiled meanwhile, where that is possible: gpu_js.odin
	clock:        Clock,
}

renderer_init :: proc(r: ^Renderer, g: ^Gpu) {
	r^ = {g = g}
	d := g.device
	buffer :: proc(d: wgpu.Device, size: int, usage: wgpu.BufferUsageFlags) -> wgpu.Buffer {
		return wgpu.DeviceCreateBuffer(d, &{size = u64(size), usage = usage + {.CopyDst}})
	}
	r.frame = buffer(d, size_of(Frame), {.Uniform})
	r.things = buffer(d, size_of(Gpu_Thing) * THINGS_MOST, {.Storage})
	r.nodes = buffer(d, size_of(Gpu_Node) * THINGS_MOST * 2, {.Storage})
	r.materials = buffer(d, size_of(Gpu_Material) * 256, {.Storage})
	r.waves = buffer(d, size_of(sea.Wave) * sea.WAVES, {.Storage})
	r.sheet = buffer(d, 16, {.Uniform})
	r.letter_buf = buffer(d, size_of(Letter) * LETTERS_MOST, {.Storage})
	for &b in r.post do b = buffer(d, 32, {.Uniform})
	r.smp = wgpu.DeviceCreateSampler(d, &{magFilter = .Linear, minFilter = .Linear, addressModeU = .ClampToEdge, addressModeV = .ClampToEdge, addressModeW = .ClampToEdge, maxAnisotropy = 1, lodMaxClamp = 1})

	storage := wgpu.BufferBindingLayout{type = .ReadOnlyStorage}
	seen := wgpu.ShaderStageFlags{.Fragment}
	entries := [?]wgpu.BindGroupLayoutEntry {
		{binding = 0, visibility = seen + {.Compute}, buffer = {type = .Uniform}},
		{binding = 1, visibility = seen, buffer = storage},
		{binding = 2, visibility = seen, buffer = storage},
		{binding = 3, visibility = seen, buffer = storage},
		{binding = 4, visibility = seen, buffer = storage},
	}
	r.trace_layout = wgpu.DeviceCreateBindGroupLayout(d, &{entryCount = len(entries), entries = raw_data(entries[:])})
	bound := [?]wgpu.BindGroupEntry{{binding = 0, buffer = r.frame, size = wgpu.WHOLE_SIZE}, {binding = 1, buffer = r.things, size = wgpu.WHOLE_SIZE}, {binding = 2, buffer = r.nodes, size = wgpu.WHOLE_SIZE}, {binding = 3, buffer = r.materials, size = wgpu.WHOLE_SIZE}, {binding = 4, buffer = r.waves, size = wgpu.WHOLE_SIZE}}
	r.trace_group = wgpu.DeviceCreateBindGroup(d, &{layout = r.trace_layout, entryCount = len(bound), entries = raw_data(bound[:])})

	picture := wgpu.TextureBindingLayout{sampleType = .Float, viewDimension = ._2D}
	posts := [?]wgpu.BindGroupLayoutEntry {
		{binding = 0, visibility = seen, buffer = {type = .Uniform}},
		{binding = 1, visibility = seen, sampler = {type = .Filtering}},
		{binding = 2, visibility = seen, texture = picture},
		{binding = 3, visibility = seen, texture = picture},
	}
	r.post_layout = wgpu.DeviceCreateBindGroupLayout(d, &{entryCount = len(posts), entries = raw_data(posts[:])})
	add := wgpu.BlendState{color = {.Add, .One, .One}, alpha = {.Add, .One, .One}}
	over := wgpu.BlendState{color = {.Add, .One, .OneMinusSrcAlpha}, alpha = {.Add, .One, .OneMinusSrcAlpha}}
	m := module(r, "post", POST)
	r.halve = pipeline(r, r.post_layout, m, "whole", "halve", HDR)
	r.double_ = pipeline(r, r.post_layout, m, "whole", "double", HDR, &add)
	r.show = pipeline(r, r.post_layout, m, "whole", "show", g.format)
	wgpu.ShaderModuleRelease(m)

	W, H :: int(FONT_TW), int(FONT_TH)
	px := make([]u8, W * H)
	defer delete(px)
	font_build(px)
	target(r, &r.font, u32(W), u32(H), .R8Unorm, {.TextureBinding, .CopyDst})
	wgpu.QueueWriteTexture(g.queue, &{texture = r.font.tex, aspect = .All}, raw_data(px), uint(W * H), &{bytesPerRow = u32(W), rowsPerImage = u32(H)}, &{u32(W), u32(H), 1})
	m = module(r, "words", WORDS)
	r.words = pipeline(r, nil, m, "vs", "fs", g.format, &over, .TriangleStrip)
	wgpu.ShaderModuleRelease(m)
	layout := wgpu.RenderPipelineGetBindGroupLayout(r.words, 0)
	defer wgpu.BindGroupLayoutRelease(layout)
	lettered := [?]wgpu.BindGroupEntry{{binding = 0, buffer = r.sheet, size = wgpu.WHOLE_SIZE}, {binding = 1, buffer = r.letter_buf, size = wgpu.WHOLE_SIZE}, {binding = 2, textureView = r.font.view}, {binding = 3, sampler = r.smp}}
	r.words_group = wgpu.DeviceCreateBindGroup(d, &{layout = layout, entryCount = len(lettered), entries = raw_data(lettered[:])})
	clock_init(&r.clock, g)
}

@(private)
module :: proc(r: ^Renderer, name, code: string) -> wgpu.ShaderModule {
	src := wgpu.ShaderSourceWGSL{chain = {sType = .ShaderSourceWGSL}, code = code}
	before := r.g.errors
	m := wgpu.DeviceCreateShaderModule(r.g.device, &{nextInChain = &src, label = name})
	if r.g.errors > before do die("the shader", name, "does not compile: see above. The shapes in it are written by src/engine/shape/wgsl.odin")
	return m
}

@(private)
pipeline :: proc(r: ^Renderer, layout: wgpu.BindGroupLayout, m: wgpu.ShaderModule, vs, fs: string, format: wgpu.TextureFormat, blend: ^wgpu.BlendState = nil, topology := wgpu.PrimitiveTopology.TriangleList, later := false) -> wgpu.RenderPipeline {
	layout := layout
	l: wgpu.PipelineLayout
	if layout != nil do l = wgpu.DeviceCreatePipelineLayout(r.g.device, &{bindGroupLayoutCount = 1, bindGroupLayouts = &layout})
	defer if l != nil do wgpu.PipelineLayoutRelease(l)
	color := wgpu.ColorTargetState{format = format, blend = blend, writeMask = wgpu.ColorWriteMaskFlags_All}
	want := wgpu.RenderPipelineDescriptor {
		layout = l,
		vertex = {module = m, entryPoint = vs},
		primitive = {topology = topology},
		multisample = {count = 1, mask = 0xFFFFFFFF},
		fragment = &{module = m, entryPoint = fs, targetCount = 1, targets = &color},
	}
	when ODIN_OS == .JS do if later {
		trace_later(r, &want)
		return nil
	}
	return wgpu.DeviceCreateRenderPipeline(r.g.device, &want)
}

target :: proc(r: ^Renderer, t: ^Target, w, h: u32, format: wgpu.TextureFormat, usage: wgpu.TextureUsageFlags) {
	target_end(t)
	t.w, t.h = max(w, 1), max(h, 1)
	t.tex = wgpu.DeviceCreateTexture(r.g.device, &{size = {t.w, t.h, 1}, mipLevelCount = 1, sampleCount = 1, dimension = ._2D, format = format, usage = usage})
	t.view = wgpu.TextureCreateView(t.tex)
}
target_end :: proc(t: ^Target) {
	if t.view != nil do wgpu.TextureViewRelease(t.view)
	if t.tex != nil do wgpu.TextureRelease(t.tex)
	t^ = {}
}

// The shapes of this world, if there is one among them that the GPU does not know yet. That compiles the shader anew, which takes a moment:
// so make shapes when a scene begins. To put more things of shapes that are there already costs nothing.
renderer_shapes :: proc(r: ^Renderer, w: ^world.World) {
	for &t in w.things do if t.on && !t.unseen && !slice.contains(r.shapes[:], t.shape) {
		append(&r.shapes, t.shape)
		append(&r.bounds, shape.bounds(t.shape))
	}
	if r.known == len(r.shapes) && r.trace_pipe != nil do return
	when ODIN_OS == .JS do if r.coming != 0 do return // one after the other
	code := strings.concatenate({COMMON, SOLIDS, shape.wgsl(r.shapes[:], context.temp_allocator), SKY, WATER, own_looks(context.temp_allocator), TRACE}, context.temp_allocator)
	m := module(r, "trace", code)
	defer wgpu.ShaderModuleRelease(m)
	when ODIN_OS == .JS {
		r.coming = len(r.shapes)
		_ = pipeline(r, r.trace_layout, m, "whole", "trace", HDR, later = true)
	} else {
		if r.trace_pipe != nil do wgpu.RenderPipelineRelease(r.trace_pipe)
		r.trace_pipe = pipeline(r, r.trace_layout, m, "whole", "trace", HDR)
		r.known = len(r.shapes)
		r.built += 1
	}
}

// The looks that materials bring along themselves, as one function that picks among them.
@(private)
own_looks :: proc(allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	for m, i in shape.materials do if m.code != "" do fmt.sbprintfln(&b, "fn own_%d(p: vec3f, n: vec3f, grain: f32, look: vec4f, m0: Material) -> Material {{\n  var m = m0;\n%s\n  return m;\n}}", i, m.code)
	fmt.sbprintln(&b, "fn own(which: u32, p: vec3f, n: vec3f, grain: f32, look: vec4f, m: Material) -> Material {\n  switch which {")
	for m, i in shape.materials do if m.code != "" do fmt.sbprintfln(&b, "    case %du: {{ return own_%d(p, n, grain, look, m); }}", i, i)
	fmt.sbprintln(&b, "    default: { return m; }\n  }\n}")
	return strings.to_string(b)
}

@(private)
resize :: proc(r: ^Renderer, full: [2]u32, scale: f32) {
	w, h := max(u32(f32(full.x) * scale + 0.5), 1), max(u32(f32(full.y) * scale + 0.5), 1)
	if r.full == full && r.light.w == w && r.light.h == h do return
	r.full = full
	target(r, &r.light, w, h, HDR, {.RenderAttachment, .TextureBinding})
	for &s, i in r.spill do target(r, &s, w >> u32(i + 1), h >> u32(i + 1), HDR, {.RenderAttachment, .TextureBinding})
	group :: proc(r: ^Renderer, g: ^wgpu.BindGroup, u: wgpu.Buffer, a, b: ^Target) {
		if g^ != nil do wgpu.BindGroupRelease(g^)
		e := [?]wgpu.BindGroupEntry{{binding = 0, buffer = u, size = wgpu.WHOLE_SIZE}, {binding = 1, sampler = r.smp}, {binding = 2, textureView = a.view}, {binding = 3, textureView = b.view}}
		g^ = wgpu.DeviceCreateBindGroup(r.g.device, &{layout = r.post_layout, entryCount = len(e), entries = raw_data(e[:])})
	}
	for i in 0 ..< SPILLS {
		from := i == 0 ? &r.light : &r.spill[i - 1]
		group(r, &r.groups[i], r.post[0], from, from)
		if i > 0 do group(r, &r.groups[SPILLS + i], r.post[0], &r.spill[i], &r.spill[i])
	}
	group(r, &r.show_group, r.post[0], &r.light, &r.spill[0])
}

// One picture of the world, into view.
render :: proc(r: ^Renderer, w: ^world.World, share: f32, view: wgpu.TextureView, full: [2]u32, care: Care) {
	q := r.g.queue
	renderer_shapes(r, w)
	if r.trace_pipe == nil do return // still being compiled
	resize(r, full, care.most > 0 ? min(care.scale, math.sqrt(care.most / f32(full.x * full.y))) : care.scale)
	tree_build(&r.tree, w, r, share)
	e := world.eye(world.view_between(w, share))
	wide := f32(full.x) / f32(full.y)
	frame := Frame {
		eye     = e.at,
		time    = f32(math.mod((f64(w.tick) + f64(share)) * f64(world.DT), 3600)),
		right   = e.right * e.tan * wide,
		up      = e.up * e.tan,
		fwd     = e.fwd,
		samples = f32(max(care.samples, 1)),
		things  = f32(len(r.tree.sorted)),
		bounces = f32(care.bounces),
		size    = {f32(r.light.w), f32(r.light.h)},
		full    = {f32(full.x), f32(full.y)},
		lamp    = lights[w.sky].lamp,
		wide    = lights[w.sky].wide,
		shine   = lights[w.sky].shine,
		sky     = w.sky,
	}
	if w.sea.on {
		s := w.sea // as it is at the very moment of the picture, and not at the last tick
		sea.at(&s, (f64(w.tick) - 1 + f64(share)) * f64(world.DT))
		frame.sea = {1, s.level, s.level, s.level}
		for o in s.waves do frame.sea.zw += {1.25, -0.75} * o.high
		wgpu.QueueWriteBuffer(q, r.waves, 0, &s.waves, size_of(s.waves))
	}
	wgpu.QueueWriteBuffer(q, r.frame, 0, &frame, size_of(frame))
	if len(r.tree.sorted) > 0 do wgpu.QueueWriteBuffer(q, r.things, 0, raw_data(r.tree.sorted), uint(len(r.tree.sorted) * size_of(Gpu_Thing)))
	wgpu.QueueWriteBuffer(q, r.nodes, 0, raw_data(r.tree.nodes), uint(len(r.tree.nodes) * size_of(Gpu_Node)))
	mats: [256]Gpu_Material
	for m, i in shape.materials[:min(len(shape.materials), 256)] do mats[i] = {m.color, m.metal, m.other, m.rough, m.glow, m.scale, u32(m.pattern), 0}
	wgpu.QueueWriteBuffer(q, r.materials, 0, &mats, size_of(mats))
	post := [8]f32{f32(r.light.w), f32(r.light.h), f32(full.x), f32(full.y), 0, 0, 0, 0}
	wgpu.QueueWriteBuffer(q, r.post[0], 0, &post, size_of(post))
	set_words(r, w, full)

	enc := wgpu.DeviceCreateCommandEncoder(r.g.device)
	stamp := clock_start(&r.clock)
	draw :: proc(enc: wgpu.CommandEncoder, pipe: wgpu.RenderPipeline, group: wgpu.BindGroup, view: wgpu.TextureView, load := wgpu.LoadOp.Clear, stamp: ^wgpu.PassTimestampWrites = nil) {
		p := wgpu.CommandEncoderBeginRenderPass(enc, &{colorAttachmentCount = 1, colorAttachments = &wgpu.RenderPassColorAttachment{view = view, depthSlice = wgpu.DEPTH_SLICE_UNDEFINED, loadOp = load, storeOp = .Store}, timestampWrites = stamp})
		wgpu.RenderPassEncoderSetPipeline(p, pipe)
		wgpu.RenderPassEncoderSetBindGroup(p, 0, group)
		wgpu.RenderPassEncoderDraw(p, 3, 1, 0, 0)
		wgpu.RenderPassEncoderEnd(p)
		wgpu.RenderPassEncoderRelease(p)
	}
	draw(enc, r.trace_pipe, r.trace_group, r.light.view, stamp = stamp)
	for i in 0 ..< SPILLS do draw(enc, r.halve, r.groups[i], r.spill[i].view)
	for i := SPILLS - 1; i > 0; i -= 1 do draw(enc, r.double_, r.groups[SPILLS + i], r.spill[i - 1].view, .Load)
	draw(enc, r.show, r.show_group, view)
	if len(r.letters) > 0 {
		p := wgpu.CommandEncoderBeginRenderPass(enc, &{colorAttachmentCount = 1, colorAttachments = &wgpu.RenderPassColorAttachment{view = view, depthSlice = wgpu.DEPTH_SLICE_UNDEFINED, loadOp = .Load, storeOp = .Store}})
		wgpu.RenderPassEncoderSetPipeline(p, r.words)
		wgpu.RenderPassEncoderSetBindGroup(p, 0, r.words_group)
		wgpu.RenderPassEncoderDraw(p, 4, u32(len(r.letters)), 0, 0)
		wgpu.RenderPassEncoderEnd(p)
		wgpu.RenderPassEncoderRelease(p)
	}
	clock_stop(&r.clock, enc)
	cmd := wgpu.CommandEncoderFinish(enc)
	wgpu.QueueSubmit(q, {cmd})
	wgpu.CommandBufferRelease(cmd)
	wgpu.CommandEncoderRelease(enc)
	clock_read(&r.clock)
}

// The words of the world, letter by letter.
@(private)
set_words :: proc(r: ^Renderer, w: ^world.World, full: [2]u32) {
	clear(&r.letters)
	half := Vec2{f32(full.x), f32(full.y)} / 2
	for word in w.words {
		if word.round > 0 {
			mid, far := Vec2{half.x + word.at.x * half.y, half.y - word.at.y * half.y}, word.round * half.y
			line := word.line > 0 ? max(word.line * half.y, 1.2) : 0
			soft := word.soft * half.y
			reach := far + line * 2 + soft * 2 + 3
			if len(r.letters) < LETTERS_MOST do append(&r.letters, Letter{box = {mid.x - reach, mid.y - reach, mid.x + reach, mid.y + reach}, color = word.color, round = far, line = line, soft = soft})
			continue
		}
		k := word.size * half.y / 100 // points to a unit of the pen
		wide: f32
		last: rune
		for c in word.text {
			wide += advance(c) + kern(last, c)
			last = c
		}
		x := half.x + word.at.x * half.y - (word.mid ? wide * k / 2 : 0)
		y := half.y - word.at.y * half.y
		thick := max(k * STROKE * 0.5, 0.55)
		thick = min(thick, FONT_MAX * k - 0.6)
		pad := thick * 2.8 + 2
		last = 0
		for c in word.text {
			x += kern(last, c) * k
			last = c
			if c != ' ' && len(r.letters) < LETTERS_MOST {
				i := glyph_of(c)
				e := font_ext[i]
				edge := min(pad, (FONT_PAD - 1) * k)
				box := Vec4{x + e.x * k - edge, y + e.y * k - edge, x + e.z * k + edge, y + e.w * k + edge}
				uv := Vec2{f32(i % FONT_COLS) * FONT_CW, f32(i / FONT_COLS) * FONT_CH} + ({box.x - x, box.y - y} / k + FONT_PAD) * FONT_RES
				append(&r.letters, Letter{box = box, uv = uv / {FONT_TW, FONT_TH}, step = FONT_RES / k, scale = FONT_MAX * k, color = word.color, half = thick})
			}
			x += advance(c) * k
		}
	}
	clear(&w.words)
	if len(r.letters) == 0 do return
	sheet := [4]f32{f32(full.x), f32(full.y), 0, 0}
	wgpu.QueueWriteBuffer(r.g.queue, r.sheet, 0, &sheet, size_of(sheet))
	wgpu.QueueWriteBuffer(r.g.queue, r.letter_buf, 0, raw_data(r.letters), uint(len(r.letters) * size_of(Letter)))
}

@(private)
advance :: proc "contextless" (r: rune) -> f32 {return r == ' ' ? SPACE_ADV : font_adv[glyph_of(r)]}
