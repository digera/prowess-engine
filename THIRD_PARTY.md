# What others have made

**Pirate Ocean**, Copyright (c) 2026 Andrew DiZenzo, <https://github.com/andrewtdiz/pirate-ocean>, MIT licence. No file of it is in here, but
the sea is learned from it: one table of waves that both the picture and what floats read, and most of the ways its water is painted. Its code
was read, and rewritten for lines of sight, in `src/engine/sea/sea.odin`, `src/engine/render/shaders/sea.wgsl` and `src/game/ocean.odin`.

> Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the
> "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish,
> distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the
> following conditions: The above copyright notice and this permission notice shall be included in all copies or substantial portions of the
> Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
> MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
> CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
> SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

The formulas for the distances to most solids are Inigo Quilez's, <https://iquilezles.org/articles/distfunctions/>.

The kid in `src/game/kid*` is modelled on the one in Yearning, another game from the same hands, and was drawn anew.

`web/test/net_bip340.csv` are the test vectors of [BIP 340](https://github.com/bitcoin/bips/tree/master/bip-0340), Copyright (c) Pieter Wuille,
Jonas Nick and Tim Ruffing, BSD-2-Clause. They check the signatures in `web/net/curve.js`, and are no part of the site.

Taken into the site as they are: `odin.js` and `wgpu.js`, from Odin (zlib).

Linked into the program, and fetched by `setup`: **Odin** (zlib), **Box3D** (MIT, Erin Catto), **wgpu-native** (MIT or Apache 2.0), **SDL3**
(zlib), **stb_image_write** (public domain or MIT). Whoever ships a game gives their notices along with it.
