<#
.SYNOPSIS
Removes the Markdown Mode plugin from your Pragtical USERDIR.
#>
[CmdletBinding()]
param(
  [string]$UserDir
)

$ErrorActionPreference = 'Stop'

if (-not $UserDir) {
  $portable = Join-Path $env:LOCALAPPDATA 'Programs\Pragtical\user'
  if (Test-Path -LiteralPath $portable) {
    $UserDir = $portable
  } else {
    $UserDir = Join-Path $env:USERPROFILE '.config\pragtical'
  }
}

$destPlugin = Join-Path $UserDir 'plugins\markdown_mode'
if (Test-Path -LiteralPath $destPlugin) {
  Remove-Item -LiteralPath $destPlugin -Recurse -Force
  Write-Host "Removed $destPlugin"
} else {
  Write-Host "Not found: $destPlugin"
}

Write-Host "Restart Pragtical to finish uninstalling."
