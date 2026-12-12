#requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$SourceDirectory)
$ErrorActionPreference = 'Stop'
$gradle = Get-Content -LiteralPath "$SourceDirectory/composeApp/build.gradle.kts" -Raw
$catalog = Get-Content -LiteralPath "$SourceDirectory/gradle/libs.versions.toml" -Raw
$quick = [regex]::Match($catalog, '(?m)^\s*quickjsKt\s*=\s*"([^"]+)"')
$metadata = Get-Content -LiteralPath "$PSScriptRoot/../../ports/windows-arm64/base.json" -Raw | ConvertFrom-Json
if (-not $quick.Success -or $quick.Groups[1].Value -ne $metadata.quickjsVersion) {
    throw "QuickJS version '$($quick.Groups[1].Value)' requires review. ARM64 JNI sources target $($metadata.quickjsVersion)."
}
$references = [regex]::Matches($gradle, 'libs/nuvio-engine-jvm-(\d+\.\d+\.\d+)\.jar')
if ($references.Count -ne 1) { throw 'Expected one versioned Nuvio Engine JVM JAR in composeApp/build.gradle.kts.' }
$version = $references[0].Groups[1].Value
$jar = Get-Item -LiteralPath "$SourceDirectory/composeApp/$($references[0].Value)"
$digest = (Get-FileHash -LiteralPath $jar.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
$commit = $metadata.engineCommits.$version
if (-not $commit) {
    # A new engine is eligible only when the desktop JAR matches the published asset.
    $api = 'https://api.github.com/repos/NuvioMedia/nuvio-engine'
    $options = @{ MaximumRetryCount = 2; RetryIntervalSec = 5; TimeoutSec = 45 }
    $release = Invoke-RestMethod "$api/releases/tags/v$version" @options
    $asset = @($release.assets | Where-Object { $_.name -ceq $jar.Name })
    if ($release.draft -or $release.prerelease -or $release.tag_name -cne "v$version" -or
        $asset.Count -ne 1 -or $asset[0].digest -ne "sha256:$digest") {
        throw "Engine $version must have a published nuvio-engine release with a matching JVM JAR checksum."
    }
    $ref = (Invoke-RestMethod "$api/git/ref/tags/v$version" @options).object
    if ($ref.type -eq 'tag' -and $ref.sha -match '^[0-9a-f]{40}$') {
        $ref = (Invoke-RestMethod "$api/git/tags/$($ref.sha)" @options).object
    }
    if ($ref.type -ne 'commit') { throw "Cannot resolve engine v$version to a commit." }
    $commit = $ref.sha
}
if ($commit -notmatch '^[0-9a-f]{40}$') { throw "Invalid engine revision for $version." }
[pscustomobject]@{ version = $version; commit = $commit; jarSha256 = $digest }
