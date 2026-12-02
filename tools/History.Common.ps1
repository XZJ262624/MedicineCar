Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:ProjectRoot = 'F:\Projects\MedicineCar'
$script:HistoryRoot = 'F:\CCS_project'

function Assert-ProjectOutput([string]$Path) {
    $full = [IO.Path]::GetFullPath($Path)
    $prefix = $script:ProjectRoot.TrimEnd('\') + '\'
    if (-not $full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Output must be inside $script:ProjectRoot : $full"
    }
    $cursor = $full
    while ($cursor) {
        if (Test-Path -LiteralPath $cursor) {
            $item = Get-Item -LiteralPath $cursor -Force
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point rejected: $cursor" }
            if (-not $item.PSIsContainer -and ('MedicineCar.History.Native' -as [type])) {
                if ([int]([MedicineCar.History.Native]::Identity($cursor)[2]) -gt 1) { throw "Hard-linked output rejected: $cursor" }
            }
        }
        $parent = [IO.Path]::GetDirectoryName($cursor)
        if ($parent -eq $cursor) { break }
        $cursor = $parent
    }
    return $full
}

function Initialize-HistoryTools {
    $tempPath = Assert-ProjectOutput (Join-Path $script:ProjectRoot '.tmp')
    [void][IO.Directory]::CreateDirectory($tempPath)
    $env:TEMP = $tempPath
    $env:TMP = $tempPath
    $env:TMPDIR = $tempPath
    if (-not ('MedicineCar.History.Native' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'History.Native.cs')
    }
    foreach ($root in @($script:HistoryRoot, $script:ProjectRoot)) {
        $cursor = $root
        while ($cursor) {
            if ((Get-Item -LiteralPath $cursor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Root or ancestor is a reparse point: $cursor"
            }
            $cursor = [IO.Path]::GetDirectoryName($cursor)
        }
    }
    $oldIdentity = [MedicineCar.History.Native]::Identity($script:HistoryRoot)
    $newIdentity = [MedicineCar.History.Native]::Identity($script:ProjectRoot)
    if ($oldIdentity[1] -eq $newIdentity[1] -or
        $newIdentity[0].StartsWith($oldIdentity[0] + '\', [StringComparison]::OrdinalIgnoreCase) -or
        $oldIdentity[0].StartsWith($newIdentity[0] + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'History and project are not independent directories.'
    }
}

function Get-HistoryManifest {
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push($script:HistoryRoot)
    $records = [Collections.Generic.List[object]]::new()
    while ($pending.Count) {
        $dir = $pending.Pop()
        $items = @((Get-Item -LiteralPath $dir -Force))
        $items += @(Get-ChildItem -LiteralPath $dir -File -Force)
        foreach ($item in $items) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "History reparse point: $($item.FullName)" }
            $identity = [MedicineCar.History.Native]::Identity($item.FullName)
            $alternate = @([MedicineCar.History.Native]::AlternateStreams($item.FullName))
            $relative = if ($item.FullName -eq $script:HistoryRoot) { '.' } else { $item.FullName.Substring($script:HistoryRoot.Length + 1).Replace('\','/') }
            $streamRecords = @(
                foreach ($streamName in ($alternate | Sort-Object)) {
                    $stream = [IO.File]::Open($item.FullName + $streamName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
                    $sha = [Security.Cryptography.SHA256]::Create()
                    try { $streamHash = [Convert]::ToHexString($sha.ComputeHash($stream)); $streamLength = $stream.Length }
                    finally { $sha.Dispose(); $stream.Dispose() }
                    $nameBytes = [Text.Encoding]::UTF8.GetBytes($relative + [char]0 + $streamName)
                    $streamKey = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($nameBytes))
                    [pscustomobject]@{Name=$streamName;Length=$streamLength;SHA256=$streamHash;ArchiveEntry=('streams/' + $streamKey)}
                }
            )
            $hash = $null
            $length = 0L
            if (-not $item.PSIsContainer) {
                $stream = [IO.File]::Open($item.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
                $sha = [Security.Cryptography.SHA256]::Create()
                try { $hash = [Convert]::ToHexString($sha.ComputeHash($stream)); $length = $stream.Length }
                finally { $sha.Dispose(); $stream.Dispose() }
                $item.Refresh()
            }
            $records.Add([pscustomobject][ordered]@{
                Path=$relative; Type=$(if ($item.PSIsContainer) {'directory'} else {'file'});
                Length=$length; SHA256=$hash; LastWriteUtcTicks=$item.LastWriteTimeUtc.Ticks;
                CreationUtcTicks=$item.CreationTimeUtc.Ticks; Attributes=[int]$item.Attributes;
                Sddl=(Get-Acl -LiteralPath $item.FullName).Sddl; FileIdentity=$identity[1]; HardLinkCount=[int]$identity[2]; Streams=$streamRecords
            })
        }
        foreach ($child in Get-ChildItem -LiteralPath $dir -Directory -Force) {
            if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "History reparse point: $($child.FullName)" }
            $pending.Push($child.FullName)
        }
    }
    return @($records | Sort-Object -Property Path)
}

function Write-ProjectJson([object]$Value, [string]$Path) {
    $full = Assert-ProjectOutput $Path
    if (Test-Path -LiteralPath $full) { throw "Refusing to replace evidence: $full" }
    $json = ConvertTo-Json -InputObject $Value -Depth 12
    [IO.File]::WriteAllText($full, $json, [Text.UTF8Encoding]::new($false))
}

function Get-HistoryAccessProbes {
    $sample = Join-Path $script:HistoryRoot 'P20_M0G3519_Ramp.zip'
    $checks = @(
        @($script:HistoryRoot, 'DirectoryAddFile', 2),
        @($script:HistoryRoot, 'DirectoryAddSubdirectory', 4),
        @($script:HistoryRoot, 'DirectoryDeleteChild', 64),
        @($script:HistoryRoot, 'DirectoryDelete', 65536),
        @($script:HistoryRoot, 'DirectoryWriteAttributes', 256),
        @($script:HistoryRoot, 'DirectoryWriteDacl', 262144),
        @($sample, 'ExistingFileWriteData', 2),
        @($sample, 'ExistingFileAppendData', 4),
        @($sample, 'ExistingFileDelete', 65536),
        @($script:ProjectRoot, 'ProjectDirectoryAddFile', 2)
    )
    foreach ($check in $checks) {
        $errorCode = [MedicineCar.History.Native]::ProbeExistingHandle($check[0], [uint32]$check[2])
        [pscustomobject]@{Path=$check[0];Right=$check[1];Granted=($errorCode -eq 0);Win32Error=$errorCode;Method='CreateFile OPEN_EXISTING; handle closed; no write performed'}
    }
}
