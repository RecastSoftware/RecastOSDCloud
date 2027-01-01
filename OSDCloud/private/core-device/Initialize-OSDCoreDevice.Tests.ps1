BeforeAll {
    $tokens = $null
    $parseErrors = $null
    $initializerAst = [System.Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $PSScriptRoot 'Initialize-OSDCoreDevice.ps1'), [ref]$tokens, [ref]$parseErrors
    )
    if ($parseErrors.Count -gt 0) {
        throw ($parseErrors -join "`n")
    }
    $snapshotAssignment = $initializerAst.Find({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $node.Left.Extent.Text -eq '$global:OSDCoreDevice' -and
        $node.Right.Extent.Text -like '[[]ordered]*'
    }, $true)
    $snapshotMap = $snapshotAssignment.Find({
        param($node)
        $node -is [System.Management.Automation.Language.HashtableAst]
    }, $true)
    # Evaluate only the actual snapshot mappings, not the initializer's hardware
    # queries, clock synchronization, disk discovery, or diagnostic writes.
    $inventoryKeys = @('DiskDrives', 'NetworkAdapters', 'Processors', 'PhysicalMemory', 'NativeOSArchitecture', 'TotalPhysicalMemory')
    $inventoryMappings = @($snapshotMap.KeyValuePairs | Where-Object {
        $_.Item1.Value -in $inventoryKeys
    })
    $mappingScript = [scriptblock]::Create(
        "[ordered]@{`n" + (($inventoryMappings | ForEach-Object {
            $_.Item1.Extent.Text + ' = ' + $_.Item2.Extent.Text
        }) -join "`n") + "`n}"
    )
    $initializerFunction = $initializerAst.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
    }, $true)
    $statements = $initializerFunction.Body.EndBlock.Statements
    $initializerText = $initializerFunction.Extent.Text
    $diskStart = $initializerText.IndexOf('    # Disk Information')
    $diskEnd = $initializerText.IndexOf('    #   OSDCloudEnv', $diskStart)
    if ($diskStart -lt 0 -or $diskEnd -lt 0) {
        throw 'Unable to locate the device disk inventory block.'
    }
    $diskCollection = [scriptblock]::Create($initializerText.Substring($diskStart, $diskEnd - $diskStart))
    for ($i = 0; $i -lt $statements.Count; $i++) {
        if ($statements[$i] -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $statements[$i].Left.Extent.Text -eq '$classWin32PhysicalMemory') {
            $physicalMemoryCollection = [scriptblock]::Create(
                ($statements[$i..($i + 2)] | ForEach-Object { $_.Extent.Text }) -join "`n"
            )
            break
        }
    }
}

Describe 'Initialize-OSDCoreDevice startup disk discovery' {
    BeforeEach {
        $IsVM = $false
        $ComputerManufacturer = 'Contoso'
        $ComputerModel = 'Computer'
        $classWin32DiskDrive = @(
            [pscustomobject]@{
                Index = 0; DeviceID = '\\.\PHYSICALDRIVE0'; Model = 'Internal SSD'
                InterfaceType = 'SCSI'; PNPDeviceID = 'SCSI\DISK&VEN_NVME\0'; Size = 100GB
            }
        )
        Mock Get-Disk {}
        Mock Get-Partition {}
        Mock Write-Warning {}
    }

    It 'exposes a Win32-only disk and warns about the mismatch and uncertain eligibility' {
        . $diskCollection
        $LocalDisk.Count | Should -Be 1
        $LocalDisk[0].Number | Should -Be 0
        $LocalDisk[0].DiskNumber | Should -Be 0
        $LocalDisk[0].FriendlyName | Should -Be 'Internal SSD'
        $LocalDisk[0].Size | Should -Be 100GB
        $LocalDisk[0].PSObject.Properties.Name | Should -Not -Contain 'IsOffline'
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*disk 0*Get-Disk did not*' }
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*disk 0*eligibility cannot be verified*' }
    }

    It 'excludes an empty disk with size <Size>' -TestCases @(
        @{ Size = $null }
        @{ Size = 0 }
    ) {
        param ($Size)
        $classWin32DiskDrive[0].Size = $Size
        . $diskCollection
        $LocalDisk.Count | Should -Be 0
        $DiskExclusion[0].Reason | Should -Be 'Disk is empty.'
    }

    It 'preserves matched eligible Storage disk properties without discrepancy warnings' {
        $script:providerDisk = [pscustomobject]@{
            Number = 0; DiskNumber = 0; FriendlyName = 'Storage SSD'; Size = 100GB
            IsOffline = $false; OperationalStatus = 'Online'; BusType = 'NVMe'
        }
        Mock Get-Disk { $script:providerDisk }
        . $diskCollection
        $LocalDisk[0].FriendlyName | Should -Be 'Storage SSD'
        $LocalDisk[0].BusType | Should -Be 'NVMe'
        $LocalDisk[0].IsOffline | Should -BeFalse
        Should -Invoke Write-Warning -Times 0 -Exactly
    }

    It 'retains numeric ordering and excludes known USB, virtual, and offline disks' {
        $classWin32DiskDrive += @(
            [pscustomobject]@{ Index = 5; DeviceID = '\\.\PHYSICALDRIVE5'; Model = 'Later SSD'; InterfaceType = 'SCSI'; PNPDeviceID = 'SCSI\DISK\5'; Size = 100GB }
            [pscustomobject]@{ Index = '10'; DeviceID = '\\.\PHYSICALDRIVE10'; Model = 'Last SSD'; InterfaceType = 'SCSI'; PNPDeviceID = 'SCSI\DISK\10'; Size = 100GB }
            [pscustomobject]@{ Index = 1; DeviceID = '\\.\PHYSICALDRIVE1'; Model = 'USB stick'; InterfaceType = 'USB'; PNPDeviceID = 'USBSTOR\DISK\1'; Size = 64GB }
            [pscustomobject]@{ Index = 2; DeviceID = '\\.\PHYSICALDRIVE2'; Model = 'Virtual Disk'; InterfaceType = 'SCSI'; PNPDeviceID = 'ROOT\VIRTUAL\2'; Size = 100GB }
            [pscustomobject]@{ Index = 3; DeviceID = '\\.\PHYSICALDRIVE3'; Model = 'Offline SSD'; InterfaceType = 'SCSI'; PNPDeviceID = 'SCSI\DISK\3'; Size = 100GB }
        )
        Mock Get-Disk {
            [pscustomobject]@{ Number = 3; DiskNumber = 3; IsOffline = $true; OperationalStatus = 'Offline'; BusType = 'NVMe' }
        }
        . $diskCollection
        @($LocalDisk | ForEach-Object Number) | Should -Be @(0, 5, 10)
        @($USBDisk | ForEach-Object Number) | Should -Be @(1)
        Should -Invoke Write-Warning -Times 0 -Exactly -ParameterFilter { $Message -like '*disk 3*Get-Disk did not*' }
    }

    It 'includes a Hyper-V guest disk for initialization without admitting other virtual disks' {
        $IsVM = $true
        $ComputerManufacturer = 'Microsoft Corporation'
        $ComputerModel = 'Virtual Machine'
        $classWin32DiskDrive[0].Model = 'Msft Virtual Disk'
        $classWin32DiskDrive[0].PNPDeviceID = 'SCSI\DISK&VEN_MSFT&PROD_VIRTUAL_DISK\0'
        Mock Get-Disk {
            [pscustomobject]@{ Number = 0; DiskNumber = 0; FriendlyName = 'Msft Virtual Disk'; Size = 100GB
                IsOffline = $false; OperationalStatus = 'Online'; BusType = 'Virtual' }
        }
        . $diskCollection
        $LocalDisk.Count | Should -Be 1
        $LocalDisk[0].Number | Should -Be 0
    }

    It 'excludes virtual disk candidates from initialization for <Scenario>' -TestCases @(
        @{ Scenario = 'physical host'; VM = $false; Manufacturer = 'Microsoft Corporation'; Model = 'Virtual Machine'; Pnp = 'SCSI\DISK&VEN_MSFT&PROD_VIRTUAL_DISK\0'; Bus = 'Virtual' }
        @{ Scenario = 'other VM'; VM = $true; Manufacturer = 'VMware'; Model = 'Virtual Machine'; Pnp = 'SCSI\DISK&VEN_MSFT&PROD_VIRTUAL_DISK\0'; Bus = 'Virtual' }
        @{ Scenario = 'mounted VHD'; VM = $true; Manufacturer = 'Microsoft Corporation'; Model = 'Virtual Machine'; Pnp = 'ROOT\VHD\0'; Bus = 'Virtual' }
        @{ Scenario = 'file-backed virtual disk'; VM = $true; Manufacturer = 'Microsoft Corporation'; Model = 'Virtual Machine'; Pnp = 'SCSI\DISK&VEN_MSFT&PROD_VIRTUAL_DISK\0'; Bus = 'File Backed Virtual' }
    ) {
        param ($VM, $Manufacturer, $Model, $Pnp, $Bus)
        $IsVM = $VM
        $ComputerManufacturer = $Manufacturer
        $ComputerModel = $Model
        $classWin32DiskDrive[0].Model = 'Virtual Disk'
        $classWin32DiskDrive[0].PNPDeviceID = $Pnp
        $script:testBus = $Bus
        Mock Get-Disk {
            [pscustomobject]@{ Number = 0; DiskNumber = 0; IsOffline = $false; OperationalStatus = 'Online'; BusType = $script:testBus }
        }
        . $diskCollection
        $LocalDisk.Count | Should -Be 0
    }

    It 'rejects malformed, inconsistent, and duplicate disk identities' {
        $classWin32DiskDrive += @(
            [pscustomobject]@{ Index = 0; DeviceID = '\\.\PHYSICALDRIVE0'; Model = 'Duplicate' }
            [pscustomobject]@{ Index = 1; DeviceID = '\\.\PHYSICALDRIVE2'; Model = 'Inconsistent' }
            [pscustomobject]@{ Index = $null; DeviceID = '\\.\PHYSICALDRIVE0'; Model = 'Missing index' }
            [pscustomobject]@{ Index = 3; DeviceID = 'not a physical drive'; Model = 'Invalid path' }
        )
        . $diskCollection
        $LocalDisk.Count | Should -Be 0
        Should -Invoke Write-Warning -Times 3 -Exactly -ParameterFilter { $Message -like '*invalid or inconsistent disk identity*' }
        Should -Invoke Write-Warning -Times 2 -Exactly -ParameterFilter { $Message -like '*duplicate Win32_DiskDrive identity*' }
    }

    It 'distinguishes a failed Storage query from a successful empty result' {
        Mock Get-Disk { throw 'Storage provider failed' }
        . $diskCollection
        $LocalDisk.Count | Should -Be 1
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Unable to query Get-Disk*Storage provider failed*' }
        Should -Invoke Write-Warning -Times 0 -Exactly -ParameterFilter { $Message -like '*Get-Disk did not*' }
    }

    It 'rejects inconsistent Storage provider disk numbers' {
        Mock Get-Disk {
            [pscustomobject]@{ Number = 0; DiskNumber = 1; IsOffline = $false; OperationalStatus = 'Online'; BusType = 'NVMe' }
        }
        . $diskCollection
        $LocalDisk.Count | Should -Be 0
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*inconsistent disk numbers*' }
    }

    It 'continues with the disk when partition discovery fails' {
        Mock Get-Partition { throw 'Partition provider failed' }
        . $diskCollection
        $LocalDisk.Count | Should -Be 1
        @($LocalPartition).Count | Should -Be 0
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Unable to query Get-Partition*Partition provider failed*' }
    }

    It 'reports volume failures without discarding disk candidates' {
        Mock Get-Partition { [pscustomobject]@{ DiskNumber = 0; PartitionNumber = 1; AccessPaths = @('C:\') } }
        Mock Get-Volume { throw 'Volume provider failed' }
        . $diskCollection
        $LocalDisk.Count | Should -Be 1
        $LocalVolume | Should -BeNullOrEmpty
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Unable to query local volumes*Volume provider failed*' }
    }
}

Describe 'Initialize-OSDCoreDevice physical memory collection' {
    BeforeEach {
        $LogsPath = $TestDrive
        Mock Out-File {}
    }

    It 'queries modules once and exports the complete diagnostic inventory' {
        Mock Get-CimInstance {
            [pscustomobject]@{ DeviceLocator = 'DIMM1'; Speed = 5600; ConfiguredClockSpeed = 4800 }
            [pscustomobject]@{ DeviceLocator = 'DIMM2'; Speed = 5600; ConfiguredClockSpeed = 4800 }
        }
        . $physicalMemoryCollection
        $classWin32PhysicalMemory.Count | Should -Be 2
        $classWin32PhysicalMemory[0].DeviceLocator | Should -Be 'DIMM1'
        Should -Invoke Get-CimInstance -Times 1 -Exactly -ParameterFilter {
            $ClassName -eq 'Win32_PhysicalMemory' -and $ErrorAction -eq 'Stop'
        }
        Should -Invoke Out-File -Times 2 -Exactly -ParameterFilter {
            $FilePath -eq (Join-Path $LogsPath 'Win32_PhysicalMemory.txt')
        }
    }

    It 'warns and leaves an empty inventory if module collection fails' {
        Mock Get-CimInstance { throw 'Memory provider unavailable.' }
        Mock Write-Warning {}
        . $physicalMemoryCollection
        $classWin32PhysicalMemory.Count | Should -Be 0
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*Unable to query Win32_PhysicalMemory:*Memory provider unavailable*'
        }
    }
}

Describe 'Initialize-OSDCoreDevice display inventory mappings' {
    BeforeEach {
        $classWin32NetworkAdapterConfiguration = @()
        $classWin32PhysicalMemory = @()
    }

    It 'matches IPv4 addresses by adapter index and excludes IPv6 and unassigned addresses' {
        $classWin32NetworkAdapter = @(
            [pscustomobject]@{ Name = 'Ethernet'; Index = 1 }
            [pscustomobject]@{ Name = 'Wi-Fi'; Index = 2 }
            [pscustomobject]@{ Name = 'Disconnected'; Index = 3 }
            [pscustomobject]@{ Name = 'IPv6 only'; Index = 4 }
        )
        $classWin32NetworkAdapterConfiguration = @(
            [pscustomobject]@{ Index = 2; IPAddress = @('192.168.1.20') }
            [pscustomobject]@{ Index = 1; IPAddress = @('fe80::1', '10.0.0.10', '10.0.0.11') }
            [pscustomobject]@{ Index = 4; IPAddress = @('fe80::4') }
        )
        $snapshot = & $mappingScript
        $snapshot.NetworkAdapters[0].IPv4Addresses | Should -Be @('10.0.0.10', '10.0.0.11')
        $snapshot.NetworkAdapters[1].IPv4Addresses | Should -Be @('192.168.1.20')
        $snapshot.NetworkAdapters[2].IPv4Addresses.Count | Should -Be 0
        $snapshot.NetworkAdapters[3].IPv4Addresses.Count | Should -Be 0
        $jsonSnapshot = $snapshot | ConvertTo-Json -Depth 10 -WarningVariable serializationWarnings | ConvertFrom-Json
        @($serializationWarnings).Count | Should -Be 0
        $jsonSnapshot.NetworkAdapters[0].IPv4Addresses | Should -Be @('10.0.0.10', '10.0.0.11')
    }

    It 'exposes all six fields from the existing collection variables' {
        $inventoryMappings.Count | Should -Be 6
        $classWin32DiskDrive = [pscustomobject]@{ Model = 'Disk'; ExtraDiskField = 'retained' }
        $classWin32NetworkAdapter = [pscustomobject]@{ Name = 'Ethernet'; ExtraNetworkField = 'retained' }
        $classWin32Processor = [pscustomobject]@{ Name = 'CPU'; ExtraProcessorField = 'retained' }
        $classWin32PhysicalMemory = [pscustomobject]@{ ConfiguredClockSpeed = 4800; Speed = 5600; Capacity = 8GB }
        $classWin32OperatingSystem = [pscustomobject]@{ OSArchitecture = '64-bit' }
        $classWin32ComputerSystem = [pscustomobject]@{ TotalPhysicalMemory = 6.5GB }
        $OSArchitecture = 'override'
        $snapshot = & $mappingScript
        $snapshot.NativeOSArchitecture | Should -Be '64-bit'
        $snapshot.TotalPhysicalMemory | Should -Be 6.5GB
        $snapshot.DiskDrives[0].Model | Should -Be 'Disk'
        $snapshot.NetworkAdapters[0].Name | Should -Be 'Ethernet'
        $snapshot.Processors[0].Name | Should -Be 'CPU'

        $jsonSnapshot = $snapshot | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        $xmlPath = Join-Path $TestDrive 'inventory.xml'
        $snapshot | Export-Clixml -Path $xmlPath
        $xmlSnapshot = Import-Clixml -Path $xmlPath
        foreach ($roundTrip in @($jsonSnapshot, $xmlSnapshot)) {
            $roundTrip.DiskDrives[0].ExtraDiskField | Should -Be 'retained'
            $roundTrip.NetworkAdapters[0].ExtraNetworkField | Should -Be 'retained'
            $roundTrip.Processors[0].ExtraProcessorField | Should -Be 'retained'
            $roundTrip.PhysicalMemory[0].ConfiguredClockSpeed | Should -Be 4800
            $roundTrip.PhysicalMemory[0].Speed | Should -Be 5600
            $roundTrip.PhysicalMemory[0].Capacity | Should -Be 8GB
            $roundTrip.TotalPhysicalMemory | Should -Be 6.5GB
            $roundTrip.NativeOSArchitecture | Should -Be '64-bit'
        }
    }

    It 'excludes deep CIM metadata without truncating JSON or losing hardware properties' {
        $metadata = [pscustomobject]@{ ClassName = 'TestClass' }
        $metadata | Add-Member -NotePropertyName Parent -NotePropertyValue $metadata
        $classWin32DiskDrive = [pscustomobject]@{
            Model = 'Disk'
            DeviceID = 'disk0'
            Size = [uint64]1TB
            Capabilities = [uint16[]]@(3, 4)
            CimClass = $metadata
            CimInstanceProperties = $metadata
            CimSystemProperties = $metadata
        }
        $classWin32NetworkAdapter = $classWin32DiskDrive
        $classWin32Processor = $classWin32DiskDrive
        $classWin32PhysicalMemory = $classWin32DiskDrive
        $classWin32OperatingSystem = $null
        $classWin32ComputerSystem = $null
        $snapshot = & $mappingScript
        $json = $snapshot | ConvertTo-Json -Depth 10 -WarningVariable serializationWarnings
        @($serializationWarnings).Count | Should -Be 0
        $roundTrip = $json | ConvertFrom-Json
        foreach ($key in @('DiskDrives', 'NetworkAdapters', 'Processors', 'PhysicalMemory')) {
            $snapshot[$key][0].PSObject.Properties.Name | Should -Not -Contain 'CimClass'
            $snapshot[$key][0].PSObject.Properties.Name | Should -Not -Contain 'CimInstanceProperties'
            $snapshot[$key][0].PSObject.Properties.Name | Should -Not -Contain 'CimSystemProperties'
            $roundTrip.$key[0].Model | Should -Be 'Disk'
            $roundTrip.$key[0].Size | Should -Be 1TB
            $roundTrip.$key[0].Capabilities | Should -Be @(3, 4)
        }
        $classWin32DiskDrive.CimClass | Should -Not -BeNullOrEmpty
    }

    It 'normalizes <Count> collected objects to arrays without null placeholders' -ForEach @(
        @{ Count = 0 }
        @{ Count = 1 }
        @{ Count = 2 }
    ) {
        $objects = @(
            [pscustomobject]@{ Name = 'One' }
            [pscustomobject]@{ Name = 'Two' }
        )
        $classWin32DiskDrive = $objects | Select-Object -First $Count
        $classWin32NetworkAdapter = $objects | Select-Object -First $Count
        $classWin32Processor = $objects | Select-Object -First $Count
        $classWin32PhysicalMemory = $objects | Select-Object -First $Count
        $classWin32OperatingSystem = $null
        $classWin32ComputerSystem = $null
        $snapshot = & $mappingScript
        foreach ($key in @('DiskDrives', 'NetworkAdapters', 'Processors', 'PhysicalMemory')) {
            ($snapshot[$key] -is [array]) | Should -BeTrue
            $snapshot[$key].Count | Should -Be $Count
        }
        $snapshot.TotalPhysicalMemory | Should -BeNullOrEmpty
        $snapshot.NativeOSArchitecture | Should -BeNullOrEmpty
    }
}
