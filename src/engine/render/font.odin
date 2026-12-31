package render

import "core:math"

// The lettering is drawn, not loaded: each glyph is a pen path with squircle corners on a 100-unit capital, a workshop sign-writer's
// alphabet. It comes from In This Economy. The atlas holds the distance to the pen path, so one texture serves every size and weight.
//
// Path language: numbers are x y points, M starts a stroke, r N sets the corner radius for the points that follow, Z closes.

@(private) STROKE    :: f32(13)
@(private) SIDE      :: f32(7.5)
@(private) FONT_RES  :: f32(0.5)      // atlas pixels per unit
@(private) FONT_PAD  :: f32(34)       // units around the cap-height box
@(private) FONT_MAX  :: f32(34)       // units at distance 1.0; also the widest halo
@(private) FONT_COLS :: 11
@(private) FONT_CW   :: f32(92)
@(private) FONT_CH   :: f32(100)
@(private) FONT_TW   :: f32(1024)     // 256-byte rows
@(private) FONT_TH   :: f32(FONT_CH*11)

@(private) Glyph :: struct { r: rune, w: f32, path: string }
@(private, rodata) GLYPHS := [?]Glyph{
	{'\uFFFD', 44, "0 0 0 100 44 100 44 0 Z M 14 30 30 70 M 30 30 14 70"},
	{'{', 22, "22 110 r9 11 110 11 56 r5 1 50 11 44 11 -10 r9 22 -10"}, {'}', 22, "0 110 r9 11 110 11 56 r5 21 50 11 44 11 -10 r9 0 -10"},
	{'A', 60, "0 0 r5 30 100 r0 60 0 M 10 33 50 33"}, {'B', 52, "0 0 0 100 r23 49 100 49 54 r0 0 54 M 0 54 r26 52 54 52 0 r0 0 0"},
	{'C', 53, "53 76 r28 53 100 0 100 0 0 53 0 r0 53 24"}, {'D', 56, "0 0 0 100 r32 56 100 56 0 r0 0 0 0 100"},
	{'E', 45, "45 100 0 100 0 0 45 0 M 0 52 39 52"}, {'F', 44, "44 100 0 100 0 0 M 0 50 38 50"},
	{'G', 57, "56 77 r28 56 100 0 100 0 0 57 0 r0 57 47 33 47"}, {'H', 56, "0 0 0 100 M 56 0 56 100 M 0 52 56 52"},
	{'I', 28, "0 100 28 100 M 14 100 14 0 M 0 0 28 0"}, {'J', 42, "12 100 42 100 r25 42 0 0 0 r0 0 26"},
	{'K', 54, "0 0 0 100 M 51 100 0 42 M 18 62 54 0"}, {'L', 43, "0 100 0 0 43 0"}, {'M', 70, "0 0 0 100 35 36 70 100 70 0"},
	{'N', 57, "0 0 0 100 57 0 57 100"}, {'O', 60, "r31 0 0 0 100 60 100 60 0 Z"}, {'P', 50, "0 0 0 100 r27 50 100 50 45 r0 0 45"},
	{'Q', 60, "r31 0 0 0 100 60 100 60 0 Z M 36 26 62 -8"}, {'R', 52, "0 0 0 100 r26 50 100 50 48 r0 0 48 M 27 48 53 0"},
	{'S', 51, "49 79 r25 49 100 1 100 1 53 51 53 51 0 0 0 r0 0 22"}, {'T', 56, "0 100 56 100 M 28 100 28 0"},
	{'U', 56, "0 100 r29 0 0 56 0 r0 56 100"}, {'V', 60, "0 100 r3 30 0 r0 60 100"}, {'W', 86, "0 100 20 0 43 74 66 0 86 100"},
	{'X', 56, "0 0 56 100 M 0 100 56 0"}, {'Y', 58, "0 100 29 45 58 100 M 29 45 29 0"}, {'Z', 53, "0 100 53 100 0 0 53 0"},
	{'a', 43, "4 71 r22 43 71 r0 43 0 M 43 41 r19 0 41 0 0 40 0 r0 43 14"}, {'b', 46, "0 100 0 0 r24 46 0 46 71 r0 0 71"},
	{'c', 42, "42 53 r23 42 71 0 71 0 0 42 0 r0 42 18"}, {'d', 46, "46 100 46 0 r24 0 0 0 71 r0 46 71"},
	{'e', 46, "0 37 r0 46 37 r23 46 71 0 71 0 0 44 0 r0 44 14"}, {'f', 30, "11 0 r19 11 100 r0 32 100 M 0 71 29 71"},
	{'g', 46, "46 71 r23 46 -29 r0 5 -29 M 46 0 r24 0 0 0 71 r0 46 71"}, {'h', 44, "0 100 0 0 M 0 71 r23 44 71 r0 44 0"},
	{'i', 2, "1 71 1 0 M 1 96 1 98"}, {'j', 14, "14 71 r17 14 -29 r0 -4 -29 M 14 96 14 98"}, {'k', 42, "0 100 0 0 M 40 71 0 28 M 14 43 42 0"},
	{'l', 14, "0 100 r15 0 0 r0 15 0"}, {'m', 72, "0 0 0 71 r21 72 71 r0 72 0 M 36 71 36 0"}, {'n', 44, "0 0 0 71 r23 44 71 r0 44 0"},
	{'o', 46, "r24 0 0 0 71 46 71 46 0 Z"}, {'p', 46, "0 -29 0 71 r24 46 71 46 0 r0 0 0"}, {'q', 46, "46 -29 46 71 r24 0 71 0 0 r0 46 0"},
	{'r', 26, "0 0 r20 0 71 r0 27 71 M 0 71 0 0"}, {'s', 41, "39 57 r18 39 71 1 71 1 37 41 37 41 0 0 0 r0 0 14"}, {'t', 31, "11 96 r17 11 0 r0 32 0 M 0 71 30 71"},
	{'u', 44, "0 71 r23 0 0 44 0 r0 44 71 M 44 20 44 0"}, {'v', 44, "0 71 22 0 44 71"}, {'w', 66, "0 71 15 0 33 53 51 0 66 71"},
	{'x', 42, "0 0 42 71 M 0 71 42 0"}, {'y', 45, "0 71 r23 0 0 r0 45 0 M 45 71 r23 45 -29 r0 6 -29"}, {'z', 40, "0 71 40 71 0 0 40 0"},
	{'0', 51, "r27 0 0 0 100 51 100 51 0 Z"}, {'1', 51, "8 78 30 100 30 0 M 8 0 51 0"}, {'2', 51, "1 77 r26 1 100 50 100 r21 50 47 r0 0 0 51 0"},
	{'3', 51, "1 81 r24 1 100 49 100 49 54 r0 20 54 M 20 54 r26 51 54 51 0 0 0 r0 0 19"}, {'4', 51, "39 0 39 100 0 26 51 26"},
	{'5', 51, "47 100 4 100 4 59 r27 51 59 51 0 0 0 r0 0 18"}, {'6', 51, "48 81 r26 48 100 0 100 0 0 51 0 51 59 r0 0 59"},
	{'7', 51, "0 100 51 100 17 0"}, {'8', 51, "r22 3 54 3 100 48 100 48 54 Z M r26 0 0 0 54 51 54 51 0 Z"}, {'9', 51, "3 19 r26 3 0 51 0 51 100 0 100 0 41 r0 51 41"},
	{'.', 2, "1 0 1 2"}, {',', 6, "5 3 0 -15"}, {':', 2, "1 6 1 8 M 1 55 1 57"}, {';', 6, "5 3 0 -15 M 5 55 5 57"},
	{'!', 2, "1 100 1 34 M 1 0 1 2"}, {'?', 43, "0 79 r23 0 100 43 100 r20 43 51 r12 20 51 r0 20 32 M 20 0 20 2"},
	{'-', 28, "0 44 28 44"}, {'–', 51, "0 44 51 44"}, {'—', 84, "0 44 84 44"}, {'_', 51, "-6 -18 57 -18"},
	{'+', 44, "0 45 44 45 M 22 67 22 23"}, {'=', 44, "0 59 44 59 M 0 31 44 31"}, {'×', 38, "0 26 38 64 M 0 64 38 26"},
	{'/', 38, "0 -8 38 108"}, {'\\', 38, "0 108 38 -8"}, {'|', 2, "1 112 1 -12"},
	{'(', 17, "17 112 r24 0 112 0 -12 r0 17 -12"}, {')', 17, "0 112 r24 17 112 17 -12 r0 0 -12"},
	{'[', 17, "17 112 0 112 0 -12 17 -12"}, {']', 17, "0 112 17 112 17 -12 0 -12"},
	{'\'', 2, "1 100 1 74"}, {'"', 22, "1 100 1 74 M 21 100 21 74"}, {'*', 36, "18 102 18 60 M 1 92 35 70 M 1 70 35 92"},
	{'#', 56, "14 4 21 96 M 35 4 42 96 M 2 67 56 67 M 0 34 54 34"}, {'%', 78, "r14 0 60 0 102 27 102 27 60 Z M r14 51 -2 51 40 78 40 78 -2 Z M 14 0 64 100"},
	{'&', 60, "60 0 13 62 r19 7 101 43 101 43 60 r24 0 44 0 0 r26 50 0 r0 58 38"}, {'$', 51, "49 79 r25 49 100 1 100 1 53 51 53 51 0 0 0 r0 0 22 M 25 116 25 -16"},
	{'€', 54, "54 80 r28 54 100 10 100 10 0 54 0 r0 54 20 M -3 61 38 61 M -3 40 35 40"},
	{'°', 25, "r14 0 74 0 101 25 101 25 74 Z"}, {'²', 27, "0 92 r13 0 104 27 104 r10 27 80 r0 0 58 27 58"}, {'·', 2, "1 44 1 46"},
	{'•', 10, "r5 0 38 0 50 10 50 10 38 Z M 5 40 5 48"}, {'<', 38, "38 78 0 45 38 12"}, {'>', 38, "0 78 38 45 0 12"},
	{'→', 62, "0 45 60 45 M 38 69 62 45 38 21"}, {'←', 62, "62 45 2 45 M 24 69 0 45 24 21"},
	{'↑', 48, "24 0 24 92 M 0 69 24 93 48 69"}, {'↓', 48, "24 94 24 2 M 0 24 24 0 48 24"},
	{'▲', 54, "r3 0 8 27 78 54 8 Z M 14 18 40 18 M 27 24 27 56"}, {'▼', 54, "r3 0 80 27 10 54 80 Z M 14 70 40 70 M 27 64 27 32"},
	{'✓', 56, "0 42 20 14 56 84"}, {'★', 70, "r2 35 98 45 64 70 62 50 42 57 8 35 28 13 8 20 42 0 62 25 64 Z M 35 74 35 40 M 20 56 50 56 M 26 34 35 48 44 34"},
	{'@', 78, "56 28 r16 56 68 24 68 24 28 r8 52 28 r6 62 22 r24 78 22 78 100 0 100 0 -6 r0 60 -6"},
	{'~', 46, "0 36 r14 4 58 20 58 26 36 40 36 r0 46 54"}, {'^', 40, "0 68 20 100 40 68"},
}
#assert(len(GLYPHS) <= FONT_COLS*11)

@(private) font_adv: [len(GLYPHS)]f32
@(private) font_ext: [len(GLYPHS)]Vec4          // ink box of the pen path: x0, y0, x1, y1 in units, y down from the cap line
@(private) font_map: [128]u8                    // ASCII to glyph
@(private) SPACE_ADV :: f32(30)

@(private) glyph_of :: proc "contextless" (r: rune) -> int {
	if r < 128 do return int(font_map[r])
	for gl, i in GLYPHS do if gl.r == r do return i
	return 0
}
@(private) kern :: proc "contextless" (a, b: rune) -> f32 {
	has :: #force_inline proc "contextless" (s: string, r: rune) -> bool { for c in s do if c == r do return true; return false }
	if a == 0 || (a >= '0' && a <= '9') do return 0
	switch a {
	case 'T', 'Y', 'V', 'F', 'P', 'W': if has("acegopqsuvwxyz.,-", b) do return a == 'W' ? -5 : -11; if b == 'A' || b == 'J' do return -11
	case 'L': if has("TVYW", b) do return -12
	case 'A': if has("TVY", b) do return -11
	case 'r', 'f': if has(".,-", b) do return -9
	}
	return 0
}
@(private) Pen :: struct { segs: [256]Vec4, n: int, pts: [32]Vec2, rad: [32]f32, m: int }
@(private) pen_line :: proc(p: ^Pen, a, b: Vec2) { if p.n < len(p.segs) { p.segs[p.n] = {a.x, a.y, b.x, b.y}; p.n += 1 } }
@(private) pen_flush :: proc(p: ^Pen, closed: bool) {
	n := p.m; if n == 0 do return
	len2 :: proc(v: Vec2) -> f32 { return math.sqrt(v.x*v.x + v.y*v.y) }
	if n == 1 { pen_line(p, p.pts[0], p.pts[0]); p.m = 0; return }
	last := p.pts[0]; first: Vec2; started := false
	for k in 0..<n {
		c := p.pts[k]
		if !closed && (k == 0 || k == n-1) { if started do pen_line(p, last, c); last = c; started = true; continue }
		a := p.pts[(k+n-1)%n]; b := p.pts[(k+1)%n]
		la := len2(a-c); lb := len2(b-c)
		ha: f32 = !closed && k == 1 ? 1 : 0.5; hb: f32 = !closed && k == n-2 ? 1 : 0.5
		r := min(p.rad[k], la*ha, lb*hb)
		if r < 0.5 { if started do pen_line(p, last, c); else { first = c }; last = c; started = true; continue }
		s := c + (a-c)/la*r; e := c + (b-c)/lb*r
		if started do pen_line(p, last, s); else do first = s
		// Handles longer than a circle's make the squarish shoulder that gives the face its character.
		H :: f32(0.64); c0 := s + (c-s)*H; c1 := e + (c-e)*H; prev := s
		for i in 1..=10 { t := f32(i)/10; u := 1-t; q := s*(u*u*u) + c0*(3*u*u*t) + c1*(3*u*t*t) + e*(t*t*t); pen_line(p, prev, q); prev = q }
		last = e; started = true
	}
	if closed do pen_line(p, last, first)
	p.m = 0
}
@(private) pen_parse :: proc(p: ^Pen, path: string) {
	p.n = 0; p.m = 0; r: f32; i := 0; have_x := false; x: f32
	for i < len(path) {
		switch c := path[i]; c {
		case ' ': i += 1
		case 'M': pen_flush(p, false); i += 1
		case 'Z': pen_flush(p, true); i += 1
		case:
			rad := c == 'r'; if rad do i += 1
			neg := false; if path[i] == '-' { neg = true; i += 1 }
			v: f32; for i < len(path) && path[i] >= '0' && path[i] <= '9' { v = v*10 + f32(path[i]-'0'); i += 1 }
			if neg do v = -v
			if rad { r = v } else if !have_x { x = v; have_x = true } else { p.pts[p.m] = {x, v}; p.rad[p.m] = r; p.m += 1; have_x = false }
		}
	}
	pen_flush(p, false)
}
// Metrics, and the distance to the pen path of every glyph.
@(private) font_build :: proc(px: []u8) {
	W :: int(FONT_TW)
	for &b in px do b = 255
	pen := new(Pen); defer free(pen)
	for &m in font_map do m = 0
	for gl, gi in GLYPHS {
		if gl.r < 128 do font_map[gl.r] = u8(gi)
		pen_parse(pen, gl.path)
		lo, hi: Vec2 = 1e9, -1e9
		for &s in pen.segs[:pen.n] {
			// to the ink box: strokes stay inside the capital height, y down
			s = {s.x + SIDE + STROKE*0.5, 100 - STROKE*0.5 - s.y*(100-STROKE)*0.01, s.z + SIDE + STROKE*0.5, 100 - STROKE*0.5 - s.w*(100-STROKE)*0.01}
			lo = {min(lo.x, s.x, s.z), min(lo.y, s.y, s.w)}; hi = {max(hi.x, s.x, s.z), max(hi.y, s.y, s.w)}
		}
		font_ext[gi] = {lo.x, lo.y, hi.x, hi.y}
		font_adv[gi] = gl.w + STROKE + 2*SIDE
		cx := (gi % FONT_COLS)*int(FONT_CW); cy := (gi / FONT_COLS)*int(FONT_CH)
		x0 := max(int((lo.x + FONT_PAD - FONT_MAX)*FONT_RES), 0); x1 := min(int((hi.x + FONT_PAD + FONT_MAX)*FONT_RES)+2, int(FONT_CW))
		y0 := max(int((lo.y + FONT_PAD - FONT_MAX)*FONT_RES), 0); y1 := min(int((hi.y + FONT_PAD + FONT_MAX)*FONT_RES)+2, int(FONT_CH))
		for y in y0..<y1 do for x in x0..<x1 {
			q := Vec2{(f32(x)+0.5)/FONT_RES - FONT_PAD, (f32(y)+0.5)/FONT_RES - FONT_PAD}; best: f32 = 1e9
			for s in pen.segs[:pen.n] {
				a := s.xy; d := s.zw - a; v := q - a; l := d.x*d.x + d.y*d.y
				t := l > 0 ? clamp((v.x*d.x + v.y*d.y)/l, 0, 1) : 0
				e := v - d*t; best = min(best, e.x*e.x + e.y*e.y)
			}
			px[(cy+y)*W + cx+x] = u8(clamp(math.sqrt(best)/FONT_MAX, 0, 1)*255 + 0.5)
		}
	}
	font_adv[0] = 44 + STROKE + 2*SIDE
}
