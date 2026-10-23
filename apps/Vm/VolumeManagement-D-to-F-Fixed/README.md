# Fixed D-to-F Backup Setup

The script is included in the TaylorDo project at:

```text
D:\MdmTaylorDo\MdmDefrag\apps\Vm\VolumeManagement-D-to-F-Fixed\
```

Run from that directory:

```powershell
Unblock-File .\Start-D-to-F-Backup.ps1
.\Start-D-to-F-Backup.ps1
```

The script creates this configuration automatically:

```text
D:\MdmTaylorDo\MdmDefrag\apps\Vm\VolumeManagement\Configuration\Drive-D-to-F.psd1
```

It then:

1. Confirms D: and F: are available.
2. Unblocks the Volume Management module.
3. Imports the module.
4. Validates the generated configuration.
5. Initializes `F:\VolumeManagement`.
6. starts a Daily D-to-F backup.

To create another run class:

```powershell
.\Start-D-to-F-Backup.ps1 -RunType Weekly
```
