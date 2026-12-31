# Everything the engine is built with, into .tools\ and nowhere else. Once is enough. Odin's download for Windows has all of the libraries
# in it: Box3D, wgpu-native, SDL3 and stb. What it does not have is Microsoft's linker: that comes with "Desktop development with C++" of
# the Visual Studio Build Tools.
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
Set-Location $PSScriptRoot
$version = "dev-2026-12"
$sha = "d2eb99e47200927217e45a7be8de807178bf635111ff43041795290fa2ddaea8"
if (-not (Test-Path .tools\odin\odin.exe)) {
	New-Item -ItemType Directory -Force .tools | Out-Null
	$zip = ".tools\odin.zip"
	Write-Host "fetching Odin $version"
	Invoke-WebRequest "https://github.com/odin-lang/Odin/releases/download/$version/odin-windows-amd64-$version.zip" -OutFile $zip
	$got = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
	if ($got -ne $sha) { Remove-Item $zip; throw "What came is not what was expected: $got" }
	Expand-Archive $zip .tools\new -Force
	$inside = Get-ChildItem .tools\new -Recurse -Filter odin.exe | Select-Object -First 1
	Move-Item $inside.Directory.FullName .tools\odin
	Remove-Item $zip
	if (Test-Path .tools\new) { Remove-Item .tools\new -Recurse }
}
Write-Host "ready: .\build.ps1 run"
