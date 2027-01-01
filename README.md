# Prowess

A small engine to start a game on, with a group and with agents. [Odin](https://odin-lang.org), [Box3D](https://github.com/erincatto/box3d),
wgpu and SDL3. Everything in it is code: there is no image, model or sound file, and what a thing looks like is what it is.

![Silver balls in a blue bowl with a rim of gold](docs/bowl.jpg)

```odin
bowl := s.join(s.paint(s.bowl(1.5, 0, 0.09), s.GLAZE), s.paint(s.torus(1.5, 0.05), s.GOLD))
world.put(w, {name = "bowl", shape = bowl, at = {0, 1.6, 0}})
world.put(w, {name = "ball", shape = s.paint(s.sphere(0.2), s.SILVER), at = {0, 3, 0}, moves = true})
```

That is all of it: the picture, the collision, the weight, the bounce and the sound of it all come out of those lines. A ball of `SILVER` is not
painted silver. It is as heavy as silver, and rings like it.

## Run it

Linux and macOS:

```bash
./setup.sh
./build.sh run
```

Windows, with the C++ build tools of Visual Studio installed:

```powershell
.\setup.ps1
.\build.ps1 run
```

`setup` puts the compiler and the libraries into `.tools/` and touches nothing else. It needs a graphics card with Vulkan, or Metal on a Mac.

| | |
|---|---|
| Drag | take hold of something, and throw it |
| Right drag, wheel | look round, nearer and farther |
| Space | more balls, or more cargo |
| W A S D | sail the ship |
| Shift, R, M | slow, again, silent |
| F3, F5, F11, Esc | numbers, keep this session, full screen, quit |

`./build.sh run --scene=ocean` is a ship to steer and things to throw into the sea. Which of them float is written nowhere. Wood is lighter
than water, silver is not, and the ship stays upright because there is iron in her keel.

![A small ship on a big sea, with a barrel, a crate and a buoy](docs/ocean.jpg)

`--scene=brawl` is an island, some kids, and a buoy on a stick for each of them: see below.

`--scene=blank` is a floor and one thing: [src/game/blank.odin](src/game/blank.odin), 22 lines. **Copy it to begin a game.**

## A brawl with friends, in the browser

![Before and after: a flick of the mouse, a buoy on a stick, and swirls in his eyes](docs/brawl.jpg)

Kids on a small island knock each other into the sea. The cudgel hangs from the hand by a spring, and the mouse moves the hand: flip it, and the
buoy swings. Only past the middle of the picture does the mouse turn the view.

**[Play it now](https://prowess-brawl.philocypher.workers.dev/)**, with nothing to install. Or build the site, and serve it from your own machine:

```bash
./build.sh web                        # .\build.ps1 web on Windows. The whole site is bin/web, about 1.4 MB
node web/serve.mjs 8000               # http://127.0.0.1:8000
```

Whoever opens the page has a room, and is its host. **Copy invite link** is all it takes to bring up to seven friends; until they come there are
bots. It wants a browser with WebGPU. The first visit takes some seconds longer, since the browser compiles the shader.

There is no game server:

| | |
|---|---|
| To find each other | a few words over public [Nostr](https://nostr.com) relays, encrypted with the room's code. The relays can read neither the code nor what is said, but like any server they see the address of whoever connects to them. [web/net.js](web/net.js) |
| To play | WebRTC, encrypted from browser to browser. On the site above all of it goes over Cloudflare's relay, so players cannot see each other's IP addresses; Cloudflare can. If you serve it from your own machine, they talk straight to each other, and do learn them |
| What is true | the host's world. Guests say what they want to do, never where they are or whom they struck. Each runs the whole world himself, so his own cudgel does not lag, and is put right 40 times a second. [src/game/brawl_net.odin](src/game/brawl_net.odin) |

When the host goes, his guests play on against bots, each for himself, or start a room of their own. If he opens his link again, they are back
with him by themselves.

To put it up at Cloudflare: build the site, then `npx wrangler deploy`. The relay is a TURN server, and wants a key that you make there and hand to
the worker as a secret; how, is at the top of [worker/index.js](worker/index.js). Without one nobody can join, unless you take `RELAY_ONLY` out of
[wrangler.toml](wrangler.toml): then players connect directly, and see each other's addresses. No key is in this repository.
Cloudflare sets no limit to what its relay may cost, so the worker does: past 500 GB in 31 days it lets nobody new on to it.

## One shape, four answers

A shape is one tree of solids: spheres, boxes, capsules, cylinders, cones, rings and bowls; moved, turned, painted, joined, melted into each
other, cut. From that tree the engine writes the shader that draws it, makes the body that Box3D collides, weighs it, and fills it for the water
to push on. Nobody keeps them in step, because there is only one of them.

How far is that true? The picture and the game are the same formula. Box3D, though, knows no such formulas. It knows balls, capsules, convex
hulls and triangles. So balls and capsules are exact, and the rest is made as near as it can be, and then measured:

```
$ bin/prowess agree
ok    agree bowl   bowl          3150 mm across: body within 1.81 mm, 0.87 on average; picture within 0.0002 mm
ok    agree bowl   ball           296 mm across: body within 0.00 mm, 0.00 on average; picture within 0.0000 mm
ok    agree ocean  ship          3874 mm across: body within 33.84 mm, 4.94 on average; picture within 0.0002 mm
ok    agree ocean  water      what is seen stands within 0.001 mm of what carries
```

More than 1.2 percent of its size is a failure. And what is hollow has to stand still: that is Box3D's rule.

## Tests that play

A play is a text file that does what a player does. It has the same way in as the mouse, and no other.

```
scene bowl
wait 9s
aim near ball over 0.4s
hold grab
drag -0.1 0.75 over 0.6s
expect held.y > 1.8
look lifted
let grab
wait 2s
expect balls = 120
```

`./build.sh qa` plays all of them, twice, and says in one screenful what is so and what is not. It needs no window and no graphics card, so it
runs wherever an agent does. With `--pics` each play also becomes one sheet of pictures:

![Four moments of a play: about to grab, lifted, thrown, and after](docs/sheet.jpg)

`bin/prowess play - ` takes a play from the standard input, and `state` in it tells what is where: the way to ask a running game a question
without looking at it. In the window, F5 keeps the whole session in a small file, and `bin/prowess replay` plays it again to the last bit.

## Working on it

People start with [CONTRIBUTING.md](CONTRIBUTING.md), agents with [AGENTS.md](AGENTS.md). Both are one page.

What is not here yet: controllers, touch, another host when the first one goes, saving, menus, and moving things that are hollow. There is one
light, and everything is ray traced, which asks for a real graphics card at large sizes; the window lowers its resolution by itself to keep up.

## Licence

[MIT](LICENSE). What others have made is in [THIRD_PARTY.md](THIRD_PARTY.md); the sea is learned from
[Pirate Ocean](https://github.com/andrewtdiz/pirate-ocean) by Andrew DiZenzo.
