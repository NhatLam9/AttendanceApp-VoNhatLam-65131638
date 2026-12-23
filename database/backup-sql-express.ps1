#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$ServerInstance = 'localhost\SQLEXPRESS',

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$BackupDirectory,

    [switch]$Verify,
    [switch]$TrustServerCertificate
)

$ErrorActionPreference = 'Stop'
$directory = $BackupDirectory.Replace('/', '\')
if ($directory -match '[\x00-\x1f"]' -or
    ($directory -notmatch '^[A-Za-z]:\\' -and $directory -notmatch '^\\\\[^\\]+\\[^\\]+(?:\\|$)')) {
    throw 'BackupDirectory must be an absolute Windows path or a UNC share accessible to SQL Server.'
}

$sqlcmd = (Get-Command sqlcmd -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$databaseName = 'AttendanceManagementDB_65131638'
$timestamp = [DateTime]::UtcNow.ToString("yyyyMMdd'T'HHmmssfff'Z'", [Globalization.CultureInfo]::InvariantCulture)
$backupPath = "$($directory.TrimEnd([char]'\'))\${databaseName}_${timestamp}_$([Guid]::NewGuid().ToString('N')).bak"
$sqlPath = $backupPath.Replace("'", "''")

$query = @"
BACKUP DATABASE [$databaseName]
TO DISK = N'$sqlPath'
WITH COPY_ONLY, CHECKSUM, STATS = 10;
"@
if ($Verify) {
    $query += "`nRESTORE VERIFYONLY FROM DISK = N'$sqlPath' WITH FILE = 1, CHECKSUM;"
}

$sqlcmdArgs = @('-S', $ServerInstance, '-E', '-d', 'master', '-b', '-r', '1', '-x', '-l', '15')
if ($TrustServerCertificate) {
    $sqlcmdArgs += '-C'
}

& $sqlcmd @sqlcmdArgs -Q $query
if ($LASTEXITCODE -ne 0) {
    throw "sqlcmd failed (exit $LASTEXITCODE). Check the SQL Server messages above. Backup path: $backupPath"
}

Write-Output "Backup saved: $backupPath"
