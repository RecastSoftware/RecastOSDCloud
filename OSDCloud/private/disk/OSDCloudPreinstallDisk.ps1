function Get-OSDCloudPreinstallDiskAttributes {
    <#
    .SYNOPSIS
        Reads physical disk attributes without Storage cmdlets
    .DESCRIPTION
        Uses a read-only native disk handle to query offline and read-only flags
        and the reported storage bus type. Throws if the disk cannot be queried.
    .PARAMETER DeviceID
        Win32 physical disk device path.
    .EXAMPLE
        PS> Get-OSDCloudPreinstallDiskAttributes -DeviceID '\\.\PHYSICALDRIVE0'

        Queries disk zero without changing it.
    .INPUTS
        None. This function does not accept pipeline input.
    .OUTPUTS
        OSDCloud.Preinstall.DiskProperties. Returns disk flags and bus type.
    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-12-19
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidatePattern('^\\\\\.\\PHYSICALDRIVE\d+$')]
        [string]$DeviceID
    )

    $Error.Clear()
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] Start"
    if (-not ('OSDCloud.Preinstall.NativeDisk' -as [type])) {
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace OSDCloud.Preinstall {
    public sealed class DiskProperties {
        public ulong Attributes { get; set; }
        public uint BusType { get; set; }
    }

    public static class NativeDisk {
        [StructLayout(LayoutKind.Sequential)]
        private struct DiskAttributes {
            public uint Version;
            public uint Reserved;
            public ulong Attributes;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(
            string path, uint access, uint share, IntPtr security, uint creation, uint flags, IntPtr template);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool DeviceIoControl(
            SafeFileHandle handle, uint code, IntPtr input, uint inputSize,
            out DiskAttributes output, uint outputSize, out uint returned, IntPtr overlapped);

        [DllImport("kernel32.dll", EntryPoint = "DeviceIoControl", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool QueryStorageProperty(
            SafeFileHandle handle, uint code, byte[] input, uint inputSize,
            [Out] byte[] output, uint outputSize, out uint returned, IntPtr overlapped);

        public static DiskProperties GetAttributes(string path) {
            using (SafeFileHandle handle = CreateFile(path, 0, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
                if (handle.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
                DiskAttributes attributes;
                uint returned;
                uint size = (uint)Marshal.SizeOf(typeof(DiskAttributes));
                if (!DeviceIoControl(handle, 0x000700f0, IntPtr.Zero, 0, out attributes, size, out returned, IntPtr.Zero))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                if (returned < size) throw new InvalidOperationException("Incomplete disk attributes.");
                byte[] query = new byte[12];
                byte[] descriptor = new byte[4096];
                if (!QueryStorageProperty(handle, 0x002d1400, query, (uint)query.Length,
                    descriptor, (uint)descriptor.Length, out returned, IntPtr.Zero))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                if (returned < 32) throw new InvalidOperationException("Incomplete storage device descriptor.");
                return new DiskProperties {
                    Attributes = attributes.Attributes,
                    BusType = BitConverter.ToUInt32(descriptor, 28)
                };
            }
        }
    }
}
'@
    }
    $attributes = [OSDCloud.Preinstall.NativeDisk]::GetAttributes($DeviceID)
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] End"
    return $attributes
}

function Get-OSDCloudPreinstallBootSourceDiskNumber {
    <#
    .SYNOPSIS
        Identifies the physical disk containing the WinPE boot image
    .DESCRIPTION
        Resolves the WinPE RAM disk source drive to its physical disk. A USB
        source whose drive letter was removed is resolved from the saved disk
        identity. A source identified by WinPE as optical or network (PXE) has
        no source disk number. Displays the WinPE boot-source registry values and resolved
        source disk mapping. Follows verified workflow drive-letter
        reassignments by volume identity. Throws if the source cannot be
        identified uniquely.
    .PARAMETER Disks
        Current Win32_DiskDrive inventory.
    .PARAMETER IgnoreSavedUsb
        Ignores saved USB drive-letter state from a workflow. Verified source
        volume reassignments remain protected.
    .EXAMPLE
        PS> Get-OSDCloudPreinstallBootSourceDiskNumber -Disks @(Get-CimInstance Win32_DiskDrive)

        Identifies the disk containing the WinPE source drive.
    .INPUTS
        None. This function does not accept pipeline input.
    .OUTPUTS
        System.Int32. Returns the source disk number, or no output for optical or network boot.
    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-12-19
        OSDCloudPreinstallBootSourceReassignment retains a verified source
        volume reassignment for the WinPE session across workflow resets.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Disks,

        [switch]$IgnoreSavedUsb
    )

    try {
        $bootInfo = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control' -ErrorAction Stop
    }
    catch {
        throw "Cannot identify the WinPE boot source drive: $($_.Exception.Message)"
    }
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] WinPE boot source: PEBootType=$($bootInfo.PEBootType); PEBootRamdiskSourceDrive=$($bootInfo.PEBootRamdiskSourceDrive); SystemDrive=$env:SystemDrive; IgnoreSavedUsb=$IgnoreSavedUsb"
    $sessionMove = $global:OSDCloudPreinstallBootSourceReassignment
    if (-not $bootInfo.PSObject.Properties['PEBootRamdiskSourceDrive'] -or
        [string]::IsNullOrWhiteSpace([string]$bootInfo.PEBootRamdiskSourceDrive)) {
        if ($sessionMove) {
            throw 'Cannot identify the WinPE boot source drive: the saved session reassignment has no recorded source drive.'
        }
        if ($bootInfo.PEBootType -eq 'Ramdisk:OpticalDrive') {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] WinPE reports optical boot; no physical source disk is protected."
            return
        }
        # wpeutil UpdateBootInfo records these types only when a PXE server reply is present.
        if ($bootInfo.PEBootType -in @('Remote', 'RemoteV6')) {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] WinPE reports network boot; no physical source disk is protected."
            return
        }
        throw "Cannot identify the WinPE boot source drive: the source drive is not recorded (PEBootType=$($bootInfo.PEBootType))."
    }
    $source = $bootInfo.PEBootRamdiskSourceDrive
    if ([string]$source -notmatch '^([A-Za-z]:)\\?$' -or $Matches[1] -eq $env:SystemDrive) {
        throw "Cannot identify the WinPE boot source drive from '$source'."
    }
    $sourceLetter = $Matches[1]
    if ($sessionMove -and $sessionMove.OriginalDriveLetter -ne $sourceLetter) {
        throw "WinPE boot source drive $sourceLetter does not match the saved session reassignment."
    }
    $removed = @()
    if (-not $IgnoreSavedUsb -and -not $sessionMove) {
        $removed = @($global:OSDCloudWorkflowInvoke.USBPartitions |
            Where-Object { $_.Removed -eq $true -and $_.DriveLetter -eq $sourceLetter })
    }
    if ($removed.Count -gt 1) {
        throw "WinPE boot source drive $sourceLetter has an ambiguous saved USB identity."
    }
    if ($removed.Count -eq 1) {
        $saved = $removed[0]
        $matches = @($Disks | Where-Object { $_.Index -eq $saved.DiskNumber })
        if ($matches.Count -ne 1 -or [string]::IsNullOrWhiteSpace($saved.PNPDeviceID) -or
            [string]$matches[0].PNPDeviceID -ne [string]$saved.PNPDeviceID -or
            [string]$matches[0].SerialNumber -ne [string]$saved.SerialNumber -or
            [uint64]$matches[0].Size -ne [uint64]$saved.Size) {
            throw "WinPE boot source drive $sourceLetter no longer matches its saved USB disk identity."
        }
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] WinPE source $sourceLetter maps to disk $($matches[0].Index) using saved USB identity; Model=$($matches[0].Model); PNPDeviceID=$($matches[0].PNPDeviceID). This disk is protected from clearing."
        return [int]$matches[0].Index
    }

    $reassigned = @(
        if ($sessionMove) { $sessionMove }
        else {
            $global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments |
                Where-Object { $_.OriginalDriveLetter -eq $sourceLetter -and $_.Released -eq $true }
        }
    )
    if ($reassigned.Count -gt 1) {
        throw "WinPE boot source drive $sourceLetter has an ambiguous reassignment."
    }
    if ($reassigned.Count -eq 1) {
        $move = $reassigned[0]
        if ($move.DriveLetter -notmatch '^[A-Za-z]:$' -or
            $move.VolumeId -notmatch '^\\\\\?\\Volume\{[0-9a-fA-F-]{36}\}\\$') {
            throw "WinPE boot source drive $sourceLetter has an invalid reassignment identity."
        }
        $volumeIds = @(Invoke-OSDCloudPreinstallMountVol -Arguments @("$($move.DriveLetter)\", '/L') |
            ForEach-Object { ([string]$_).Trim() } |
            Where-Object { $_ -match '^\\\\\?\\Volume\{[0-9a-fA-F-]{36}\}\\$' })
        if ($volumeIds.Count -ne 1 -or $volumeIds[0] -ne $move.VolumeId) {
            throw "WinPE boot source drive $sourceLetter no longer matches its reassigned volume identity."
        }
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] WinPE source $sourceLetter was reassigned to $($move.DriveLetter)."
        $sourceLetter = $move.DriveLetter
    }

    $logicalDisks = @(Get-CimInstance -ClassName Win32_LogicalDisk `
        -Filter "DeviceID = '$sourceLetter'" -ErrorAction Stop)
    if ($logicalDisks.Count -ne 1) {
        throw "WinPE boot source drive $sourceLetter is unavailable or ambiguous."
    }
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] WinPE source drive $sourceLetter : DriveType=$($logicalDisks[0].DriveType); Label=$($logicalDisks[0].VolumeName); FileSystem=$($logicalDisks[0].FileSystem)"
    if ($logicalDisks[0].DriveType -eq 5) {
        if ($bootInfo.PEBootType -ne 'Ramdisk:OpticalDrive') {
            throw "WinPE boot source drive $sourceLetter is optical, but its boot type is not verified."
        }
        return
    }
    $partitions = @(Get-CimAssociatedInstance -InputObject $logicalDisks[0] `
        -Association Win32_LogicalDiskToPartition -ResultClassName Win32_DiskPartition -ErrorAction Stop)
    if ($partitions.Count -ne 1 -or $null -eq $partitions[0].DiskIndex) {
        throw "WinPE boot source drive $sourceLetter cannot be mapped to one disk partition."
    }
    $matches = @($Disks | Where-Object { $_.Index -eq $partitions[0].DiskIndex })
    if ($matches.Count -ne 1) {
        throw "WinPE boot source drive $sourceLetter cannot be mapped to one physical disk."
    }
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] WinPE source $sourceLetter maps to disk $($matches[0].Index), partition $($partitions[0].DeviceID); Model=$($matches[0].Model); PNPDeviceID=$($matches[0].PNPDeviceID). This disk is protected from clearing."
    return [int]$matches[0].Index
}

function Get-OSDCloudPreinstallDiskInventory {
    <#
    .SYNOPSIS
        Discovers disks and their preinstall eligibility without Storage cmdlets
    .DESCRIPTION
        Uses Win32 disk, partition, and Plug and Play inventory. Disk ancestry
        must be available to distinguish USB and virtual devices. Hyper-V
        guest disks require verified VMBUS ancestry. QEMU, VMware, and
        VirtualBox guest disks require a VM and an emulated hardware
        controller. The WinPE boot source
        must resolve to a disk or be identified as optical. An unknown state
        is not eligible for destructive operations.
    .PARAMETER IgnoreSavedUsb
        Resolves the currently mounted source drive without saved USB state.
    .EXAMPLE
        PS> Get-OSDCloudPreinstallDiskInventory

        Returns disk identities and their preinstall eligibility.
    .INPUTS
        None. This function does not accept pipeline input.
    .OUTPUTS
        System.Management.Automation.PSCustomObject. Returns one object per disk.
    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-12-19
    #>
    [CmdletBinding()]
    param (
        [switch]$IgnoreSavedUsb
    )

    $Error.Clear()
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] Start"
    $disks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
    $bootSourceDiskNumber = Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $disks -IgnoreSavedUsb:$IgnoreSavedUsb
    $partitions = @(Get-CimInstance -ClassName Win32_DiskPartition -ErrorAction Stop)
    $devices = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop)
    $isHyperVGuest = $global:OSDCoreDevice.IsVM -and
        $global:OSDCoreDevice.ComputerManufacturer -eq 'Microsoft Corporation' -and
        $global:OSDCoreDevice.ComputerModel -eq 'Virtual Machine'
    $isOtherGuest = $global:OSDCoreDevice.IsVM -and -not $isHyperVGuest
    $deviceMap = @{}
    foreach ($device in $devices) {
        if (-not [string]::IsNullOrWhiteSpace($device.DeviceID)) {
            if ($deviceMap.ContainsKey([string]$device.DeviceID)) {
                throw 'Plug and Play inventory contains duplicate device identities.'
            }
            $deviceMap[[string]$device.DeviceID] = $device
        }
    }

    foreach ($disk in $disks) {
        $number = [uint32]0
        $reason = $null
        $bus = 'Unknown'
        if (-not [uint32]::TryParse([string]$disk.Index, [ref]$number) -or
            $number -gt [int]::MaxValue -or
            [string]$disk.DeviceID -notmatch '^\\\\\.\\PHYSICALDRIVE(\d+)$' -or
            $Matches[1] -ne [string]$number -or
            [string]::IsNullOrWhiteSpace($disk.PNPDeviceID)) {
            $reason = 'Disk identity is invalid or incomplete.'
        }
        else {
            $seen = @{}
            $deviceId = [string]$disk.PNPDeviceID
            $bus = 'Other'
            $hasPhysicalBus = $false
            $hasVmbus = $false
            $hasOtherVirtualBus = $false
            $hasHostVirtualDisk = $false
            while ($deviceId) {
                if ($seen.ContainsKey($deviceId) -or $seen.Count -ge 64 -or -not $deviceMap.ContainsKey($deviceId)) {
                    $bus = 'Unknown'
                    $reason = 'Plug and Play ancestry is incomplete or invalid.'
                    break
                }
                $seen[$deviceId] = $true
                if ($deviceId -match '^(PCI|ACPI|IDE)\\') {
                    $hasPhysicalBus = $true
                }
                if ($deviceId -match '^VMBUS\\') {
                    $hasVmbus = $true
                }
                if ($deviceId -match '^(ROOT\\(VHD|VIRTUAL)|SCSI\\DISK&VEN_(VMWARE|VBOX|QEMU))') {
                    $hasOtherVirtualBus = $true
                }
                if ($deviceId -match '^ROOT\\(VHD|VIRTUAL)') {
                    $hasHostVirtualDisk = $true
                }
                if ($deviceId -match '^(USB|USBSTOR|UASPSTOR)\\') {
                    $bus = 'USB'
                }
                elseif ($bus -ne 'USB' -and $deviceId -match '^(VMBUS\\|ROOT\\(VHD|VIRTUAL)|SCSI\\DISK&VEN_(VMWARE|VBOX|QEMU))') {
                    $bus = 'Virtual'
                }
                $parent = Invoke-CimMethod -InputObject $deviceMap[$deviceId] -MethodName GetDeviceProperties `
                    -Arguments @{ devicePropertyKeys = @('DEVPKEY_Device_Parent') } -ErrorAction Stop
                if ($parent.ReturnValue -ne 0 -or @($parent.deviceProperties).Count -ne 1) {
                    $bus = 'Unknown'
                    $reason = 'Plug and Play parent information is unavailable.'
                    break
                }
                $parentId = [string]$parent.deviceProperties[0].Data
                if (-not $parentId -and $deviceId -notmatch '^HTREE\\ROOT\\') {
                    $bus = 'Unknown'
                    $reason = 'Plug and Play ancestry ended before the device root.'
                    break
                }
                $deviceId = $parentId
            }
            if ($disk.InterfaceType -eq 'USB' -or $disk.PNPDeviceID -match '^(USB|USBSTOR|UASPSTOR)\\') {
                $bus = 'USB'
            }
            elseif ($bus -ne 'USB' -and ($disk.Model -match '^(Microsoft )?Virtual (HD|Disk)' -or $disk.Model -match '^(VMware|VBOX|QEMU)')) {
                $bus = 'Virtual'
            }
            elseif ($bus -eq 'Other' -and -not $hasPhysicalBus) {
                $bus = 'Unknown'
                $reason = 'A physical controller could not be established from Plug and Play ancestry.'
            }
            if (-not $reason -and $bus -eq 'Virtual' -and $isHyperVGuest -and $hasVmbus -and
                -not $hasOtherVirtualBus -and $disk.Model -notmatch '^(VMware|VBOX|QEMU)') {
                $bus = 'Hyper-V'
            }
            # A QEMU, VMware, or VirtualBox disk on an emulated controller is the guest's own disk.
            elseif (-not $reason -and $bus -eq 'Virtual' -and $isOtherGuest -and $hasPhysicalBus -and
                -not $hasVmbus -and -not $hasHostVirtualDisk -and
                ($disk.Model -match '^(VMware|VBOX|QEMU)' -or $disk.PNPDeviceID -match '^SCSI\\DISK&VEN_(VMWARE|VBOX|QEMU)')) {
                $bus = 'VM Guest'
            }
        }

        $diskPartitions = @($partitions | Where-Object { $_.DiskIndex -eq $number })
        if ($null -eq $disk.Partitions -or $disk.Partitions -ne $diskPartitions.Count) {
            $bus = 'Unknown'
            $reason = 'Disk partition inventory is incomplete.'
        }
        if ($bus -in @('Other', 'Hyper-V', 'VM Guest') -and -not $reason) {
            try {
                $nativeDisk = Get-OSDCloudPreinstallDiskAttributes -DeviceID $disk.DeviceID -ErrorAction Stop
                if ($nativeDisk.BusType -eq 7) {
                    $bus = 'USB'
                }
                elseif ($nativeDisk.BusType -in @(15, 16) -or
                    ($nativeDisk.BusType -eq 14 -and $bus -ne 'Hyper-V')) {
                    $bus = 'Virtual'
                }
                elseif ($nativeDisk.BusType -eq 0 -or $nativeDisk.BusType -ge 20) {
                    $bus = 'Unknown'
                    $reason = 'Native storage bus type is unknown.'
                }
                if (-not $reason -and ($nativeDisk.Attributes -band 3) -ne 0) {
                    $reason = 'Disk is offline or read-only.'
                }
            }
            catch {
                $bus = 'Unknown'
                $reason = "Disk attributes and bus type could not be verified: $($_.Exception.Message)"
                Write-Warning "[$($MyInvocation.MyCommand.Name)] Disk $number : $reason"
            }
        }
        if (-not $reason -and $bus -notin @('Other', 'Hyper-V', 'VM Guest')) {
            $reason = "Disk bus is $bus."
        }
        if (-not $reason -and ($null -eq $disk.Size -or $disk.Size -le 0)) {
            $reason = 'Disk is empty.'
        }
        if (-not $reason -and ($disk.ConfigManagerErrorCode -ne 0 -or $disk.Status -ne 'OK')) {
            $reason = 'Disk health or media availability cannot be verified.'
        }
        if (-not $reason -and $number -eq $bootSourceDiskNumber) {
            $reason = 'Disk contains the WinPE boot source.'
        }
        if (-not $reason -and ([uint64]$disk.Size -le 15GB)) {
            $reason = 'Disk is too small for deployment.'
        }
        [pscustomobject]@{
            Number       = [int]$number
            DeviceID     = [string]$disk.DeviceID
            PNPDeviceID  = [string]$disk.PNPDeviceID
            SerialNumber = [string]$disk.SerialNumber
            FriendlyName = [string]$disk.Model
            Size         = [uint64]$disk.Size
            BusType      = $bus
            Partitions   = $diskPartitions
            Eligible     = ($null -eq $reason)
            Reason       = $reason
        }
    }
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] End"
}

function Invoke-OSDCloudPreinstallDiskPart {
    <#
    .SYNOPSIS
        Runs a fail-fast DiskPart script
    .DESCRIPTION
        Writes the supplied commands to a uniquely named UTF-8 DiskPart script
        under $env:TEMP\osdcloud-logs, retains it and a matching output log,
        displays native output and the exit code, and throws on failure.
        Scripts in RAM-backed WinPE temporary storage do not survive restart.
    .PARAMETER Commands
        Ordered DiskPart commands to execute.
    .EXAMPLE
        PS> Invoke-OSDCloudPreinstallDiskPart -Commands @('list disk')

        Runs a read-only DiskPart command.
    .INPUTS
        None. This function does not accept pipeline input.
    .OUTPUTS
        None.
    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-12-19
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string[]]$Commands
    )

    $Error.Clear()
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] Start"
    $logsPath = Join-Path -Path $env:TEMP -ChildPath 'osdcloud-logs'
    [void][System.IO.Directory]::CreateDirectory($logsPath)
    $scriptPath = Join-Path -Path $logsPath -ChildPath "diskpart-$([guid]::NewGuid().ToString('N')).txt"
    $file = [System.IO.FileStream]::new($scriptPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
    try {
        $writer = [System.IO.StreamWriter]::new($file, [System.Text.UTF8Encoding]::new($true, $true))
        try {
            foreach ($command in $Commands) {
                $writer.WriteLine($command)
            }
        }
        finally {
            $writer.Dispose()
        }
    }
    finally {
        $file.Dispose()
    }
    $outputPath = [System.IO.Path]::ChangeExtension($scriptPath, '.log')
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DiskPart script: $scriptPath"
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DiskPart output log: $outputPath"
    foreach ($command in $Commands) {
        Write-Host -ForegroundColor DarkGray "  DiskPart> $command"
    }
    $global:LASTEXITCODE = -1
    $nativeError = $null
    $output = @()
    try {
        $output = @(& diskpart.exe /s $scriptPath 2>&1)
    }
    catch {
        $nativeError = $_
        $output += $_.Exception.Message
    }
    $exitCode = $LASTEXITCODE
    foreach ($line in $output) {
        Write-Host -ForegroundColor DarkGray ([string]$line)
    }
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DiskPart exit code: $exitCode"
    try {
        $logText = @("Script: $scriptPath", 'Commands:') + $Commands + @('Output:') +
            @($output | ForEach-Object { [string]$_ }) + @("Exit code: $exitCode")
        [System.IO.File]::WriteAllText($outputPath, ($logText -join "`r`n") + "`r`n", [System.Text.UTF8Encoding]::new($true, $true))
    }
    catch {
        Write-Warning "Could not save DiskPart output to $outputPath : $($_.Exception.Message)"
    }
    if ($null -ne $nativeError) {
        throw $nativeError
    }
    if ($exitCode -ne 0) {
        throw "DiskPart failed with exit code $exitCode. Script: $scriptPath. Output log: $outputPath. $($output -join ' ')"
    }
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] End"
}

function Invoke-OSDCloudPreinstallMountVol {
    <#
    .SYNOPSIS
        Runs MountVol and reports failures
    .DESCRIPTION
        Invokes MountVol with the supplied arguments and returns its output.
    .PARAMETER Arguments
        MountVol command-line arguments.
    .EXAMPLE
        PS> Invoke-OSDCloudPreinstallMountVol -Arguments @('C:\', '/L')

        Retrieves the volume identifier for C:.
    .INPUTS
        None. This function does not accept pipeline input.
    .OUTPUTS
        System.String. Returns the native command output.
    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-12-19
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string[]]$Arguments
    )

    $Error.Clear()
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] Start"
    $global:LASTEXITCODE = -1
    $output = @(& mountvol.exe @Arguments 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "MountVol failed with exit code $LASTEXITCODE. $($output -join ' ')"
    }
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] End"
    $output | ForEach-Object { [string]$_ }
}
