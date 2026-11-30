[CmdletBinding()]
param(
    [string] $InstallRoot = (Join-Path $env:LOCALAPPDATA 'TaylorDo\Vm\VolumeManagementCommands'),

    [string] $CommandDirectory = (Join-Path $env:LOCALAPPDATA 'TaylorDo\bin')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$sourceRoot = Join-Path $PSScriptRoot 'VolumeManagement'
if (-not (Test-Path -LiteralPath (Join-Path $sourceRoot 'VolumeManagement.psd1') -PathType Leaf)) {
    $sourceRoot = $PSScriptRoot
}
$sourceItem = Get-Item -LiteralPath $sourceRoot -Force
if ($sourceItem.LinkType -eq 'Junction') {
    $sourceRoot = [IO.Path]::GetFullPath([string]@($sourceItem.Target)[0])
}
$launchers = @(
    'Start-Backup.cmd',
    'Start-Backup.ps1',
    'Start-D-to-F-Backup.ps1',
    'Start-D-to-G-Backup.ps1',
    'Install-VolumeManagementCommands.ps1',
    'vm-import.ps1'
)
foreach ($name in ($launchers + 'VolumeManagement.psd1' + 'VolumeManagement.psm1')) {
    $path = Join-Path $sourceRoot $name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required command component not found: $path"
    }
}
foreach ($name in @('Public', 'Private', 'Configuration')) {
    $path = Join-Path $sourceRoot $name
    if (-not (Test-Path -LiteralPath $path -PathType Container)) {
        throw "Required module directory not found: $path"
    }
}

$InstallRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InstallRoot)
$installedModuleRoot = Join-Path $InstallRoot 'VolumeManagement'
if ($sourceRoot -ieq $InstallRoot -or $sourceRoot -ieq $installedModuleRoot -or
    $InstallRoot.StartsWith($sourceRoot.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw "InstallRoot '$InstallRoot' overlaps the source module '$sourceRoot'. Run the installer from the source checkout to update it."
}
foreach ($path in @($InstallRoot, $installedModuleRoot)) {
    $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    if ($item -and (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw "Installation directory '$path' is occupied by a file or link. Choose a different install root."
    }
}

# Retire only the known 0.1.0 outer wrapper when updating a copied installation.
# The hashes normalize line endings and final whitespace.
$legacyHashes = @{
    'VolumeManagement.psd1' = '85A6E67CC7D08959C7BF945C87AF7BFDAB6F81A892C356BD964DBA2CEE38F4FC'
    'VolumeManagement.psm1' = '564A65D8B6218581492F638233E5FDFD4745D7C1E9E2EDC246BE218CDDCC01C3'
}
$legacyPaths = @(
    foreach ($name in $legacyHashes.Keys) {
        $path = Join-Path $InstallRoot $name
        $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        if (-not $item) { continue }
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Unexpected item at former module path '$path'. Choose a different install root."
        }
        $legacyText = [IO.File]::ReadAllText($path).Replace("`r`n", "`n").TrimEnd()
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($legacyText))).Replace('-', '')
        }
        finally {
            $sha.Dispose()
        }
        if ($hash -ne $legacyHashes[$name]) {
            throw "Unrecognized file at former module path '$path'. Choose a different install root."
        }
        $path
    }
)

$null = New-Item -ItemType Directory -Path $installedModuleRoot -Force
Get-ChildItem -LiteralPath $sourceRoot | Copy-Item -Destination $installedModuleRoot -Recurse -Force
foreach ($name in $launchers) {
    Copy-Item -LiteralPath (Join-Path $sourceRoot $name) -Destination $InstallRoot -Force
}
foreach ($path in $legacyPaths) {
    Remove-Item -LiteralPath $path -Force
}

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
