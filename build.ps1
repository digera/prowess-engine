# .\build.ps1             build bin\prowess.exe
# .\build.ps1 run ...     build and play. What follows goes to the game: .\build.ps1 run --scene=ocean
# .\build.ps1 check       does it compile?
# .\build.ps1 test        the tests of each package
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
New-Item -ItemType Directory -Force bin | Out-Null
Copy-Item .tools\odin\vendor\sdl3\SDL3.dll bin -Force
# PowerShell makes 60,90 a list: hand it on as it was typed
$pass = @($args | ForEach-Object { $_ -join "," })
function Build { & $odin build src/main @flags @opt -out:bin/prowess.exe; if ($LASTEXITCODE) { exit $LASTEXITCODE } }
function Tests {
	$script:bad = 0
	foreach ($p in "shape", "world", "play", "sound", "game") {
		$from = if ($p -eq "game") { "src/game" } else { "src/engine/$p" }
		& $odin test $from @flags @opt "-define:ODIN_TEST_LOG_LEVEL=warning" "-define:ODIN_TEST_FANCY=false" "-define:ODIN_TEST_THREADS=1" "-out:bin/test_$p.exe" | Out-Host
		if ($LASTEXITCODE) { $script:bad = 1; Write-Host "FAIL  test $p" } else { Write-Host "ok    test $p" }
	}
}
switch ($What) {
	"build" { Build }
	"run" { Build; & .\bin\prowess.exe @pass; exit $LASTEXITCODE }
	"check" { & $odin check src/main @flags; exit $LASTEXITCODE }
	"test" { Tests; exit $script:bad }
	"qa" { Build; Tests; & .\bin\prowess.exe qa @pass; if ($LASTEXITCODE) { $script:bad = 1 }; exit $script:bad }
	default { Get-Content $PSCommandPath -TotalCount 6; exit 2 }
}
