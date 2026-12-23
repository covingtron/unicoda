[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)][uint32]$DiskNumber,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$DiskUniqueId,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedSha256,
    [Parameter(Mandatory)][string]$ImagePath
)

$ErrorActionPreference = 'Stop'

function Get-UsbTarget {
    $disk = Get-Disk -Number $DiskNumber
    if ($disk.UniqueId -ne $DiskUniqueId -or $disk.BusType -ne 'USB' -or
        $disk.IsBoot -or $disk.IsSystem -or $disk.IsOffline -or $disk.IsReadOnly) {
        throw "Disk $DiskNumber is not the specified writable, non-system USB disk."
    }
    $disk
}

function Initialize-UsbEject {
    if ('Unicoda.UsbRemoval' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace Unicoda {
    public static class UsbRemoval {
        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
        private static extern uint CM_Locate_DevNodeW(out uint node, string id, uint flags);

        [DllImport("cfgmgr32.dll", CharSet = CharSet.Unicode)]
        private static extern uint CM_Request_Device_EjectW(
            uint node, out uint veto, StringBuilder name, uint length, uint flags);

        public static void Eject(string instanceId) {
            uint node;
            uint result = CM_Locate_DevNodeW(out node, instanceId, 0);
            if (result != 0) {
                throw new InvalidOperationException("Windows could not locate the USB device (" + result + ").");
            }
            uint veto;
            var name = new StringBuilder(260);
            result = CM_Request_Device_EjectW(node, out veto, name, (uint)name.Capacity, 0);
            if (result != 0) {
                throw new InvalidOperationException(
                    "Windows declined safe removal (code " + result + ", veto " + veto + ": " + name + ").");
            }
        }
    }
}
'@
}

function Get-UsbInstanceId {
    (Get-CimInstance -ClassName Win32_DiskDrive -Filter "Index=$DiskNumber").PNPDeviceID
}

function Dismount-VerifiedUsb([string]$instanceId) {
    $null = Get-UsbTarget
    if ((Get-UsbInstanceId) -ne $instanceId) { throw 'The USB device identity changed.' }

    $parentProperty = @{
        InstanceId = $instanceId
        KeyName = 'DEVPKEY_Device_Parent'
        ErrorAction = 'SilentlyContinue'
    }
    $parent = (Get-PnpDeviceProperty @parentProperty).Data
    if ($parent -match '^USB\\VID_[0-9A-F]{4}&PID_[0-9A-F]{4}\\[^\\]+$') {
        $childrenProperty = @{
            InstanceId = $parent
            KeyName = 'DEVPKEY_Device_Children'
            ErrorAction = 'SilentlyContinue'
        }
        $children = @((Get-PnpDeviceProperty @childrenProperty).Data)
        if ($children.Count -eq 1 -and $children[0] -eq $instanceId) { $instanceId = $parent }
    }
    [Unicoda.UsbRemoval]::Eject($instanceId)
    if (Get-Disk | Where-Object UniqueId -eq $DiskUniqueId) {
        throw 'Windows accepted the eject request but still lists the USB disk.'
    }
}

$disk = Get-UsbTarget
$path = (Resolve-Path -LiteralPath $ImagePath).ProviderPath
$sourceRoot = [IO.Path]::GetPathRoot($path)
if ($sourceRoot -match '^[a-zA-Z]:\\$') {
    $sourcePartition = Get-Partition -DriveLetter $sourceRoot[0] -ErrorAction SilentlyContinue
    if ($sourcePartition -and $sourcePartition.DiskNumber -eq $DiskNumber) {
        throw 'Copy the image off the target USB disk before flashing it.'
    }
}

$image = [IO.File]::OpenRead($path)
try {
    $imageBytes = $image.Length
    $blockBytes = 1MB
    if ($imageBytes -le 0 -or $imageBytes -gt $disk.Size -or
        $imageBytes % $disk.LogicalSectorSize -ne 0 -or
        $blockBytes % $disk.LogicalSectorSize -ne 0) {
        throw 'The image size is incompatible with the target disk.'
    }
    if ((Get-FileHash -InputStream $image -Algorithm SHA256).Hash -ne $ExpectedSha256) {
        throw 'The image SHA-256 does not match the expected hash.'
    }
    $image.Position = 0
    $target = "Disk $DiskNumber ($($disk.FriendlyName), $($disk.Size) bytes, $DiskUniqueId)"
    if (-not $PSCmdlet.ShouldProcess($target, "Erase, write $path, verify, and eject")) { return }

    Initialize-UsbEject
    $instanceId = Get-UsbInstanceId
    if (-not $instanceId) { throw 'Windows could not identify the USB device for safe removal.' }

    $devicePath = "\\.\PhysicalDrive$DiskNumber"
    $share = [IO.FileShare]::ReadWrite
    $disk = Get-UsbTarget
    [IO.File]::Open($devicePath, 'Open', 'ReadWrite', $share).Dispose()
    Clear-Disk -InputObject $disk -RemoveData -RemoveOEM -Confirm:$false
    $null = Get-UsbTarget

    $writer = [IO.File]::Open($devicePath, 'Open', 'Write', $share)
    try {
        $image.CopyTo($writer, $blockBytes)
        $writer.Flush($true)
    } finally {
        $writer.Dispose()
    }

    $null = Get-UsbTarget
    $reader = [IO.File]::Open($devicePath, 'Open', 'Read', $share)
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        $buffer = [byte[]]::new($blockBytes)
        for ($remaining = $imageBytes; $remaining -gt 0; $remaining -= $count) {
            $requested = [int][Math]::Min($remaining, $blockBytes)
            $count = $reader.Read($buffer, 0, $requested)
            if ($count -ne $requested) { throw 'The USB returned an incomplete image block.' }
            $null = $sha256.TransformBlock($buffer, 0, $count, $null, 0)
        }
        $null = $sha256.TransformFinalBlock([byte[]]::new(0), 0, 0)
        $readBack = [BitConverter]::ToString($sha256.Hash).Replace('-', '')
        if ($readBack -ne $ExpectedSha256) { throw "USB read-back SHA-256 mismatch: $readBack" }
        "Verified $imageBytes bytes on Disk $DiskNumber (SHA-256 $readBack)."
    } finally {
        $sha256.Dispose()
        $reader.Dispose()
    }
} finally {
    $image.Dispose()
}

try {
    Dismount-VerifiedUsb $instanceId
    "Ejected Disk $DiskNumber. You can unplug it."
} catch {
    throw "The image was verified, but safe ejection failed. $($_.Exception.Message)"
}
