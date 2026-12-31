package render

import "base:runtime"
import "core:fmt"
import "core:os"
import sdl "vendor:sdl3"
import "vendor:wgpu"
import "vendor:wgpu/sdl3glue"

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

@(private)
die :: proc(args: ..any) -> ! {
	fmt.eprintln(..args)
	os.exit(1)
}

// Vulkan by name, on Windows too: its D3D12 path has miscompiled shaders that Vulkan ran right. Without a window everything works the same,
// on a machine with no graphics card as well, if it has a Vulkan that runs on the processor (Mesa's lavapipe).
gpu_init :: proc(g: ^Gpu, window: ^sdl.Window, vsync: bool, latency: u32 = 2) {
	ctx = context
	wgpu.SetLogLevel(.Warn)
	extras := wgpu.InstanceExtras {
		chain = {sType = .InstanceExtras},
		backends = {.Vulkan} when ODIN_OS != .Darwin else {.Metal},
	}
	g.instance = wgpu.CreateInstance(&{nextInChain = &extras})
	if g.instance == nil do die("wgpu would not start")
	if window != nil do g.surface = sdl3glue.GetSurface(g.instance, window)

	wgpu.InstanceRequestAdapter(
		g.instance,
		&{compatibleSurface = g.surface, powerPreference = .HighPerformance, featureLevel = .Core},
		{
			mode = .AllowSpontaneos,
			callback = proc "c" (status: wgpu.RequestAdapterStatus, adapter: wgpu.Adapter, message: string, u1, u2: rawptr) {
				context = ctx
				if status != .Success do die("no graphics card would do:", message)
				(^Gpu)(u1).adapter = adapter
			},
			userdata1 = g,
		},
	)
	for g.adapter == nil do wgpu.InstanceProcessEvents(g.instance)
	info, _ := wgpu.AdapterGetInfo(g.adapter)
	g.name = fmt.aprintf("%s, %v", info.device, info.backendType)
	g.soft = info.adapterType == .CPU

	g.stamps = bool(wgpu.AdapterHasFeature(g.adapter, .TimestampQuery))
	want := [1]wgpu.FeatureName{.TimestampQuery}
	wgpu.AdapterRequestDevice(
		g.adapter,
		&{
			requiredFeatureCount = g.stamps ? 1 : 0,
			requiredFeatures = raw_data(want[:]),
			uncapturedErrorCallbackInfo = {
				callback = proc "c" (device: ^wgpu.Device, type: wgpu.ErrorType, message: string, u1, u2: rawptr) {
					context = ctx
					(^Gpu)(u1).errors += 1
					if (^Gpu)(u1).errors < 6 do fmt.eprintln("[wgpu]", type, message)
				},
				userdata1 = g,
			},
		},
		{
			mode = .AllowSpontaneos,
			callback = proc "c" (status: wgpu.RequestDeviceStatus, device: wgpu.Device, message: string, u1, u2: rawptr) {
				context = ctx
				if status != .Success do die("the graphics card would not open:", message)
				(^Gpu)(u1).device = device
			},
			userdata1 = g,
		},
	)
	for g.device == nil do wgpu.InstanceProcessEvents(g.instance)
	g.queue = wgpu.DeviceGetQueue(g.device)
	g.format = .BGRA8Unorm
	if g.surface == nil do return

	caps, ok := wgpu.SurfaceGetCapabilities(g.surface, g.adapter)
	if ok != .Success || caps.formatCount == 0 do die("the window cannot be drawn to")
	// The shaders encode the picture themselves, so a plain format is wanted, not an sRGB one.
	g.format = caps.formats[0]
	for f in caps.formats[:caps.formatCount] {
		if f == .BGRA8Unorm || f == .RGBA8Unorm {g.format = f;break}
	}
	mode := wgpu.PresentMode.Fifo
	if !vsync {
		for m in caps.presentModes[:caps.presentModeCount] do if m == .Immediate do mode = m
	}
	wgpu.SurfaceCapabilitiesFreeMembers(caps)
	// Finished frames that may wait for the screen: each is a frame of lag in the mouse. With one, a
	// frame that is dear to draw misses its turn now and then; with two, almost none does.
	g.extras = {
		chain = {sType = .SurfaceConfigurationExtras},
		desiredMaximumFrameLatency = latency,
	}
	g.config = {
		device      = g.device,
		usage       = {.RenderAttachment},
		format      = g.format,
		presentMode = mode,
		alphaMode   = .Auto,
	}
}

gpu_resize :: proc(g: ^Gpu, w, h: u32) {
	if g.surface == nil || w == 0 || h == 0 || (g.config.width == w && g.config.height == h) do return
	g.config.width = w
	g.config.height = h
	g.config.nextInChain = &g.extras
	wgpu.SurfaceConfigure(g.surface, &g.config)
}

// The next picture to draw to, or nil when there is none this frame (minimised, or just resized).
gpu_acquire :: proc(g: ^Gpu) -> (tex: wgpu.Texture) {
	st := wgpu.SurfaceGetCurrentTexture(g.surface)
	switch st.status {
	case .SuccessOptimal, .SuccessSuboptimal:
		return st.texture
	case .Outdated, .Lost:
		if st.texture != nil do wgpu.TextureRelease(st.texture)
		wgpu.SurfaceConfigure(g.surface, &g.config)
	case .Timeout, .Occluded:
		if st.texture != nil do wgpu.TextureRelease(st.texture)
	case .Error:
		die("the window's surface failed")
	}
	return nil
}

// Is there any GPU to draw with, be it one that is only software?
gpu_there :: proc() -> bool {
	extras := wgpu.InstanceExtras {
		chain    = {sType = .InstanceExtras},
		backends = {.Vulkan} when ODIN_OS != .Darwin else {.Metal},
	}
	instance := wgpu.CreateInstance(&{nextInChain = &extras})
	if instance == nil do return false
	defer wgpu.InstanceRelease(instance)
	state := 0
	wgpu.InstanceRequestAdapter(instance, &{powerPreference = .HighPerformance, featureLevel = .Core}, {mode = .AllowSpontaneos, userdata1 = &state, callback = proc "c" (status: wgpu.RequestAdapterStatus, a: wgpu.Adapter, _: string, u1, _: rawptr) {
			(^int)(u1)^ = status == .Success ? 1 : 2
			if a != nil do wgpu.AdapterRelease(a)
		}})
	for state == 0 do wgpu.InstanceProcessEvents(instance)
	return state == 1
}
