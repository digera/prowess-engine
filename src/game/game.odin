// The game. This folder is yours: the engine under src/engine knows nothing of it.
package game

import "prowess:world"

// Every scene there is. The first one is what starts. A new one is a file in this folder and a line here.
scenes := [?]world.Scene{bowl, ocean, brawl_scene, kids, blank}

find :: proc(name: string) -> ^world.Scene {
	if name == "" do return &scenes[0]
	for &s in scenes do if s.name == name do return &s
	return nil
}
