# Static regression tests for the TaylorDo NSIS install and uninstall ownership contract.

Describe 'TaylorDo MyDefrag installation ownership' {
    BeforeAll {
        $installerPath = Join-Path $PSScriptRoot 'TaylorDoSetupFull.nsi'
        $installer = Get-Content -LiteralPath $installerPath -Raw

        $installStart = $installer.IndexOf('Section "MyDefrag Section" MyDefrag')
        $installEnd = $installer.IndexOf('Section "Matt Taylor Libraries" TaylorDoLibraries')
        $uninstallStart = $installer.IndexOf('Section Uninstall')

        if ($installStart -lt 0 -or $installEnd -le $installStart -or $uninstallStart -lt 0) {
            throw 'Could not locate the MyDefrag install and uninstall sections.'
        }

        $installSection = $installer.Substring($installStart, $installEnd - $installStart)
        $uninstallSection = $installer.Substring($uninstallStart)
    }

    It 'creates an empty ownership marker only after a successful TaylorDo-directed install' {
        $requiredText = @(
            '!define MYDEFRAG_TAYLORDO_OWNER_MARKER ".taylordo-mydefrag-owner"',
            '${If} $0 == 0',
            'FileOpen $1 "$ProductAppInstallDir\${MYDEFRAG_TAYLORDO_OWNER_MARKER}" w',
            'FileClose $1',
            'MyDefrag install did not succeed; ownership was not recorded.'
        )

        foreach ($text in $requiredText) {
            if (-not $installer.Contains($text)) {
                throw "Installer is missing the ownership contract text: $text"
            }
        }

        $resultIndex = $installSection.IndexOf('DetailPrint "MyDefrag exit code: $0"')
        $successGuardIndex = $installSection.IndexOf('${If} $0 == 0', $resultIndex)
        $markerIndex = $installSection.IndexOf(
            'FileOpen $1 "$ProductAppInstallDir\${MYDEFRAG_TAYLORDO_OWNER_MARKER}" w',
            $successGuardIndex)
        $markerCloseIndex = $installSection.IndexOf('FileClose $1', $markerIndex)

        if ($resultIndex -lt 0 -or $successGuardIndex -le $resultIndex -or
            $markerIndex -le $successGuardIndex -or $markerCloseIndex -le $markerIndex) {
            throw 'The ownership marker is not guarded by the MyDefrag installer success result.'
        }
        if ($installSection.Substring($markerIndex, $markerCloseIndex - $markerIndex).Contains('FileWrite')) {
            throw 'The TaylorDo ownership marker must remain an empty file.'
        }
    }

    It 'does not run or delete MyDefrag when the ownership marker is absent' {
        $guard = 'IfFileExists "$0\${MYDEFRAG_TAYLORDO_OWNER_MARKER}" 0 unMyDefragPreserved'
        $guardIndex = $uninstallSection.IndexOf($guard)
        $taskkillIndex = $uninstallSection.IndexOf('taskkill /IM MyDefrag.exe /F')
        $uninstallerIndex = $uninstallSection.IndexOf('ExecWait', $taskkillIndex)
        $deleteIndex = $uninstallSection.IndexOf('RMDir /r "$0"')
        $preserveIndex = $uninstallSection.IndexOf('unMyDefragPreserved:')
        $endIndex = $uninstallSection.IndexOf('unMyDefragEnd:')

        if ($guardIndex -lt 0) {
            throw 'MyDefrag uninstall is not guarded by the TaylorDo ownership marker.'
        }
        if ($taskkillIndex -le $guardIndex -or $uninstallerIndex -le $guardIndex -or $deleteIndex -le $guardIndex) {
            throw 'A destructive MyDefrag action occurs before the ownership guard.'
        }
        if ($preserveIndex -le $deleteIndex -or $endIndex -le $preserveIndex) {
            throw 'The marker-absent branch does not bypass MyDefrag cleanup.'
        }
        if (-not $uninstallSection.Contains(
                'No TaylorDo ownership marker was found. Preserving the independently installed MyDefrag runtime.')) {
            throw 'The uninstaller does not report that an independently installed MyDefrag runtime is preserved.'
        }
    }
}
