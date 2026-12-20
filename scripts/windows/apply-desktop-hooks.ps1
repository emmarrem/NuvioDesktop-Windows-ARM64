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

# Recent releases create a separate mpv instance for audio sync. Use the same
# script policy there before initialization, including all built-in clients.
$readerPath = Join-Path $desktop 'features/audiosync/LibmpvSpotReader.kt'
if (Test-Path -LiteralPath $readerPath -PathType Leaf) {
    $reader = [IO.File]::ReadAllText($readerPath)
    $header = [IO.File]::ReadAllText((Join-Path $SourceDirectory 'composeApp/src/desktopMain/native/windows/arm64_mpv_options.h'))
    $options = [regex]::Matches($header, '"[a-z-]+"').Value -join ', '
    $init = [regex]'(?m)^(?<indent>[ \t]*)(?=if\s*\(library\.mpv_initialize\(handle\))'
    if (-not $options -or $init.Matches($reader).Count -ne 1) {
        throw 'Check the ARM64 player options and LibmpvSpotReader initialization before releasing.'
    }
    $eol = if ($reader.Contains("`r`n")) { "`r`n" } else { "`n" }
    $reader = $init.Replace($reader, {
        param($match)
        $indent = $match.Groups['indent'].Value
        @(
            'if (DesktopHostOs.current == DesktopHostOs.WINDOWS && System.getProperty("os.arch").lowercase() in setOf("aarch64", "arm64")) {'
            "    for (option in listOf($options)) {"
            '        if (library.mpv_set_option_string(handle, option, "no") < 0) return Spot(0, "audio decoder unavailable")'
            '    }'
            '}'
            ''
        ) | ForEach-Object { "$indent$_" } | Join-String -Separator $eol
    })
    [IO.File]::WriteAllText($readerPath, $reader)
}
