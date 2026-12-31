package play

import "core:mem"
import "core:os"

import "prowess:world"

// A session is every input of somebody's game from its first tick on. With the scene and the seed that is all of it: played again it comes
// to the same world, bit for bit, on the machine it was made on. Whoever finds a bug presses F5 and hands over a file.
Session :: struct {
	scene:  string,
	seed:   u64,
	inputs: [dynamic]world.Input,
	print:  u64, // the world's fingerprint after the last of them
}

@(private)
Head :: struct {
	magic: [8]u8,
	seed:  u64,
	count: u32,
	name:  u32,
	print: u64,
}
@(private)
MAGIC :: [8]u8{'p', 'r', 'o', 'w', 'e', 's', 's', '1'}

session_save :: proc(s: ^Session, path: string) -> bool {
	head := Head{MAGIC, s.seed, u32(len(s.inputs)), u32(len(s.scene)), s.print}
	out: [dynamic]u8
	defer delete(out)
	append(&out, ..mem.ptr_to_bytes(&head))
	append(&out, s.scene)
	append(&out, ..mem.slice_to_bytes(s.inputs[:]))
	return os.write_entire_file(path, out[:]) == nil
}

session_load :: proc(path: string, allocator := context.allocator) -> (s: Session, ok: bool) {
	data, err := os.read_entire_file(path, allocator)
	if err != nil || len(data) < size_of(Head) do return
	head := mem.reinterpret_copy(Head, raw_data(data))
	if head.magic != MAGIC || len(data) != size_of(Head) + int(head.name) + int(head.count) * size_of(world.Input) do return
	s.scene, s.seed, s.print = string(data[size_of(Head):][:head.name]), head.seed, head.print
	s.inputs = make([dynamic]world.Input, head.count, allocator)
	copy(mem.slice_to_bytes(s.inputs[:]), data[size_of(Head) + int(head.name):])
	return s, true
}
