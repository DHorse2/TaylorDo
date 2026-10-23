# D-to-F Volume Management Backup

## Recommended project location

The project configuration is stored in:

```text
D:\MdmTaylorDo\MdmDefrag\apps\Vm\VolumeManagement\Configuration\
```

The resulting path should be:

```text
D:\MdmTaylorDo\MdmDefrag\apps\Vm\VolumeManagement\Configuration\Drive-D-to-F.psd1
```

## Automated setup and first backup

From the extracted download directory, run:

```powershell
Get-ChildItem . -Recurse -File | Unblock-File

.\Start-D-to-F-Backup.ps1
```

The setup script:

1. Unblocks the Volume Management library.
2. Copies the configuration into the recommended folder.
3. Imports the module.
4. Validates the configuration.
5. Initializes the backup store on F:.
6. Creates a Daily backup run for D:.

## Manual commands

```powershell
$root = 'D:\MdmTaylorDo\MdmDefrag\apps\Vm'
$module = Join-Path $root 'VolumeManagement\VolumeManagement.psd1'
$config = Join-Path $root 'VolumeManagement\Configuration\Drive-D-to-F.psd1'

Get-ChildItem (Split-Path -Parent $module) -Recurse -File | Unblock-File
Import-Module $module -Force

Test-VmVolumeConfiguration -Path $config -PassThru
Initialize-VmVolumeStore -ConfigurationPath $config
New-VmBackupRun -ConfigurationPath $config -RunType Daily
```

## Backup destination

The run will be created under:

```text
F:\VolumeManagement\<COMPUTERNAME>\Daily\<year>\<year-month>\<date>\Data\Drive-D
```

This is a dated Volume Management backup run, not a root-level mirror of F:.
