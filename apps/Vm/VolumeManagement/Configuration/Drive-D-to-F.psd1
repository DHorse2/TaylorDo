@{
    SchemaVersion = 1
    MachineName   = ''
    StoreRoot     = 'F:\Vm'
    PayloadRoot   = 'F:\'

    Sources = @(
        @{
            Name        = 'D'
            Path        = 'D:\'
            Destination = 'D'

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
        RetryCount  = 1
        WaitSeconds = 1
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
