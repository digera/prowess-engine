#!/usr/bin/env bash
# ./build.sh             build bin/prowess
# ./build.sh run ...     build and play. What follows goes to the game: ./build.sh run --scene=blank
# ./build.sh web         build for browsers: bin/web is then the whole site. To try it: node web/serve.mjs 8000
# ./build.sh check       does it compile, for here and for browsers? Takes a few seconds
# ./build.sh test        the tests of each package, side by side
# ./build.sh qa          everything a machine can say about the game, in a screenful: tests, agree, every play. Before every push
# Before the first time: ./setup.sh.   DEBUG=1 builds without optimizing, with bounds and names for a debugger.
set -euo pipefail
cd "$(dirname "$0")"
odin=.tools/odin/odin
if [ ! -x $odin ]; then
	echo "run ./setup.sh first" >&2
	exit 1
fi
flags=(-collection:prowess=src/engine -vet -strict-style)
opt=(-o:speed)
[ -z "${DEBUG:-}" ] || opt=(-o:none -debug)
if [ -d .tools/sdl/lib ]; then opt+=("-extra-linker-flags:-L$PWD/.tools/sdl/lib -Wl,-rpath,$PWD/.tools/sdl/lib"); fi
# The table is how the browser calls back into the game. Memory: 64 MB to begin with, and it may grow to 1 GB
# Everybody can read what is in there, so it names files, and not the folders of whoever built it
web=(-target:js_wasm32 -source-code-locations:filename "-extra-linker-flags:--export-table --initial-memory=67108864 --max-memory=1073741824")
mkdir -p bin
build() { $odin build src/main "${flags[@]}" "${opt[@]}" -out:bin/prowess; }
web() {
	local f
	local -a fine=(-o:speed)
	[ -z "${DEBUG:-}" ] || fine=(-o:none -debug)
	rm -rf bin/web
	mkdir -p bin/web
	$odin build src/web "${web[@]}" "${flags[@]}" "${fine[@]}" -out:bin/web/prowess.wasm
	for f in web/*; do
		case $f in *.mjs | web/test) ;; *) cp -r "$f" bin/web/ ;; esac # those are for trying the site, and not a part of it
	done
	cp .tools/odin/core/sys/wasm/js/odin.js .tools/odin/vendor/wgpu/wgpu.js bin/web/
	echo "bin/web: $(du -sh bin/web | cut -f1)"
}
tests() {
	local p failed=0
	local -a jobs=() names=()
	for p in shape world play sound game; do
		$odin test $([ $p = game ] && echo src/game || echo src/engine/$p) "${flags[@]}" "${opt[@]}" -define:ODIN_TEST_LOG_LEVEL=warning -define:ODIN_TEST_FANCY=false -define:ODIN_TEST_THREADS=1 -out:bin/test_$p >bin/test_$p.log 2>&1 &
		jobs+=($!) names+=("$p")
	done
	for p in "${!jobs[@]}"; do
		if wait "${jobs[$p]}"; then
			echo "ok    test ${names[$p]}: $(grep -o 'Finished [0-9]* test[s]*' bin/test_${names[$p]}.log | tail -1)"
		else
			failed=1
			echo "FAIL  test ${names[$p]}"
			tail -25 bin/test_${names[$p]}.log
		fi
	done
	return $failed
}
case ${1:-build} in
build) build;;
run) shift; build; exec bin/prowess "$@";;
web) web;;
check)
	$odin check src/main "${flags[@]}"
	$odin check src/web -target:js_wasm32 "${flags[@]}";;
test) tests;;
qa)
	shift
	build
	# every play in a process of its own: side by side, and told in order
	jobs=() logs=() bad=0
	tests >bin/qa_tests.log 2>&1 & jobs+=($!) logs+=(bin/qa_tests.log)
	bin/prowess agree "$@" >bin/qa_agree.log 2>&1 & jobs+=($!) logs+=(bin/qa_agree.log)
	for p in plays/*.play; do
		n=$(basename "$p" .play)
		while [ "$(jobs -rp | wc -l)" -ge "$(getconf _NPROCESSORS_ONLN)" ]; do sleep 0.1; done
		bin/prowess qa "$n" "$@" >"bin/qa_$n.log" 2>&1 & jobs+=($!) logs+=("bin/qa_$n.log")
	done
	for i in "${!jobs[@]}"; do
		wait "${jobs[$i]}" || bad=1
		cat "${logs[$i]}"
	done
	[ $bad = 0 ] && echo "all good" || echo "NOT good: see FAIL above"
	exit $bad;;
*) sed -n '2,9s/^# //p' "$0"; exit 2;;
esac
