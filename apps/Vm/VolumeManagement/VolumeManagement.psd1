@{
    RootModule        = 'VolumeManagement.psm1'
    ModuleVersion     = '0.1.1'
    GUID              = '55432d0f-7c80-45bb-8358-b34ab4fd095f'
    Author            = 'TaylorDo Project'
    CompanyName       = ''
    Copyright         = 'Provided as part of TaylorDo Vm.'
    Description       = 'TaylorDo Vm commands for Windows volume, backup, archive, verification, retention, restore, and command entry-point management.'
    PowerShellVersion = '5.1'

    FunctionsToExport = @(
        'Get-VmVolume',
        'Get-VmVolumeConfiguration',
        'Test-VmVolumeConfiguration',
        'Initialize-VmVolumeStore',
        'New-VmBackupRun',
        'New-VmArchivePoint',
        'Get-VmStorageRun',
        'Test-VmStorageRun',
        'Remove-VmExpiredStorageRun',
        'Remove-VmIncompleteRun',
        'New-VmRestorePlan',
        'Restore-VmStorageRun',
        'Get-VmStorageCapacity',
        'Export-VmMcpCapability',
        'Install-VolumeManagementCommands',
        'Start-Backup',
        'Start-DToFBackup',
        'Start-DToGBackup'
    )

    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()

    PrivateData = @{
        PSData = @{
            Tags       = @('TaylorDo', 'Vm', 'Volume Management', 'Backup', 'Archive', 'Volume', 'Storage', 'MCP')
            ProjectUri = ''
        }
    }
}
