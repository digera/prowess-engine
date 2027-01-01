# For agents, and for people who work with them

Read this first. It is short because it is true for all of the code; the rest is in the comments at the top of each file.

## The loop

    ./build.sh check                      compiles? 1 to 2 seconds
    ./build.sh qa                         everything: tests, agree, every play. Under a minute. Run it before you say that something works
    bin/prowess play - <<< 'scene bowl
    wait 2s
    state'                                ask the game anything, in milliseconds, without a window
    bin/prowess qa NAME --pics            a play as one sheet of pictures in shots/. Look at it
    bin/prowess shot --scene=X --at=240   one picture. --view=YAW,PITCH,FAR to look from elsewhere

    ./build.sh web                        the site, into bin/web. node web/serve.mjs 8000 serves it
    node web/test/browser.mjs             plays it in a real Chrome. `shot SCENE` takes a picture, and tells how long the shader compiled
    node web/test/browser.mjs state brawl what the scene says of itself there, as `state` does in a play. In the console: prowess.state()
    node web/test/brawl.mjs               two browsers find each other over the relays, and fight. --live=https://... --relayed does it on the site as it is in public, and fails if one side is told the address of the other

`bin/prowess help play` lists every word a play has. Several can take part in one play, each with a world of his own and a bad net between them. No browser, no waiting, the same every time:

    bin/prowess play - <<< 'scene brawl
    guest 100 40 10                       somebody joins: 100 ms away, up to 40 more, one letter in ten lost. The lines are his from here on
    until seat > 0 within 2s
    hold forth
    wait 1s
    expect differ noodle.x < 0.3          how far that is from what it is at the host. src/game/brawl_tell.odin lists what can be asked
    state                                 who is where, holds what, was struck by whom, and how the net is doing
    at host
    state'

There is no GPU needed: Mesa's lavapipe draws all of it on the processor.

**A change is done when a play shows it.** New behaviour gets a play in `plays/`. A bug gets a play that fails, and then the fix. If somebody
hands you a `.prowess` file, it is their session: `bin/prowess replay FILE --at=TICK` shows what they saw.

**Ask before you look, and look before you open a window.** From the cheapest to the dearest: a play with `state` and `expect` (milliseconds), a
picture (`shot`, `--pics`: a second), the page in a Chrome that nobody sees (`web/test`: half a minute), the real window. The last one belongs
to whoever sits at the machine: open none unasked, and never take his mouse.

**What you had to find out the hard way, the next one should be able to ask for.** A scene has three places for that: `world.probe` for a number,
`Scene.ask` for many of a kind, `Scene.tell` for the lines of `state`. A scene that several play names its package variables in `Scene.own`.

## Rules

1. **One shape, once.** `world.put` takes a `Shape` and makes of it what is seen, what is hit, what it weighs and how it floats. Never build a
   collider by hand beside a picture, or the other way round. `ghost = true` is for what nobody can touch.
2. **Everything is code.** No image, model or sound files. A look is a `Material` and a few lines of WGSL, a sound is `pitch` and `ring`.
3. **The game reads no device and no clock.** Only `w.input`, `w.tick` and `world.chance`. Else no play and no replay is the same twice, and
   `qa` says so.
4. **`tick` changes the world, `draw` does not.** `draw` runs once a picture, as often as the screen likes.
5. **Make shapes when a scene begins,** and put one of each into the world there: a shape the GPU has not seen compiles the shader anew, and
   that is a hitch. More things of a shape that is known cost nothing.
6. **What moves is made of convex parts**, joined. Box3D cannot throw about what is hollow. `cut`, `bowl` and other hollow shapes stand still.
7. **Say what a number is.** Metres, seconds, kilograms, radians; y is up. A constant has its unit in a comment.
8. Comments say why, not what. No names of AI models or tools in code.

## Where things are

| | |
|---|---|
| `src/game/` | the game. One file for each scene; the list is in `game.odin`. Work here |
| `plays/` | the tests that play it |
| `src/engine/shape/` | the tree of solids, materials, and what is worked out from them: WGSL, colliders, volume |
| `src/engine/world/` | things, Box3D, the hand that grabs, input, floating |
| `src/engine/sea/` | the waves |
| `src/engine/render/` | the ray tracer. `shaders/sky.wgsl` is most of how a game looks |
| `src/engine/sound/` | what is struck rings. How, is told at the top of `sound.odin`; `RING`, `HARD`, `LEAN` and `WET` are what is taste in it |
| `src/engine/play/` | the language of the plays |
| `src/engine/agree/` | measures whether picture, game and Box3D mean the same shape |
| `src/main/` | the window, the keys, the command line |
| `src/web/` | the same for a page. It is called by `web/main.js` |
| `web/` | the page, its sound, and how machines find each other: `net.js`. `worker/` and `wrangler.toml` put it at Cloudflare |

Imports go one way: `shape`, `sea` < `world` < `render`, `sound` < `play`, `agree` < `game` < `main`, `web`. The engine never imports the game.

## Many at once

Give each scene and each kind of thing a file of its own, and its own plays: then two agents seldom touch the same lines. The files that
everybody touches are `game.odin` (one line a scene) and `world.Act` with `keys` in `src/main/window.odin` (one line a key), and the same in `src/web/keys.odin`. Keep changes there
to that line. Engine changes go in a pull request without game changes.

## Traps

- A finer collider is not a better one. Box3D looks at no more than 256 triangles under one body and drops the rest: things fall through.
  `shape/thin.odin` sees to it. If the log says "complex mesh", look there.
- Box3D lets things rest about a millimetre apart. That is `world.LENGTH_UNIT`.
- Where parts of a moving thing overlap, Box3D counts their weight twice.
- `melt` flows in the picture, but what moves collides as the parts it is melted from. `agree` tells how much that is.
- More than one line of sight to a point is what makes edges smooth, and what costs. The window finds out by itself what the card can do; F3
  shows it.
- A sound is `--wav=FILE` of a play, and `loud` and `heard` in one. What fades away must not end in the smallest numbers there are, or the
  mixer takes thirty times as long: that is `TINY`.
- Two runs are the same bit for bit on one machine, but not on another kind of processor: a pile of balls lies differently on a Mac. So a play
  may not depend on how a pile happens to lie. `bin/prowess play FILE --seeds=24` tells.
- That goes for sessions as well: `replay` says when it did not come out as it was played.
- A person is one unseen body and many ghosts that `Scene.pose` puts in place, after Box3D has moved: `src/game/kid.odin`.
- In a browser on Windows every place in the shader that calls `shape_at`, or what calls it, is another copy of all shapes, and costs seconds of
  compiling. So `look` in `trace.wgsl` calls each query from one place only. Keep it so, and look at what `browser.mjs shot` says.
- Nobody may wait in `src/web`: the card answers later. A hidden page gets no pictures, but the host's world must go on: `web/beat.js`.
- What comes over the wire is somebody else's: never trust its length or its numbers. Whoever changes a letter raises `NET_VERSION`.
- No secrets, not even in an example: `wrangler secret put`, or `.dev.vars`, which git does not see.
