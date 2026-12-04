<#
.SYNOPSIS
Installs the Markdown Mode plugin into your Pragtical USERDIR.
#>
[CmdletBinding()]
param(
  [string]$UserDir
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path

if (-not $UserDir) {
  $portable = Join-Path $env:LOCALAPPDATA 'Programs\Pragtical\user'
  if (Test-Path -LiteralPath $portable) {
    $UserDir = $portable
  } else {
    $UserDir = Join-Path $env:USERPROFILE '.config\pragtical'
  }
}

$destPlugin = Join-Path $UserDir 'plugins\markdown_mode'
New-Item -ItemType Directory -Path $destPlugin -Force | Out-Null
Copy-Item -Path (Join-Path $RepoRoot 'plugins\markdown_mode\*') -Destination $destPlugin -Recurse -Force

Write-Host "Installed markdown_mode plugin to: $destPlugin"
Write-Host "Restart Pragtical to enable Markdown Mode."
