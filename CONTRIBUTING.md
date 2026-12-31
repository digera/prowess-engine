# Joining in

1. `./setup.sh` once, then `./build.sh run`. On Windows `.\setup.ps1` and `.\build.ps1 run`.
2. Copy `src/game/blank.odin`, give the scene a name, and add it to the list in `src/game/game.odin`.
3. Point your agent at [AGENTS.md](AGENTS.md). Claude Code reads it by itself.
4. `./build.sh qa` before every push. If you added something, add a play that shows it.
5. Small pull requests, one thing each. Say what you tried, and put the sheet of pictures in if it can be seen.

Found a bug while playing? Press F5 and attach the `.prowess` file: it holds every input since the start, and plays it again.

Welcome: new solids, materials, skies, scenes, plays, and whatever makes the engine smaller. Not wanted: image, model and sound files, and
other languages or engines.
