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
    if (-not $PSCmdlet.ShouldProcess($target, "Erase and write $path")) { return }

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
