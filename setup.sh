#!/usr/bin/env bash
# Everything the engine is built with, into .tools/ and nowhere else: Odin, wgpu-native, stb, and SDL3 if the system has none. Once is
# enough; run again, it does only what is missing. Linux and macOS. On Windows: .\setup.ps1
set -euo pipefail
cd "$(dirname "$0")"
ODIN=dev-2026-12 SDL=3.2.28 WGPU=v29.0.1.1
os=$(uname -s) arch=$(uname -m)
[ "$arch" = arm64 ] && arch=aarch64
case $os-$arch in
Linux-x86_64)   odin=odin-linux-amd64-$ODIN.tar.gz odin_sha=ba6a84b22abf05827792352b859a573ddca5c25c7fd1743ca9194609b11fec01
                wgpu=wgpu-linux-x86_64-release     wgpu_sha=95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a;;
Linux-aarch64)  odin=odin-linux-arm64-$ODIN.tar.gz odin_sha=5355be842234b095c9ba3389f41f269aa8f207046b0027de263fec18f106d935
                wgpu=wgpu-linux-aarch64-release    wgpu_sha=015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a;;
Darwin-aarch64) odin=odin-macos-arm64-$ODIN.tar.gz odin_sha=bb143e9cfcab34212fe431d40d8b728d75e6d1fd6491d7c0fa91cf97e07ec1fe
                wgpu=wgpu-macos-aarch64-release    wgpu_sha=a5797a37b1adf720bcd5dcffb291edbbd5b7b14be0a3874c28e6393a655a7a3e;;
*) echo "There is no ready-made Odin for $os on $arch." >&2; exit 1;;
esac
need() { command -v "$1" >/dev/null || { echo "$1 is missing. $2" >&2; exit 1; }; }
need curl "Install it and run this again."
need unzip "Install it and run this again."
need clang "Odin links with it. Debian, Ubuntu: sudo apt install clang   macOS: xcode-select --install"
mkdir -p .tools
tmp=$(mktemp -d .tools/tmp.XXXXXX)
trap 'rm -rf "$tmp"' EXIT

get() { # url sha256 file
	echo "fetching ${1##*/}"
	curl -fsSL --retry 3 -o "$3" "$1"
	local sum
	sum=$( (sha256sum "$3" 2>/dev/null || shasum -a 256 "$3") | cut -d' ' -f1)
	[ "$sum" = "$2" ] || { echo "What came from $1 is not what was expected: $sum" >&2; exit 1; }
}

if [ ! -x .tools/odin/odin ]; then
	get "https://github.com/odin-lang/Odin/releases/download/$ODIN/$odin" "$odin_sha" "$tmp/odin.tgz"
	mkdir "$tmp/odin"
	tar xzf "$tmp/odin.tgz" -C "$tmp/odin" --strip-components=1
	rm -rf .tools/odin
	mv "$tmp/odin" .tools/odin
fi
lib=.tools/odin/vendor/wgpu/lib/$wgpu
if [ ! -f "$lib/lib/libwgpu_native.a" ]; then
	get "https://github.com/gfx-rs/wgpu-native/releases/download/$WGPU/$wgpu.zip" "$wgpu_sha" "$tmp/wgpu.zip"
	unzip -q "$tmp/wgpu.zip" -d "$tmp/wgpu"
	rm -rf "$lib"
	mv "$tmp/wgpu" "$lib"
fi
if ! ls .tools/odin/vendor/stb/lib/stb_image_write.a .tools/odin/vendor/stb/lib/darwin/stb_image_write.a >/dev/null 2>&1; then
	echo "compiling stb"
	(cd .tools/odin/vendor/stb/src && sh ./build_stb.sh >/dev/null)
fi
# Odin comes with Box3D for these systems, except where it does not.
box=.tools/odin/vendor/box3d
case $os-$arch in Darwin-*) a=$box/lib/darwin/libbox3d.a;; *-aarch64) a=$box/lib/linux-arm64/libbox3d.a;; *) a=$box/lib/linux-amd64/libbox3d.a;; esac
if [ ! -f "$a" ]; then
	echo "compiling Box3D"
	mkdir -p "$tmp/box" "$(dirname "$a")"
	(cd "$tmp/box" && clang -c -O2 -std=c17 -fPIC -I"$OLDPWD/$box/src/include" "$OLDPWD/$box"/src/src/*.c)
	ar rcs "$a" "$tmp"/box/*.o
fi
if ! ls .tools/sdl/lib/libSDL3.* >/dev/null 2>&1 && ! echo 'int main(void){return 0;}' | clang -x c - -lSDL3 -o /dev/null 2>/dev/null; then
	need cmake "SDL3 is not on this system and has to be compiled. Or install it: brew install sdl3, dnf install SDL3-devel, pacman -S sdl3, apt install libsdl3-dev"
	get "https://github.com/libsdl-org/SDL/releases/download/release-$SDL/SDL3-$SDL.tar.gz" 1330671214d146f8aeb1ed399fc3e081873cdb38b5189d1f8bb6ab15bbc04211 "$tmp/sdl.tgz"
	tar xzf "$tmp/sdl.tgz" -C "$tmp"
	echo "compiling SDL3, which takes a few minutes"
	cmake -S "$tmp/SDL3-$SDL" -B "$tmp/sdl" -DCMAKE_BUILD_TYPE=Release -DSDL_TESTS=OFF -DSDL_TEST_LIBRARY=OFF -DSDL_EXAMPLES=OFF -DCMAKE_INSTALL_PREFIX="$PWD/.tools/sdl" -DCMAKE_INSTALL_LIBDIR=lib >"$tmp/log" 2>&1 &&
		cmake --build "$tmp/sdl" --target install --parallel >>"$tmp/log" 2>&1 || {
		tail -30 "$tmp/log" >&2
		echo "SDL3 did not compile. On Debian or Ubuntu it wants: sudo apt install libx11-dev libxext-dev libxcursor-dev libxi-dev libxrandr-dev libxss-dev libxtst-dev libxkbcommon-dev libwayland-dev libasound2-dev" >&2
		exit 1
	}
fi
echo "ready: ./build.sh run"
