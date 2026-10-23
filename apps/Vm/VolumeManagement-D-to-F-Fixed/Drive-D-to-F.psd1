@{
    SchemaVersion = 1
    MachineName   = ''
    StoreRoot     = 'F:\VolumeManagement'

    Sources = @(
        @{
            Name        = 'Development'
            Path        = 'D:\'
            Destination = 'Drive-D'

            ExcludeDirectories = @(
                'D:\$RECYCLE.BIN'
                'D:\System Volume Information'
            )

            ExcludeFiles = @(
                '*.tmp'
                '*.lock'
            )
        }
    )

    Copy = @{
        RetryCount  = 3
        WaitSeconds = 5
        ThreadCount = 1
    }

    Verification = @{
        HashAlgorithm = 'None'
    }

    Retention = @{
        Daily   = 14
        Weekly  = 8
        Monthly = 24
        Yearly  = 0
        Archive = 0
    }
}
