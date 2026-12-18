#requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$SourceDirectory)
$ErrorActionPreference = 'Stop'
$desktop = Join-Path $SourceDirectory 'composeApp/src/desktopMain/kotlin/com/nuvio/app'
$mainPath = Join-Path $desktop 'Main.kt'
$runtimePath = Join-Path $desktop 'features/plugins/runtime/PluginRuntime.desktop.kt'
$main = [IO.File]::ReadAllText($mainPath)
$runtime = [IO.File]::ReadAllText($runtimePath)

# Locate the call itself. Icon, inset and window providers around it change between releases.
$entry = [regex]'(?m)^(?<indent>[ \t]*)(?<body>MiddleClickAutoscroll\s*\{\s*App\(\s*\)\s*\})[ \t]*(?=\r?$)'
if ($entry.Matches($main).Count -ne 1) {
    if ($env:GITHUB_OUTPUT) { 'conflict_path=composeApp/src/desktopMain/kotlin/com/nuvio/app/Main.kt' >> $env:GITHUB_OUTPUT }
    throw 'Expected exactly one desktop app entry point inside MiddleClickAutoscroll. Review Main.kt.'
}
$newline = if ($main.Contains("`r`n")) { "`r`n" } else { "`n" }
$main = $entry.Replace($main, {
    param($match)
    $indent = $match.Groups['indent'].Value
    $body = $match.Groups['body'].Value
    @(
        "${indent}DesktopScrollSettings {"
        "${indent}    DesktopWindowActivity(window, minimized = windowState.isMinimized) {"
        "${indent}        $body"
        "${indent}    }"
        "${indent}}"
    ) -join $newline
})

# Preserve the upstream dispatcher as the default on other platforms.
$binding = [regex]'(?m)^(?<prefix>[ \t]*internal\s+val\s+pluginDispatcher\s*(?::\s*CoroutineDispatcher\s*)?=\s*)(?<default>Dispatchers\.Default(?:\.limitedParallelism\(\s*1\s*\))?)(?=[ \t]*(?://[^\r\n]*)?\r?$)'
if ($binding.Matches($runtime).Count -ne 1) {
    if ($env:GITHUB_OUTPUT) { 'conflict_path=composeApp/src/desktopMain/kotlin/com/nuvio/app/features/plugins/runtime/PluginRuntime.desktop.kt' >> $env:GITHUB_OUTPUT }
    throw 'Unrecognized QuickJS dispatcher declaration. Review PluginRuntime.desktop.kt before releasing.'
}
$runtime = $binding.Replace($runtime, '${prefix}windowsArm64Dispatcher(${default})')
[IO.File]::WriteAllText($mainPath, $main)
[IO.File]::WriteAllText($runtimePath, $runtime)
