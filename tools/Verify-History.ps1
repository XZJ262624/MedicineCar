# Reads history and ZIP; writes only a new evidence report inside MedicineCar.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$SnapshotPath,
    [switch]$RequireReadOnly
)
. (Join-Path $PSScriptRoot 'History.Common.ps1')
Initialize-HistoryTools
$snapshotFull = Assert-ProjectOutput $SnapshotPath
$metadataPath = Assert-ProjectOutput (Join-Path $snapshotFull 'snapshot.json')
$metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
$manifestPath = Assert-ProjectOutput (Join-Path $snapshotFull 'manifest.json')
$archivePath = Assert-ProjectOutput (Join-Path $snapshotFull 'CCS_project.zip')
if ((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash -ne $metadata.ManifestSHA256) { throw 'Manifest checksum mismatch.' }
if ((Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash -ne $metadata.ArchiveSHA256) { throw 'Archive checksum mismatch.' }
$baseline = @(Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json)
$expected = @{}
$expectedArchive = @{}
foreach ($record in $baseline) {
    $expected[$record.Path] = $record
    $entryName = if ($record.Path -eq '.') { 'files/' } elseif ($record.Type -eq 'directory') { 'files/' + $record.Path + '/' } else { 'files/' + $record.Path }
    $expectedArchive[$entryName] = $record
    foreach ($streamRecord in $record.Streams) {
        $expectedArchive[$streamRecord.ArchiveEntry] = [pscustomobject]@{Type='stream';Length=$streamRecord.Length;SHA256=$streamRecord.SHA256}
    }
}
Write-Output 'Verifying every ZIP entry against SHA-256 baseline...'
$archive = [IO.Compression.ZipFile]::OpenRead($archivePath)
$seen = @{}
$verifiedFiles = 0
$verifiedStreams = 0
try {
    foreach ($entry in $archive.Entries) {
        $name = $entry.FullName
        if (-not $expectedArchive.ContainsKey($name) -or $seen.ContainsKey($name)) { throw "Unexpected or duplicate ZIP entry: $name" }
        $seen[$name] = $true
        $record = $expectedArchive[$name]
        if ($record.Type -eq 'directory') {
            if (-not $entry.FullName.EndsWith('/')) { throw "Directory entry mismatch: $name" }
            continue
        }
        $stream = $entry.Open()
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $hash = [Convert]::ToHexString($sha.ComputeHash($stream)) } finally { $sha.Dispose(); $stream.Dispose() }
        if ($hash -ne $record.SHA256 -or $entry.Length -ne $record.Length) { throw "ZIP data mismatch: $name" }
        if ($record.Type -eq 'stream') { $verifiedStreams++ } else { $verifiedFiles++ }
    }
    if ($seen.Count -ne $expectedArchive.Count) { throw 'ZIP entry count mismatch.' }
} finally { $archive.Dispose() }
Write-Output 'Rechecking history contents, timestamps, attributes, ACLs and identities...'
$current = @(Get-HistoryManifest)
$changes = [Collections.Generic.List[string]]::new()
$currentPaths = @{}
foreach ($record in $current) {
    $currentPaths[$record.Path] = $true
    if (-not $expected.ContainsKey($record.Path)) { $changes.Add("Added: $($record.Path)"); continue }
    foreach ($field in @('Type','Length','SHA256','LastWriteUtcTicks','CreationUtcTicks','Attributes','Sddl','FileIdentity','HardLinkCount')) {
        if ($record.$field -ne $expected[$record.Path].$field) { $changes.Add("Changed ${field}: $($record.Path)") }
    }
    $streamsNow = ConvertTo-Json -InputObject @($record.Streams) -Compress -Depth 5
    $streamsBefore = ConvertTo-Json -InputObject @($expected[$record.Path].Streams) -Compress -Depth 5
    if ($streamsNow -cne $streamsBefore) { $changes.Add("Changed alternate streams: $($record.Path)") }
}
foreach ($record in $baseline) { if (-not $currentPaths.ContainsKey($record.Path)) { $changes.Add("Missing: $($record.Path)") } }
$probes = @(Get-HistoryAccessProbes)
$historyProbes = @($probes | Where-Object { $_.Path -eq $script:HistoryRoot -or $_.Path.StartsWith($script:HistoryRoot + '\') })
$readOnlyProbePass = @($historyProbes | Where-Object { $_.Win32Error -ne 5 }).Count -eq 0
$report = [ordered]@{
    CheckedAt=([DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(8)).ToString('o'));
    ArchiveSHA256=$metadata.ArchiveSHA256; ManifestSHA256=$metadata.ManifestSHA256;
    ArchiveVerified=$true; VerifiedFiles=$verifiedFiles; VerifiedAlternateStreams=$verifiedStreams; HistoryUnchanged=($changes.Count -eq 0);
    Changes=@($changes.ToArray()); AccessProbes=$probes;
    ReadOnlyHandleProbesPass=$readOnlyProbePass;
    ProtectionConclusion=$(if ($readOnlyProbePass) {'Sampled write handles denied; verify full effective policy before claiming complete isolation.'} else {'Forced read-only isolation NOT established: historical write handles remain available or probe is inconclusive.'});
    NoHistoricalWritePerformed=$true
}
$reportPath = Assert-ProjectOutput (Join-Path $snapshotFull ('verification-' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8) + '.json'))
Write-ProjectJson $report $reportPath
Write-Output ($report | ConvertTo-Json -Depth 8)
Write-Output "Report: $reportPath"
if ($changes.Count) { throw 'History differs from the original baseline; see report. Never auto-repair history.' }
if ($RequireReadOnly -and -not $readOnlyProbePass) { throw 'Read-only acceptance failed; see access probes in report.' }
