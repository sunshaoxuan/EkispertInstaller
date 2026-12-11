# Restore-ThirdParty.ps1 - downloads the SSH.NET DLLs used by windows\setup into windows\setup\ssh
$ErrorActionPreference = "Stop"
$target = Join-Path $PSScriptRoot "EkispertAutoUpgrade\windows\setup\ssh"
New-Item -ItemType Directory -Force -Path $target | Out-Null
$pkgs = @(
  @{ id = "SSH.NET";                                          ver = "2026.0.1" },
  @{ id = "BouncyCastle.Cryptography";                        ver = "2.7.0" },
  @{ id = "Microsoft.Extensions.DependencyInjection.Abstractions"; ver = "8.0.2" },
  @{ id = "Microsoft.Extensions.Logging.Abstractions";        ver = "8.0.3" }
)
$tmp = Join-Path $env:TEMP ("nuget-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
foreach ($p in $pkgs) {
  $id = $p.id.ToLower(); $zip = Join-Path $tmp "$id.zip"
  Invoke-WebRequest "https://api.nuget.org/v3-flatcontainer/$id/$($p.ver)/$id.$($p.ver).nupkg" -OutFile $zip
  $dir = Join-Path $tmp $id; Expand-Archive $zip $dir -Force
  $lib = foreach ($tfm in "net8.0","net6.0","netstandard2.1","netstandard2.0") {
    $c = Join-Path $dir "lib\$tfm"; if (Test-Path $c) { $c; break } }
  if (-not $lib) { throw "No usable lib folder in $($p.id) $($p.ver)" }
  Get-ChildItem $lib -Filter *.dll | Copy-Item -Destination $target -Force
  Write-Host "OK  $($p.id) $($p.ver)  ($([IO.Path]::GetFileName($lib)))"
}
Remove-Item $tmp -Recurse -Force
