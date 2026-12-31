#+build !js
package render

import "core:strings"
import "vendor:wgpu"

import "prowess:sea"
import "prowess:shape"

@(private)
ASK := `
@group(0) @binding(0) var<storage, read> asked: array<vec4f>;
@group(0) @binding(1) var<storage, read_write> answer: array<f32>;
@compute @workgroup_size(64) fn ask(@builtin(global_invocation_id) id: vec3u) {
  if (id.x < arrayLength(&asked)) { answer[id.x] = shape_at(0u, asked[id.x].xyz).x; }
}
`

@(private)
ASK_SEA := `
struct Asking { sea: vec4f }
var<private> f: Asking;
@group(0) @binding(0) var<storage, read> asked: array<vec4f>;
@group(0) @binding(1) var<storage, read_write> answer: array<f32>;
@group(0) @binding(2) var<storage, read> waves: array<vec4f>;
@compute @workgroup_size(64) fn ask(@builtin(global_invocation_id) id: vec3u) {
  if (id.x >= arrayLength(&asked)) { return; }
  f.sea = vec4f(1.0, asked[id.x].y, 0.0, 0.0);
  answer[id.x] = sea_at(asked[id.x].xz, 0.0, WAVES).y;
}
`

// How high the GPU thinks the water stands at these places.
ask_sea :: proc(r: ^Renderer, s: ^sea.Sea, points: []Vec3, allocator := context.allocator) -> []f32 {
	from := strings.index(WATER, "const WAVES")
	head := strings.index(WATER, "const DEEP")
	a := strings.index(WATER, "fn sea_at")
	b := strings.index(WATER, "// Where a line goes into the water")
	return ask(r, strings.concatenate({WATER[from:head], WATER[a:b], ASK_SEA}, context.temp_allocator), points, s.waves[:], allocator)
}

// Asks the GPU itself how far these points are from a shape, with the same code that draws it.
ask_shape :: proc(r: ^Renderer, s: shape.Shape, points: []Vec3, allocator := context.allocator) -> []f32 {
	return ask(r, strings.concatenate({SOLIDS, shape.wgsl({s}, context.temp_allocator), ASK}, context.temp_allocator), points, nil, allocator)
}

@(private)
ask :: proc(r: ^Renderer, code: string, points: []Vec3, waves: []sea.Wave, allocator := context.allocator) -> []f32 {
	d := r.g.device
	m := module(r, "ask", code)
	defer wgpu.ShaderModuleRelease(m)
	pipe := wgpu.DeviceCreateComputePipeline(d, &{compute = {module = m, entryPoint = "ask"}})
	defer wgpu.ComputePipelineRelease(pipe)
	asked := make([]Vec4, len(points), context.temp_allocator)
	for p, i in points do asked[i].xyz = p
	size := u64(len(points) * size_of(f32))
	a := wgpu.DeviceCreateBuffer(d, &{size = size * 4, usage = {.Storage, .CopyDst}})
	b := wgpu.DeviceCreateBuffer(d, &{size = size, usage = {.Storage, .CopySrc}})
	c := wgpu.DeviceCreateBuffer(d, &{size = size, usage = {.MapRead, .CopyDst}})
	defer for x in ([3]wgpu.Buffer{a, b, c}) do wgpu.BufferRelease(x)
	wgpu.QueueWriteBuffer(r.g.queue, a, 0, raw_data(asked), uint(size * 4))
	layout := wgpu.ComputePipelineGetBindGroupLayout(pipe, 0)
	defer wgpu.BindGroupLayoutRelease(layout)
	e := [?]wgpu.BindGroupEntry{{binding = 0, buffer = a, size = wgpu.WHOLE_SIZE}, {binding = 1, buffer = b, size = wgpu.WHOLE_SIZE}, {binding = 2, buffer = r.waves, size = wgpu.WHOLE_SIZE}}
	if waves != nil do wgpu.QueueWriteBuffer(r.g.queue, r.waves, 0, raw_data(waves), uint(len(waves) * size_of(sea.Wave)))
	group := wgpu.DeviceCreateBindGroup(d, &{layout = layout, entryCount = waves == nil ? 2 : 3, entries = raw_data(e[:])})
	defer wgpu.BindGroupRelease(group)
	enc := wgpu.DeviceCreateCommandEncoder(d)
	p := wgpu.CommandEncoderBeginComputePass(enc)
	wgpu.ComputePassEncoderSetPipeline(p, pipe)
	wgpu.ComputePassEncoderSetBindGroup(p, 0, group)
	wgpu.ComputePassEncoderDispatchWorkgroups(p, u32(len(points) + 63) / 64, 1, 1)
	wgpu.ComputePassEncoderEnd(p)
	wgpu.ComputePassEncoderRelease(p)
	wgpu.CommandEncoderCopyBufferToBuffer(enc, b, 0, c, 0, size)
	cmd := wgpu.CommandEncoderFinish(enc)
	wgpu.QueueSubmit(r.g.queue, {cmd})
	wgpu.CommandBufferRelease(cmd)
	wgpu.CommandEncoderRelease(enc)
	out := make([]f32, len(points), allocator)
	if got, ok := fetch(r.g, c, size); ok {
		copy(out, ([^]f32)(raw_data(got))[:len(points)])
		wgpu.BufferUnmap(c)
	}
	return out
}
