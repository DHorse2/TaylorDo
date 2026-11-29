[CmdletBinding()]
param(
    [string] $InstallRoot = (Join-Path $env:LOCALAPPDATA 'TaylorDo\Vm\VolumeManagementCommands'),

    [string] $CommandDirectory = (Join-Path $env:LOCALAPPDATA 'TaylorDo\bin')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$sourceRoot = $PSScriptRoot
$requiredPaths = @(
    (Join-Path $sourceRoot 'Start-Backup.cmd'),
    (Join-Path $sourceRoot 'Start-Backup.ps1'),
    (Join-Path $sourceRoot 'Start-D-to-F-Backup.ps1'),
    (Join-Path $sourceRoot 'Start-D-to-G-Backup.ps1'),
    (Join-Path $sourceRoot 'Install-VolumeManagementCommands.ps1'),
    (Join-Path $sourceRoot 'vm-import.ps1'),
    (Join-Path $sourceRoot 'VolumeManagement.psd1'),
    (Join-Path $sourceRoot 'VolumeManagement.psm1'),
    (Join-Path $sourceRoot 'VolumeManagement')
)
foreach ($path in $requiredPaths) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required command component not found: $path"
    }
}

$null = New-Item -ItemType Directory -Path $InstallRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'Start-Backup.cmd') -Destination $InstallRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'Start-Backup.ps1') -Destination $InstallRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'Start-D-to-F-Backup.ps1') -Destination $InstallRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'Start-D-to-G-Backup.ps1') -Destination $InstallRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'Install-VolumeManagementCommands.ps1') -Destination $InstallRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'vm-import.ps1') -Destination $InstallRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'VolumeManagement.psd1') -Destination $InstallRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'VolumeManagement.psm1') -Destination $InstallRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'VolumeManagement') -Destination $InstallRoot -Recurse -Force

if ([string]::IsNullOrWhiteSpace($CommandDirectory)) {
    $CommandDirectory = Join-Path $env:LOCALAPPDATA 'TaylorDo\bin'
}

$null = New-Item -ItemType Directory -Path $CommandDirectory -Force
$shimPath = Join-Path $CommandDirectory 'Start-Backup.cmd'
$installedLauncherPath = Join-Path $InstallRoot 'Start-Backup.ps1'
$shimText = @"
@echo off
powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$installedLauncherPath" %*
exit /b %errorlevel%
"@
[IO.File]::WriteAllText($shimPath, $shimText, [Text.ASCIIEncoding]::new())

$importShimPath = Join-Path $CommandDirectory 'vm-import.ps1'
$installedImportPath = Join-Path $InstallRoot 'vm-import.ps1'
$installedImportLiteral = $installedImportPath -replace "'", "''"
$importShimText = @"
[CmdletBinding()]
param(
    [switch]`$Force,
    [switch]`$PassThru
)

Set-StrictMode -Version Latest
`$ErrorActionPreference = 'Stop'

`$importScriptPath = '$installedImportLiteral'
if (-not (Test-Path -LiteralPath `$importScriptPath -PathType Leaf)) {
    throw "Volume Management app importer was not found: `$importScriptPath"
}

& `$importScriptPath @PSBoundParameters
"@
[IO.File]::WriteAllText($importShimPath, $importShimText, [Text.UTF8Encoding]::new($false))

$userPathSet = $false
$pathEntries = @($env:Path -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
if (-not ($pathEntries | Where-Object { $_.TrimEnd('\') -ieq $CommandDirectory.TrimEnd('\') })) {
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $userEntries = @($userPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    [Environment]::SetEnvironmentVariable('Path', ((@($userEntries) + $CommandDirectory) -join ';'), 'User')
    $env:Path = "$CommandDirectory;$env:Path"
    $userPathSet = $true
}

[pscustomobject]@{
    Command          = 'Start-Backup'
    Shim             = $shimPath
    ImportCommand    = 'vm-import'
    ImportShim       = $importShimPath
    InstallRoot      = $InstallRoot
    CommandDirectory = $CommandDirectory
    UserPathSet      = $userPathSet
}
