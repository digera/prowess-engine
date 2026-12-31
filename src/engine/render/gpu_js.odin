package render

import "core:fmt"
import "vendor:wgpu"

// In a browser nobody may wait: whoever asks for a card, or for what a buffer holds, is called back later. So the page opens the card, since
// it can also say in kind words why there is none, and hands it over when it is there: web/main.js.

foreign import page "prowess"
@(default_calling_convention = "contextless")
foreign page {
	sorry :: proc(why: string) --- // the page says so, and that is the end
}

@(private)
die :: proc(args: ..any) -> ! {
	why := fmt.tprint(..args)
	sorry(why)
	panic(why)
}

gpu_take :: proc(g: ^Gpu, device: wgpu.Device, surface: wgpu.Surface, name: string, stamps: bool) {
	ctx = context
	g.device, g.surface, g.name, g.stamps = device, surface, name, stamps
	g.queue = wgpu.DeviceGetQueue(device)
	caps, _ := wgpu.SurfaceGetCapabilities(surface, nil)
	g.format = caps.formats[0] // never an sRGB one: the shaders encode the picture themselves
	wgpu.SurfaceCapabilitiesFreeMembers(caps)
	g.config = {
		device      = device,
		usage       = {.RenderAttachment},
		format      = g.format,
		presentMode = .Fifo,
		alphaMode   = .Opaque,
	}
}

gpu_acquire :: proc(g: ^Gpu) -> wgpu.Texture {
	return wgpu.SurfaceGetCurrentTexture(g.surface).texture
}

// Chrome on Windows makes HLSL of the shader and compiles that, which takes seconds. Meanwhile the page lives, and what was drawn before is
// drawn on, without the shapes that are new: `shape_at` says of those that they are far away.
@(private)
trace_later :: proc(r: ^Renderer, want: ^wgpu.RenderPipelineDescriptor) {
	wgpu.DeviceCreateRenderPipelineAsync(r.g.device, want, {userdata1 = r, callback = proc "c" (status: wgpu.CreatePipelineAsyncStatus, pipe: wgpu.RenderPipeline, message: string, u1, _: rawptr) {
			context = ctx
			r := (^Renderer)(u1)
			if r.coming == 0 do return // wgpu.js calls twice when it went wrong
			known := r.coming
			r.coming = 0
			if status != .Success do die("the shader would not compile:", message)
			if r.trace_pipe != nil do wgpu.RenderPipelineRelease(r.trace_pipe)
			r.trace_pipe, r.known = pipe, known
			r.built += 1
		}})
}
