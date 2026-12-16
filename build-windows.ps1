param(
    [string]$Godot,
    [string]$Templates,
    [string]$OutputDir
)
& (Join-Path $PSScriptRoot 'build.ps1') -Target 'Windows Desktop' @PSBoundParameters
