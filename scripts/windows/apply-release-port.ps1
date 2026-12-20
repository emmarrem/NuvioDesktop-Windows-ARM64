#requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$SourceDirectory)
$ErrorActionPreference = 'Stop'
$supportRoot = (Resolve-Path "$PSScriptRoot/../..").Path
$source = (Resolve-Path -LiteralPath $SourceDirectory).Path
$metadata = Get-Content "$supportRoot/ports/windows-arm64/base.json" -Raw | ConvertFrom-Json
& git -C $source status --porcelain | ForEach-Object { throw 'Selected upstream source must be clean before applying the port.' }
& git -C $source fetch --depth 1 https://github.com/NuvioMedia/NuvioDesktop.git $metadata.baseCommit
if ($LASTEXITCODE) { throw 'Unable to fetch the port base for three-way application.' }
# Git for Windows may check out the patch itself as CRLF. Normalize its transport
# separately and let Git use the source checkout's own clean/smudge policy.
$patchPath = Join-Path ([IO.Path]::GetDirectoryName($source)) 'windows-arm64-normalized.patch'
$patch = [IO.File]::ReadAllText("$supportRoot/ports/windows-arm64/app.patch").Replace("`r`n", "`n")
[IO.File]::WriteAllText($patchPath, $patch, [Text.UTF8Encoding]::new($false))
& git -C $source apply --3way --index $patchPath
if ($LASTEXITCODE) { throw 'The selected release conflicts with this ARM64 port. Update ports/windows-arm64/app.patch for the new upstream source; no binary was built.' }
& "$PSScriptRoot/apply-desktop-hooks.ps1" -SourceDirectory $source
& git -C $source add -- composeApp/src/desktopMain/kotlin/com/nuvio/app/Main.kt composeApp/src/desktopMain/kotlin/com/nuvio/app/features/plugins/runtime/PluginRuntime.desktop.kt
if ($LASTEXITCODE) { throw 'Failed to stage desktop integration changes.' }
$reader = 'composeApp/src/desktopMain/kotlin/com/nuvio/app/features/audiosync/LibmpvSpotReader.kt'
if (Test-Path -LiteralPath (Join-Path $source $reader) -PathType Leaf) {
    & git -C $source add -- $reader
    if ($LASTEXITCODE) { throw 'Failed to stage audio sync changes.' }
}
Write-Output 'ARM64 port applied to the selected official source.'
