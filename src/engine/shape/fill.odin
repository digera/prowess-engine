package shape

// What is inside a shape: so many places spread evenly through it, each for an equal part of its volume. Water asks this, to know how much of
// a thing is under it.
Fill :: struct {
	at:     [FILL]Vec3,
	count:  int,
	volume: f32, // of the shape at size 1
}
FILL :: 48

fill :: proc(s: Shape) -> (f: Fill) {
	b := bounds(s)
	d := b.hi - b.lo
	TRIES :: 12000
	inside := 0
	part :: proc "contextless" (i, base: int) -> f32 { // the digits of i, read backward: evenly spread, and not in rows
		i := i
		v, k := f32(0), f32(1)
		for i > 0 {
			k /= f32(base)
			v += k * f32(i % base)
			i /= base
		}
		return v
	}
	for i in 1 ..= TRIES {
		p := b.lo + d * {part(i, 2), part(i, 3), part(i, 5)}
		if distance(s, p) > 0 do continue
		if f.count < FILL {
			f.at[f.count] = p
			f.count += 1
		}
		inside += 1
	}
	f.volume = d.x * d.y * d.z * f32(inside) / TRIES
	return
}
