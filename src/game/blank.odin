package game

import s "prowess:shape"
import "prowess:world"

// The smallest scene: a floor and one thing. Copy this file to begin a game.
blank := world.Scene {
	name  = "blank",
	about = "a floor and one thing on it: copy it to begin",
	begin = proc(w: ^world.World) {
		_ = world.put(w, {name = "floor", shape = s.paint(s.box({20, 0.5, 20}), s.STONE), at = {0, -0.5, 0}})
		mallet := s.join(
			s.paint(s.capsule({-0.5, 0, 0}, {0.35, 0, 0}, 0.04), s.WOOD),
			s.paint(s.move(s.cylinder(0.14, 0.2, 0.03), {0.42, 0, 0}), s.RUBBER),
		)
		_ = world.put(w, {name = "mallet", shape = mallet, at = {0, 1, 0}, moves = true})
		w.view = {at = {0, 0.3, 0}, yaw = 0.5, pitch = 0.4, far = 3.5, fov = 0.7}
	},
	tick = proc(w: ^world.World) {
		world.orbit(w)
	},
}
