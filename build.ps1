param(
    [Parameter(Mandatory)][ValidateSet('Windows Desktop', 'Web', 'Linux')][string]$Target,
    [string]$Godot = $env:GODOT,
    [string]$Templates = $env:GODOT_TEMPLATES,
    [string]$OutputDir = (Join-Path $PSScriptRoot 'build')
)
$ErrorActionPreference = 'Stop'
if (-not $Godot) {
    $editor = Get-Command -Name godot, godot4 -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $editor) {
        throw 'Godot was not found. Add godot or godot4 to PATH, set GODOT, or pass -Godot with the editor executable.'
    }
    $Godot = $editor.Source
}
$targets = @{
    'Windows Desktop' = @('Meshembly.exe', 'windows_release_x86_64.exe')
    'Web' = @('web/index.html', 'web_nothreads_release.zip')
    'Linux' = @('linux/Meshembly.x86_64', 'linux_release.x86_64')
}
$destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Join-Path $OutputDir $targets[$Target][0]))
$folder = Split-Path -Parent $destination
[IO.Directory]::CreateDirectory($folder) | Out-Null
[IO.File]::WriteAllText((Join-Path $folder '.gdignore'), '')
$presets = Join-Path $PSScriptRoot 'export_presets.cfg'
$original = [IO.File]::ReadAllText($presets)
$local = $original
# A local template directory is optional. Never commit machine-specific paths.
if ($Templates) {
    $template = Join-Path $Templates $targets[$Target][1]
    $path = (Resolve-Path -LiteralPath $template).Path.Replace('\','/')
    $start = $original.IndexOf('name="' + $Target + '"')
    if ($start -lt 0) { throw "Missing preset for $Target" }
    $slot = $original.IndexOf('custom_template/release=""', $start)
    if ($slot -lt 0) { throw "Missing release template slot for $Target" }
    $local = $original.Insert($slot + 'custom_template/release="'.Length, $path)
}
try {
    if ($local -ne $original) { [IO.File]::WriteAllText($presets, $local) }
    & $Godot --headless --path $PSScriptRoot --export-release $Target $destination
    if ($LASTEXITCODE -ne 0) { throw "Godot export failed ($LASTEXITCODE)" }
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'art/RAR-NOTICE.md') -Destination $folder
} finally {
    if ($local -ne $original) { [IO.File]::WriteAllText($presets, $original) }
}
