# .\build.ps1             build bin\prowess.exe
# .\build.ps1 run ...     build and play. What follows goes to the game: .\build.ps1 run --scene=ocean
# .\build.ps1 web         build for browsers: bin\web is then the whole site. To try it: node web\serve.mjs 8000
# .\build.ps1 check       does it compile, for here and for browsers?
# .\build.ps1 test        the tests of each package, side by side
# .\build.ps1 qa          everything a machine can say about the game, in a screenful. Before every push
# Before the first time: .\setup.ps1
param([string]$What = "build")
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$odin = ".tools\odin\odin.exe"
if (-not (Test-Path $odin)) { throw "run .\setup.ps1 first" }
$flags = @("-collection:prowess=src/engine", "-vet", "-strict-style")
# in @( ), or PowerShell hands on the letters of the one flag, each by itself
$opt = @(if ($env:DEBUG) { "-o:none"; "-debug" } else { "-o:speed" })
# The table is how the browser calls back into the game. Memory: 64 MB to begin with, and it may grow to 1 GB
# Everybody can read what is in there, so it names files, and not the folders of whoever built it
$web = @("-target:js_wasm32", "-source-code-locations:filename", "-extra-linker-flags:--export-table --initial-memory=67108864 --max-memory=1073741824")
New-Item -ItemType Directory -Force bin | Out-Null
# PowerShell makes 60,90 a list: hand it on as it was typed
$pass = @($args | ForEach-Object { $_ -join "," })
function Build {
	Copy-Item .tools\odin\vendor\sdl3\SDL3.dll bin -Force
	& $odin build src/main @flags @opt -out:bin/prowess.exe
	if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
function Web {
	if (Test-Path bin\web) { Remove-Item -Recurse -Force bin\web }
	New-Item -ItemType Directory -Force bin\web | Out-Null
	& $odin build src/web @web @flags @opt -out:bin/web/prowess.wasm
	if ($LASTEXITCODE) { exit $LASTEXITCODE }
	# *.mjs and web\test are for trying the site, and not a part of it
	Get-ChildItem web -Exclude *.mjs, test | Copy-Item -Destination bin\web -Recurse
	Copy-Item .tools\odin\core\sys\wasm\js\odin.js, .tools\odin\vendor\wgpu\wgpu.js bin\web
	"bin\web: {0:n1} MB" -f ((Get-ChildItem bin\web -Recurse -File | Measure-Object Length -Sum).Sum / 1MB)
}
# Starts something that writes into bin\NAME.log, and does not wait for it.
function Begin([string]$Name, [string]$Exe, [string[]]$With) {
	$quoted = @($With | ForEach-Object { if ($_ -match "\s") { "`"$_`"" } else { $_ } })
	$p = Start-Process $Exe -ArgumentList $quoted -NoNewWindow -PassThru -RedirectStandardOutput "bin\$Name.log" -RedirectStandardError "bin\$Name.err"
	$null = $p.Handle # else it forgets how it ended
	[pscustomobject]@{ Name = $Name; Process = $p }
}
function End($Job) { $Job.Process.WaitForExit(); $Job.Process.ExitCode }
function Said($Job) { Get-Content "bin\$($Job.Name).log", "bin\$($Job.Name).err" }
function BeginTests {
	foreach ($p in "shape", "world", "play", "sound", "game") {
		$from = if ($p -eq "game") { "src/game" } else { "src/engine/$p" }
		Begin "test_$p" $odin (@("test", $from) + $flags + $opt + @("-define:ODIN_TEST_LOG_LEVEL=warning", "-define:ODIN_TEST_FANCY=false", "-define:ODIN_TEST_THREADS=1", "-out:bin/test_$p.exe"))
	}
}
function EndTests($Jobs) {
	foreach ($j in $Jobs) {
		$p = $j.Name -replace "^test_"
		if (End $j) {
			$script:bad = 1
			Write-Host "FAIL  test $p"
			Said $j | Select-Object -Last 25 | Out-Host
		} else { Write-Host "ok    test ${p}: $(Said $j | Select-String 'Finished [0-9]* tests?' | Select-Object -Last 1 | ForEach-Object { $_.Matches[0].Value })" }
	}
}
$script:bad = 0
switch ($What) {
	"build" { Build }
	"run" { Build; & .\bin\prowess.exe @pass; exit $LASTEXITCODE }
	"web" { Web }
	"check" {
		& $odin check src/main @flags; $script:bad = $LASTEXITCODE
		& $odin check src/web -target:js_wasm32 @flags; if ($LASTEXITCODE) { $script:bad = $LASTEXITCODE }
		exit $script:bad
	}
	"test" { EndTests @(BeginTests); exit $script:bad }
	"qa" {
		Build
		$tests = @(BeginTests)
		# every play in a process of its own: side by side, and told in order. With names, only those
		$names = @($pass | Where-Object { $_ -notlike "--*" })
		$rest = @($pass | Where-Object { $_ -like "--*" })
		$jobs = @(if (-not $names) { Begin "qa_agree" .\bin\prowess.exe (@("agree") + $rest) })
		if (-not $names) { $names = @(Get-ChildItem plays\*.play | Sort-Object Name | ForEach-Object BaseName) }
		foreach ($n in $names) {
			while (@($tests + $jobs | Where-Object { -not $_.Process.HasExited }).Count -ge [Environment]::ProcessorCount) { Start-Sleep -Milliseconds 100 }
			$jobs += Begin "qa_$n" .\bin\prowess.exe (@("qa", $n) + $rest)
		}
		EndTests $tests
		foreach ($j in $jobs) {
			if (End $j) { $script:bad = 1 }
			Said $j | Out-Host
		}
		if ($script:bad) { Write-Host "NOT good: see FAIL above" } else { Write-Host "all good" }
		exit $script:bad
	}
	default { Get-Content $PSCommandPath -TotalCount 7; exit 2 }
}
