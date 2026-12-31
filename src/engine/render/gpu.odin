package render

import "base:runtime"
import "vendor:wgpu"

// How a graphics card is come by is told in gpu_native.odin and in gpu_js.odin; what is drawn with it is the same in both.
Gpu :: struct {
	instance: wgpu.Instance,
	surface:  wgpu.Surface, // nil when drawing to a file
	adapter:  wgpu.Adapter,
	device:   wgpu.Device,
	queue:    wgpu.Queue,
	config:   wgpu.SurfaceConfiguration,
	extras:   wgpu.SurfaceConfigurationExtras,
	format:   wgpu.TextureFormat,
	stamps:   bool, // the GPU can time itself
	name:     string,
	soft:     bool, // there is no card: the processor draws
	errors:   int,
}

@(private)
ctx: runtime.Context

gpu_resize :: proc(g: ^Gpu, w, h: u32) {
	if g.surface == nil || w == 0 || h == 0 || (g.config.width == w && g.config.height == h) do return
	g.config.width = w
	g.config.height = h
	when ODIN_OS != .JS do g.config.nextInChain = &g.extras
	wgpu.SurfaceConfigure(g.surface, &g.config)
}
