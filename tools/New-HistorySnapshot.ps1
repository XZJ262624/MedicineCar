# Creates a new independent ZIP and metadata baseline; never modifies the source.
[CmdletBinding()]
param()
. (Join-Path $PSScriptRoot 'History.Common.ps1')
Initialize-HistoryTools
$stamp = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([DateTime]::UtcNow, 'China Standard Time').ToString('yyyyMMdd-HHmmss')
$snapshotPath = Assert-ProjectOutput (Join-Path $script:ProjectRoot ('backups/ccs-history-' + $stamp + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)))
[void][IO.Directory]::CreateDirectory($snapshotPath)
Write-Output 'Reading source contents, metadata, ACLs and file identities...'
$manifest = @(Get-HistoryManifest)
$files = @($manifest | Where-Object Type -eq 'file')
$manifestPath = Join-Path $snapshotPath 'manifest.json'
Write-ProjectJson $manifest $manifestPath
$archivePath = Assert-ProjectOutput (Join-Path $snapshotPath 'CCS_project.zip')
$archiveStream = [IO.File]::Open($archivePath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
$archive = [IO.Compression.ZipArchive]::new($archiveStream, [IO.Compression.ZipArchiveMode]::Create, $false)
try {
    foreach ($record in $manifest) {
        $sourcePath = if ($record.Path -eq '.') { $script:HistoryRoot } else { Join-Path $script:HistoryRoot $record.Path }
        if ($record.Type -eq 'directory') {
            $entryName = if ($record.Path -eq '.') { 'files/' } else { 'files/' + $record.Path + '/' }
            [void]$archive.CreateEntry($entryName)
        } else {
            $entry = $archive.CreateEntry('files/' + $record.Path, [IO.Compression.CompressionLevel]::Optimal)
            $source = [IO.File]::Open($sourcePath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            $target = $entry.Open()
            try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
        }
        foreach ($streamRecord in $record.Streams) {
            $entry = $archive.CreateEntry($streamRecord.ArchiveEntry, [IO.Compression.CompressionLevel]::Optimal)
            $source = [IO.File]::Open($sourcePath + $streamRecord.Name, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
            $target = $entry.Open()
            try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
        }
    }
} finally { $archive.Dispose(); $archiveStream.Dispose() }
$metadata = [ordered]@{
    SourceRoot=$script:HistoryRoot; ProjectRoot=$script:ProjectRoot;
    CreatedAt=([DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(8)).ToString('o'));
    FileCount=$files.Count; SubdirectoryCount=@($manifest | Where-Object Type -eq 'directory').Count - 1;
    SourceBytes=($files | Measure-Object Length -Sum).Sum;
    AlternateStreamCount=@($manifest | ForEach-Object { $_.Streams }).Count;
    ArchiveFile='CCS_project.zip'; ArchiveSHA256=(Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash;
    ManifestFile='manifest.json'; ManifestSHA256=(Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash;
    HistoryIdentity=@([MedicineCar.History.Native]::Identity($script:HistoryRoot));
    ProjectIdentity=@([MedicineCar.History.Native]::Identity($script:ProjectRoot));
    BackupScope='All regular and hidden file data plus empty directories in files/; NTFS alternate streams in streams/ mapped by manifest. Metadata/ACLs recorded separately. Same-volume independent archive, not off-device disaster recovery.'
}
Write-ProjectJson $metadata (Join-Path $snapshotPath 'snapshot.json')
Write-Output "Snapshot created: $snapshotPath"
& (Join-Path $PSScriptRoot 'Verify-History.ps1') -SnapshotPath $snapshotPath
