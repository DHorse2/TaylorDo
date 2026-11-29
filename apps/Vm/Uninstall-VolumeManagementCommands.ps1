[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$InstallRoot = (Join-Path $env:LOCALAPPDATA 'TaylorDo\Vm\VolumeManagementCommands'),

    [string]$CommandDirectory = (Join-Path $env:LOCALAPPDATA 'TaylorDo\bin')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-SafeRemovalPath {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Name
    )

    $resolved = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    $root = [IO.Path]::GetPathRoot($resolved).TrimEnd('\')
    if ([string]::IsNullOrWhiteSpace($resolved) -or $resolved -ieq $root) {
        throw "Refusing to use unsafe $Name path '$Path'."
    }
    return $resolved
}

$resolvedInstallRoot = Resolve-SafeRemovalPath -Path $InstallRoot -Name 'install root'
$resolvedCommandDirectory = Resolve-SafeRemovalPath -Path $CommandDirectory -Name 'command directory'
$shimPath = Join-Path $resolvedCommandDirectory 'Start-Backup.cmd'
$importShimPath = Join-Path $resolvedCommandDirectory 'vm-import.ps1'
$removedShim = $false
$removedImportShim = $false
$removedInstallRoot = $false
$userPathChanged = $false

if (Test-Path -LiteralPath $shimPath -PathType Leaf) {
    $shimText = Get-Content -LiteralPath $shimPath -Raw
    $installedLauncherPath = Join-Path $resolvedInstallRoot 'Start-Backup.ps1'
    $ownedShim = $shimText -match [regex]::Escape($installedLauncherPath)
    if ($ownedShim -and $PSCmdlet.ShouldProcess($shimPath, 'Remove TaylorDo Vm Start-Backup command shim')) {
        Remove-Item -LiteralPath $shimPath -Force
        $removedShim = $true
    }
}

if (Test-Path -LiteralPath $importShimPath -PathType Leaf) {
    $importShimText = Get-Content -LiteralPath $importShimPath -Raw
    $installedImportPath = Join-Path $resolvedInstallRoot 'vm-import.ps1'
    $ownedImportShim = $importShimText -match [regex]::Escape($installedImportPath)
    if ($ownedImportShim -and
        $PSCmdlet.ShouldProcess($importShimPath, 'Remove TaylorDo Vm import command shim')) {
        Remove-Item -LiteralPath $importShimPath -Force
        $removedImportShim = $true
    }
}

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$userEntries = @(
    $userPath -split ';' |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
)
$retainedEntries = @(
    $userEntries |
        Where-Object {
            $_.TrimEnd('\') -ine $resolvedCommandDirectory
        }
)
if ($retainedEntries.Count -ne $userEntries.Count -and
    $PSCmdlet.ShouldProcess('User PATH', "Remove '$resolvedCommandDirectory'")) {
    [Environment]::SetEnvironmentVariable('Path', ($retainedEntries -join ';'), 'User')
    $userPathChanged = $true
}

if (Test-Path -LiteralPath $resolvedInstallRoot -PathType Container) {
    if ($PSCmdlet.ShouldProcess($resolvedInstallRoot, 'Remove installed VolumeManagement commands')) {
        Remove-Item -LiteralPath $resolvedInstallRoot -Recurse -Force
        $removedInstallRoot = $true
    }
}

if ((Test-Path -LiteralPath $resolvedCommandDirectory -PathType Container) -and
    -not (Get-ChildItem -LiteralPath $resolvedCommandDirectory -Force | Select-Object -First 1)) {
    if ($PSCmdlet.ShouldProcess($resolvedCommandDirectory, 'Remove empty command directory')) {
        Remove-Item -LiteralPath $resolvedCommandDirectory -Force
    }
}

[pscustomobject]@{
    InstallRoot        = $resolvedInstallRoot
    CommandDirectory   = $resolvedCommandDirectory
    RemovedShim        = $removedShim
    RemovedImportShim  = $removedImportShim
    RemovedInstallRoot = $removedInstallRoot
    UserPathChanged    = $userPathChanged
}
