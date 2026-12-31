package shape

import "core:fmt"
import "core:strings"

// The same trees, written out for the GPU: one function for each shape that is asked for, and `shape_at`, which picks among them.
// What comes back is the distance and what it is made of there.
wgsl :: proc(which: []Shape, allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	fmt.sbprintln(&b, "// Written by src/engine/shape/wgsl.odin from the shapes of the scene. Not to be changed by hand.")
	for s, i in which {
		count := 0
		fmt.sbprintfln(&b, "fn shape_%d(p0: vec3f) -> vec2f {{", i)
		d := emit(&b, s, "p0", &count)
		fmt.sbprintfln(&b, "  return %s;\n}}", d)
	}
	fmt.sbprintln(&b, "fn shape_at(which: u32, p: vec3f) -> vec2f {\n  switch which {")
	for _, i in which do fmt.sbprintfln(&b, "    case %du: {{ return shape_%d(p); }}", i, i)
	fmt.sbprintln(&b, "    default: { return vec2f(1e9, -1.0); }\n  }\n}")
	return strings.to_string(b)
}

@(private)
emit :: proc(b: ^strings.Builder, s: Shape, p: string, count: ^int) -> string {
	v3 :: proc(v: Vec3) -> string {return fmt.tprintf("vec3f(%.8e, %.8e, %.8e)", v.x, v.y, v.z)}
	n := nodes[s]
	count^ += 1
	d := fmt.tprintf("d%d", count^)
	q := fmt.tprintf("p%d", count^)
	bare :: proc(b: ^strings.Builder, d, format: string, args: ..any) {fmt.sbprintfln(b, "  let %s = vec2f(%s, -1.0);", d, fmt.tprintf(format, ..args))}
	switch n.op {
	case .Sphere:
		bare(b, d, "length(%s) - %.8e", p, n.r)
	case .Box:
		bare(b, d, "sd_box(%s, %s, %.8e)", p, v3(n.v), n.r)
	case .Capsule:
		bare(b, d, "sd_capsule(%s, %s, %s, %.8e)", p, v3(n.v), v3(n.w), n.r)
	case .Cylinder:
		bare(b, d, "sd_cylinder(%s, %.8e, %.8e, %.8e)", p, n.v.x, n.v.y, n.r)
	case .Cone:
		bare(b, d, "sd_cone(%s, %s)", p, v3(n.v))
	case .Torus:
		bare(b, d, "length(vec2f(length(%s.xz) - %.8e, %s.y)) - %.8e", p, n.v.x, p, n.r)
	case .Bowl:
		bare(b, d, "sd_bowl(%s, %.8e, %.8e, %.8e)", p, n.v.x, n.v.y, n.r)
	case .Move:
		fmt.sbprintfln(b, "  let %s = %s - %s;", q, p, v3(n.v))
		return emit(b, n.kid[0], q, count)
	case .Turn:
		fmt.sbprintfln(b, "  let %s = turn(vec4f(%.8e, %.8e, %.8e, %.8e), %s);", q, -n.q.x, -n.q.y, -n.q.z, n.q.w, p)
		return emit(b, n.kid[0], q, count)
	case .Swell:
		k := emit(b, n.kid[0], p, count)
		fmt.sbprintfln(b, "  let %s = %s - vec2f(%.8e, 0.0);", d, k, n.r)
	case .Paint:
		k := emit(b, n.kid[0], p, count)
		fmt.sbprintfln(b, "  let %s = paint(%s, %d.0);", d, k, n.mat)
	case .Join, .Melt, .Cut, .Common:
		k := emit(b, n.kid[0], p, count)
		fmt.sbprintfln(b, "  var %s = %s;", d, k)
		for o in n.kid[1:n.kids] {
			e := emit(b, o, p, count)
			#partial switch n.op {
			case .Join:
				fmt.sbprintfln(b, "  %s = join(%s, %s);", d, d, e)
			case .Common:
				fmt.sbprintfln(b, "  %s = common_(%s, %s);", d, d, e)
			case .Cut:
				fmt.sbprintfln(b, "  %s = cut(%s, %s);", d, d, e)
			case .Melt:
				fmt.sbprintfln(b, "  %s = melt(%s, %s, %.8e);", d, d, e, n.r)
			}
		}
	}
	return d
}
