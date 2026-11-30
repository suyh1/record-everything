#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $SigningDirectory,

    [string] $FingerprintPath,

    [string] $BackupRoot,

    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9][A-Za-z0-9._-]*$')]
    [string] $Repository = 'suyh1/record-everything',

    [switch] $VerifyOnly
)

$ErrorActionPreference = 'Stop'
$aliasName = 'record-everything-release'
$utf8 = [System.Text.UTF8Encoding]::new($false, $true)
$repositoryFile = 'packaging/set-android-secrets.ps1'
$localScript = $PSCommandPath

function Read-ExpectedFingerprint {
    if ($FingerprintPath) {
        $source = (Get-Item -LiteralPath $FingerprintPath).FullName
    } else {
        $candidates = @(
            (Join-Path $PSScriptRoot 'android-release-cert.sha256')
            (Join-Path (Split-Path -Parent $PSScriptRoot) '.github/android-release-cert.sha256')
        )
        $source = $candidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
            Select-Object -First 1
    }

    if ($source) {
        $value = [System.IO.File]::ReadAllText($source)
    } else {
        $uri = "https://raw.githubusercontent.com/$Repository/main/.github/android-release-cert.sha256"
        Write-Host "Reading public signing fingerprint from $Repository (main)."
        $tls = [System.Net.ServicePointManager]::SecurityProtocol
        try {
            [System.Net.ServicePointManager]::SecurityProtocol = $tls -bor [System.Net.SecurityProtocolType]::Tls12
            $content = (Invoke-WebRequest -Uri $uri -UseBasicParsing -TimeoutSec 20).Content
            if ($content -is [byte[]]) {
                $value = [System.Text.Encoding]::ASCII.GetString($content)
            } else {
                $value = [string] $content
            }
        } catch {
            throw 'Cannot download the public fingerprint. Supply the trusted file with -FingerprintPath.'
        } finally {
            [System.Net.ServicePointManager]::SecurityProtocol = $tls
        }
    }

    $digest = $value.Trim()
    if ($digest -notmatch '^[0-9a-fA-F]{64}$') {
        throw 'Expected a public fingerprint containing exactly 64 hexadecimal digits.'
    }
    return $digest.ToLowerInvariant()
}

function Test-SigningIdentity([byte[]] $Bytes, [string] $Password, [string] $Expected) {
    $certs = [System.Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
    $flagsType = [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]
    $flags = $flagsType::DefaultKeySet
    if ([System.Enum]::IsDefined($flagsType, 'EphemeralKeySet')) {
        $flags = $flagsType::EphemeralKeySet
    }
    $hash = [System.Security.Cryptography.SHA256]::Create()
    try {
        try {
            $certs.Import($Bytes, $Password, $flags)
        } catch {
            throw 'Cannot open the PKCS12 backup with the supplied keystore password.'
        }
        $signers = @($certs | Where-Object { $_.HasPrivateKey })
        if ($signers.Count -ne 1) {
            throw 'The release backup must contain one signing certificate with its private key.'
        }
        $signer = $signers[0]
        $actual = [BitConverter]::ToString($hash.ComputeHash($signer.RawData)).Replace('-', '').ToLowerInvariant()
        if ($actual -cne $Expected) {
            throw 'Signing certificate SHA-256 does not match the public release fingerprint.'
        }
        # Windows reports the PKCS12 friendly name; some Unix runtimes omit it.
        if ($signer.FriendlyName -and $signer.FriendlyName -cne $aliasName) {
            throw 'The PKCS12 signing alias does not match the release alias.'
        }
    } finally {
        foreach ($certificate in $certs) { $certificate.Reset() }
        $hash.Dispose()
    }
}

# Portable backup helpers. The archive carries the same local-only restore code.
function Initialize-SigningBackupCrypto {
    if (-not ('System.Security.Cryptography.Pkcs.EnvelopedCms' -as [type])) {
        if ($PSVersionTable.PSEdition -eq 'Core') {
            Add-Type -AssemblyName System.Security.Cryptography.Pkcs
        } else {
            Add-Type -AssemblyName System.Security
        }
    }
}

function Get-BackupDigest([byte[]] $Bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-', '').ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Get-BackupSecretNames {
    'ANDROID_KEYSTORE_BASE64', 'ANDROID_KEY_ALIAS', 'ANDROID_STORE_PASSWORD', 'ANDROID_KEY_PASSWORD'
}

function Test-BackupOutputPath([string] $Path) {
    $node = [IO.DirectoryInfo]::new([IO.Path]::GetFullPath($Path))
    while ($null -ne $node) {
        if ($node.Exists -and ($node.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Choose a backup or restore location without symbolic links or junctions.'
        }
        $git = Join-Path $node.FullName '.git'
        if ([IO.Directory]::Exists($git) -or [IO.File]::Exists($git)) {
            throw 'The backup or restore destination is inside a Git working tree.'
        }
        $node = $node.Parent
    }
}

function Protect-BackupDirectory([string] $Path) {
    # Only dedicated backup directories or the freshly created restore directory
    # come here. No private file is created until its parent is owner-only.
    if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
        $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
        $acl = [Security.AccessControl.DirectorySecurity]::new()
        $acl.SetAccessRuleProtection($true, $false)
        $inherit = [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
        $rule = [Security.AccessControl.FileSystemAccessRule]::new($sid, 'FullControl', $inherit, 'None', 'Allow')
        $acl.AddAccessRule($rule)
        Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
    } else {
        & chmod 700 -- $Path
        if ($LASTEXITCODE -ne 0) { throw 'Cannot restrict the backup directory to its owner.' }
    }
}

function Write-NewBackupFile([string] $Path, [byte[]] $Bytes) {
    $file = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $file.Write($Bytes, 0, $Bytes.Length); $file.Flush($true) }
    finally { $file.Dispose() }
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        & chmod 600 -- $Path
        if ($LASTEXITCODE -ne 0) { throw 'Cannot restrict the backup file to its owner.' }
    }
}

function Open-BackupSigner([byte[]] $Keystore, [string] $Password, [string] $Fingerprint) {
    $collection = [Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
    $flags = [Security.Cryptography.X509Certificates.X509KeyStorageFlags]::DefaultKeySet
    if ($PSVersionTable.PSEdition -eq 'Core' -and [Enum]::IsDefined([Security.Cryptography.X509Certificates.X509KeyStorageFlags], 'EphemeralKeySet')) {
        $flags = [Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet
    }
    $ok = $false
    try {
        $collection.Import($Keystore, $Password, $flags)
        $certs = @($collection | Where-Object { $_.HasPrivateKey })
        if ($certs.Count -ne 1 -or (Get-BackupDigest $certs[0].RawData) -cne $Fingerprint) {
            throw 'Unexpected backup certificate.'
        }
        $ok = $true
        return ,$collection
    } finally {
        if (!$ok) { foreach ($cert in $collection) { $cert.Reset() } }
    }
}

function Read-VerifiedBackupValues(
    [byte[]] $Keystore, [byte[]] $Envelope, [byte[]] $PublicFingerprint, [byte[]] $RecoveryFile
) {
    Initialize-SigningBackupCrypto
    $encoding = [Text.UTF8Encoding]::new($false, $true)
    $data = $null
    $certs = $null
    try {
        $key = $encoding.GetString($RecoveryFile) | ConvertFrom-Json
        $fingerprint = $encoding.GetString($PublicFingerprint).Trim()
        if ($key.format -cne 'record-everything-signing-v1' -or $fingerprint -cnotmatch '^[a-f0-9]{64}$' -or
            $key.certificate -cne $fingerprint -or $key.keystoreSha256 -cne (Get-BackupDigest $Keystore) -or
            $key.envelopeSha256 -cne (Get-BackupDigest $Envelope) -or $key.password -isnot [string]) {
            throw 'The recovery file does not match the archive.'
        }
        $certs = Open-BackupSigner $Keystore $key.password $fingerprint
        $message = [Security.Cryptography.Pkcs.EnvelopedCms]::new()
        $message.Decode($Envelope)
        if ($message.ContentEncryptionAlgorithm.Oid.Value -cne '2.16.840.1.101.3.4.1.42' -or
            $message.RecipientInfos.Count -ne 1) { throw 'Unexpected backup encryption format.' }
        $message.Decrypt($message.RecipientInfos[0], $certs)
        $data = $message.ContentInfo.Content
        $json = $encoding.GetString($data) | ConvertFrom-Json
        $names = @(Get-BackupSecretNames)
        if (@($json.PSObject.Properties).Count -ne $names.Count) { throw 'Wrong number of backup values.' }
        $values = [ordered] @{}
        foreach ($name in $names) {
            $property = $json.PSObject.Properties[$name]
            if ($null -eq $property -or $property.Name -cne $name -or $property.Value -isnot [string]) {
                throw 'Incomplete backup values.'
            }
            $values[$name] = $property.Value
        }
        if ($values.ANDROID_STORE_PASSWORD -cne $key.password -or
            $values.ANDROID_KEYSTORE_BASE64 -cne [Convert]::ToBase64String($Keystore)) {
            throw 'Mismatch between the restored inputs and keystore.'
        }
        return $values
    } catch {
        # PowerShell JSON/crypto exceptions may quote their input.
        throw 'Cannot verify or decrypt this signing backup with the supplied recovery file.'
    } finally {
        if ($null -ne $data) { [Array]::Clear($data, 0, $data.Length) }
        if ($null -ne $certs) { foreach ($cert in $certs) { $cert.Reset() } }
    }
}

function Restore-SigningBackupFiles([string] $Directory, [string] $RecoveryKeyPath, [string] $OutputDirectory) {
    $destination = [IO.Path]::GetFullPath($OutputDirectory)
    Test-BackupOutputPath $destination
    if ([IO.File]::Exists($destination) -or [IO.Directory]::Exists($destination)) {
        throw 'Restore into a new directory. The destination already exists.'
    }
    $encoding = [Text.UTF8Encoding]::new($false, $true)
    $raw = [IO.File]::ReadAllBytes((Join-Path $Directory 'record-everything-release.p12'))
    $keyBytes = [IO.File]::ReadAllBytes($RecoveryKeyPath)
    $stage = $null
    try {
        $cms = [IO.File]::ReadAllBytes((Join-Path $Directory 'signing-secrets.p7m'))
        $pin = [IO.File]::ReadAllBytes((Join-Path $Directory 'android-release-cert.sha256'))
        $values = Read-VerifiedBackupValues $raw $cms $pin $keyBytes
        $parent = [IO.Path]::GetDirectoryName($destination)
        [void][IO.Directory]::CreateDirectory($parent)
        $stage = Join-Path $parent ('.restore-' + [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($stage)
        Protect-BackupDirectory $stage
        foreach ($name in (Get-BackupSecretNames)) {
            Write-NewBackupFile (Join-Path $stage "$name.txt") ($encoding.GetBytes($values[$name]))
        }
        Write-NewBackupFile (Join-Path $stage 'record-everything-release.p12') $raw
        Write-NewBackupFile (Join-Path $stage 'keystore-password.txt') ($encoding.GetBytes($values.ANDROID_STORE_PASSWORD))
        [IO.Directory]::Move($stage, $destination)
        $stage = $null
        Write-Host "Recovered four exact signing inputs in $destination."
    } finally {
        [Array]::Clear($raw, 0, $raw.Length)
        [Array]::Clear($keyBytes, 0, $keyBytes.Length)
        if ($stage -and [IO.Directory]::Exists($stage)) { [IO.Directory]::Delete($stage, $true) }
    }
}

function Get-BackupRestoreScript {
    $header = @'
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string] $RecoveryKeyPath,
    [Parameter(Mandatory=$true)][string] $OutputDirectory
)
$ErrorActionPreference = 'Stop'
'@
    $definitions = foreach ($functionName in @(
        'Initialize-SigningBackupCrypto', 'Get-BackupDigest', 'Get-BackupSecretNames',
        'Test-BackupOutputPath', 'Protect-BackupDirectory', 'Write-NewBackupFile',
        'Open-BackupSigner', 'Read-VerifiedBackupValues', 'Restore-SigningBackupFiles'
    )) {
        $body = (Get-Command $functionName -CommandType Function -ErrorAction Stop).Definition
        "function $functionName {" + $body + "}"
    }
    return (@($header) + $definitions +
        'Restore-SigningBackupFiles $PSScriptRoot $RecoveryKeyPath $OutputDirectory') -join "`r`n"
}

function New-VerifiedSigningBackup(
    [System.Collections.IDictionary] $Values, [string] $Fingerprint, [string] $SourceDirectory, [string] $BackupRoot
) {
    Initialize-SigningBackupCrypto
    Add-Type -AssemblyName System.IO.Compression
    $encoding = [Text.UTF8Encoding]::new($false, $true)
    if (!$BackupRoot) {
        $profileDirectory = [Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
        if (!$profileDirectory) { throw 'Cannot determine the local user profile for the backup.' }
        $BackupRoot = Join-Path $profileDirectory '.record-everything-signing-backups'
    }
    $root = [IO.Path]::GetFullPath($BackupRoot)
    Test-BackupOutputPath $root
    $source = [IO.DirectoryInfo]::new($SourceDirectory).FullName.TrimEnd([IO.Path]::DirectorySeparatorChar)
    if ($root.TrimEnd([IO.Path]::DirectorySeparatorChar) -eq $source -or
        $root.StartsWith($source + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Keep the backup outside the original signing directory.'
    }
    $archiveParent = Join-Path $root 'archives'
    $keyParent = Join-Path $root 'recovery-keys'
    # Existing directories named archives or recovery-keys may belong to the
    # user. Adopt only an empty/new layout, then protect our own directories.
    $marker = Join-Path $root '.record-everything-backup-v1'
    Test-BackupOutputPath $archiveParent
    Test-BackupOutputPath $keyParent
    $magic = 'Record Everything signing backups v1'
    if ([IO.File]::Exists($marker)) {
        if ([IO.File]::ReadAllText($marker) -cne $magic) { throw 'Use a new, dedicated backup root.' }
    } else {
        if ([IO.Directory]::Exists($archiveParent) -or [IO.Directory]::Exists($keyParent)) {
            throw 'The selected backup root already contains unrelated archives or recovery-keys directories. Choose a new dedicated backup root.'
        }
        [void][IO.Directory]::CreateDirectory($root)
        Write-NewBackupFile $marker ($encoding.GetBytes($magic))
    }
    foreach ($folder in @($archiveParent, $keyParent)) {
        Test-BackupOutputPath $folder
        [void][IO.Directory]::CreateDirectory($folder)
        Protect-BackupDirectory $folder
    }
    $id = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '-' + [guid]::NewGuid().ToString('N')
    $archiveDirectory = Join-Path $archiveParent $id
    [void][IO.Directory]::CreateDirectory($archiveDirectory)
    $archivePath = Join-Path $archiveDirectory 'android-signing-backup.zip'
    $keyPath = Join-Path $keyParent "$id.key"
    $createdKey = $false
    $finished = $false
    $storeBytes = $null
    $plain = $null
    $keyBytes = $null
    $persistedKey = $null
    $certs = $null
    try {
        Protect-BackupDirectory $archiveDirectory
        $storeBytes = [Convert]::FromBase64String($Values.ANDROID_KEYSTORE_BASE64)
        $certs = Open-BackupSigner $storeBytes $Values.ANDROID_STORE_PASSWORD $Fingerprint
        $signer = @($certs | Where-Object { $_.HasPrivateKey })[0]
        $plain = $encoding.GetBytes(($Values | ConvertTo-Json -Compress))
        $oid = [Security.Cryptography.Oid]::new('2.16.840.1.101.3.4.1.42')
        $algorithm = [Security.Cryptography.Pkcs.AlgorithmIdentifier]::new($oid)
        $content = [Security.Cryptography.Pkcs.ContentInfo]::new($plain)
        $message = [Security.Cryptography.Pkcs.EnvelopedCms]::new($content, $algorithm)
        $message.Encrypt([Security.Cryptography.Pkcs.CmsRecipient]::new($signer))
        $envelope = $message.Encode()
        $restoreScript = $encoding.GetBytes((Get-BackupRestoreScript))
        $archiveFiles = [ordered]@{
            'record-everything-release.p12' = $storeBytes
            'signing-secrets.p7m' = $envelope
            'android-release-cert.sha256' = $encoding.GetBytes($Fingerprint)
            'restore-android-signing.ps1' = $restoreScript
        }
        $key = [ordered]@{
            format='record-everything-signing-v1'; password=$Values.ANDROID_STORE_PASSWORD
            certificate=$Fingerprint; keystoreSha256=(Get-BackupDigest $storeBytes); envelopeSha256=(Get-BackupDigest $envelope)
        }
        $file = [IO.File]::Open($archivePath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $zip = [IO.Compression.ZipArchive]::new($file, [IO.Compression.ZipArchiveMode]::Create, $true)
            try {
                foreach ($name in $archiveFiles.Keys) {
                    $stream = $zip.CreateEntry($name).Open()
                    try { $bytes=$archiveFiles[$name]; $stream.Write($bytes, 0, $bytes.Length) }
                    finally { $stream.Dispose() }
                }
            } finally { $zip.Dispose() }
            $file.Flush($true)
        } finally { $file.Dispose() }
        $key.archiveSha256 = Get-BackupDigest ([IO.File]::ReadAllBytes($archivePath))
        $keyBytes = $encoding.GetBytes(($key | ConvertTo-Json -Compress))
        $createdKey = $true
        Write-NewBackupFile $keyPath $keyBytes

        # Verify files read back from disk, including the copy of the restore program.
        $file = [IO.File]::OpenRead($archivePath)
        try {
            $zip = [IO.Compression.ZipArchive]::new($file, [IO.Compression.ZipArchiveMode]::Read)
            try {
                if ($zip.Entries.Count -ne $archiveFiles.Count) { throw 'Backup ZIP entry count mismatch.' }
                $actual = @{}
                foreach ($name in $archiveFiles.Keys) {
                    $entry = $zip.GetEntry($name)
                    if ($null -eq $entry -or $entry.Length -ne $archiveFiles[$name].Length) { throw 'Incomplete backup archive.' }
                    $stream = $entry.Open()
                    $copy = [IO.MemoryStream]::new()
                    try { $stream.CopyTo($copy); $actual[$name]=$copy.ToArray() }
                    finally { $copy.Dispose(); $stream.Dispose() }
                }
            } finally { $zip.Dispose() }
        } finally { $file.Dispose() }
        if ((Get-BackupDigest $actual['restore-android-signing.ps1']) -cne (Get-BackupDigest $restoreScript)) {
            throw 'Backup restore script verification failed.'
        }
        $persistedKey = [IO.File]::ReadAllBytes($keyPath)
        $recovered = Read-VerifiedBackupValues $actual['record-everything-release.p12'] $actual['signing-secrets.p7m'] $actual['android-release-cert.sha256'] $persistedKey
        foreach ($name in (Get-BackupSecretNames)) {
            if (![string]::Equals($Values[$name], $recovered[$name], [StringComparison]::Ordinal)) {
                throw 'The restored signing inputs do not match the originals.'
            }
        }
        $finished = $true
        return [pscustomobject]@{ ArchivePath=$archivePath; RecoveryKeyPath=$keyPath }
    } catch {
        throw 'Local signing backup failed verification. No remote changes should be made. Choose a private writable backup location and check the signing inputs.'
    } finally {
        foreach ($buffer in @($storeBytes, $plain, $keyBytes, $persistedKey)) {
            if ($null -ne $buffer) { [Array]::Clear($buffer, 0, $buffer.Length) }
        }
        if ($null -ne $certs) { foreach ($cert in $certs) { $cert.Reset() } }
        if (!$finished) {
            if ($createdKey -and [IO.File]::Exists($keyPath)) { [IO.File]::Delete($keyPath) }
            if ([IO.Directory]::Exists($archiveDirectory)) { [IO.Directory]::Delete($archiveDirectory, $true) }
        }
    }
}

# All arguments are fixed tokens or the validated GitHub repository identifier.
# Secrets travel as exact UTF-8 bytes over the child's standard input.
function Invoke-GitHub(
    [string[]] $Tokens, [string] $Step, [string] $InputValue,
    [switch] $PublicOutput, [switch] $AllowNotFound
) {
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $ghPath
    $start.Arguments = $Tokens -join ' '
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = $utf8
    $start.StandardErrorEncoding = $utf8
    if ($start.PSObject.Properties['StandardInputEncoding']) {
        $start.StandardInputEncoding = $utf8
    }
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    $payload = $null
    try {
        [void] $process.Start()
        # Drain both pipes while gh is running. Its output can include diagnostics
        # from locally configured hooks or credential helpers and is never echoed.
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $inputStream = $process.StandardInput.BaseStream
        try {
            if ($PSBoundParameters.ContainsKey('InputValue')) {
                $payload = $utf8.GetBytes($InputValue)
                $inputStream.Write($payload, 0, $payload.Length)
            }
        } finally {
            $inputStream.Close()
        }
        $process.WaitForExit()
        $stdout.Wait()
        $stderr.Wait()
        if ($process.ExitCode -ne 0) {
            if ($AllowNotFound -and $stderr.Result -match '\(HTTP 404\)') { return }
            throw "gh failed during $Step (exit $($process.ExitCode))."
        }
        if ($PublicOutput) { return $stdout.Result }
    } finally {
        if ($payload) { [Array]::Clear($payload, 0, $payload.Length) }
        $process.Dispose()
    }
}

function Get-ScriptDigest([byte[]] $Bytes) {
    $lfText = $utf8.GetString($Bytes).Replace("`r`n", "`n").Replace("`r", "`n")
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        return [BitConverter]::ToString($sha256.ComputeHash($utf8.GetBytes($lfText))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha256.Dispose()
    }
}

function Get-RepositoryJson([string] $Endpoint, [switch] $AllowNotFound) {
    $raw = Invoke-GitHub -Tokens @('api', '--hostname', 'github.com', $Endpoint) -Step 'reading repository metadata' -PublicOutput -AllowNotFound:$AllowNotFound
    if ($null -ne $raw) { return ConvertFrom-Json -InputObject $raw }
}

function Get-DefaultBranch {
    $repo = Get-RepositoryJson "repos/$Repository"
    if ([string]::IsNullOrWhiteSpace($repo.default_branch)) { throw 'Cannot identify the repository default branch.' }
    return $repo.default_branch
}

function Test-RemoteCopy($File, [string] $Digest) {
    if ($File.type -cne 'file' -or $File.path -cne $repositoryFile -or $File.encoding -cne 'base64' -or
        $File.sha -cnotmatch '^[a-f0-9]{40}([a-f0-9]{24})?$' -or !$File.content) {
        throw 'GitHub did not return the expected setup file and blob SHA.'
    }
    $remoteBytes = [Convert]::FromBase64String($File.content)
    if ((Get-ScriptDigest $remoteBytes) -cne $Digest) {
        throw 'The local and remote setup scripts differ. Download the current script and retry.'
    }
}

function Get-CleanupState([string] $Branch, [string] $Digest, [string] $Message) {
    $endpoint = "repos/$Repository/contents/$repositoryFile"
    $ref = [Uri]::EscapeDataString($Branch)
    $file = Get-RepositoryJson ("${endpoint}?ref=" + $ref) -AllowNotFound
    if ($null -ne $file) {
        Test-RemoteCopy $file $Digest
        return @{ Blob = $file.sha; Commit = $null }
    }

    # Recover after an acknowledged deletion followed by a local removal failure,
    # or after GitHub committed the deletion but its HTTP response was lost.
    # An arbitrary 404, or someone else's deletion, is never sufficient.
    $path = [Uri]::EscapeDataString($repositoryFile)
    $history = @(Get-RepositoryJson "repos/$Repository/commits?sha=$ref&path=$path&per_page=1")
    if ($history.Count -ne 1 -or $history[0].sha -cnotmatch '^[a-f0-9]{40}([a-f0-9]{24})?$') {
        throw 'The setup script is absent and its deletion could not be confirmed. Keeping the local copy.'
    }
    $revision = $history[0].sha
    $commit = Get-RepositoryJson "repos/$Repository/commits/$revision"
    $files = @($commit.files)
    $parents = @($commit.parents)
    if ($commit.sha -cne $revision -or $commit.commit.message -cne $Message -or $files.Count -ne 1 -or
        $files[0].filename -cne $repositoryFile -or $files[0].status -cne 'removed' -or
        $parents.Count -ne 1 -or $parents[0].sha -cnotmatch '^[a-f0-9]{40}([a-f0-9]{24})?$') {
        throw 'The latest change to the missing script is not its expected cleanup commit. Keeping the local copy.'
    }
    $previous = Get-RepositoryJson ("${endpoint}?ref=" + $parents[0].sha)
    Test-RemoteCopy $previous $Digest
    if ($previous.sha -cne $files[0].sha) { throw 'The deleted blob did not match its parent revision.' }
    return @{ Blob = $null; Commit = $revision }
}

function Remove-RemoteCopy([string] $Branch, [string] $Digest, [string] $Message, $State) {
    if ((Get-DefaultBranch) -cne $Branch) { throw 'The default branch changed during setup. Keeping the local copy.' }
    if ($State.Commit) {
        # A file restored to the branch during this retry must not be deleted.
        $confirmed = Get-CleanupState $Branch $Digest $Message
        if ($confirmed.Commit -cne $State.Commit) { throw 'The remote script changed during cleanup. Keeping the local copy.' }
        return $confirmed.Commit
    }
    $body = @{ message = $Message; sha = $State.Blob; branch = $Branch } | ConvertTo-Json -Compress
    $raw = Invoke-GitHub -Tokens @('api', '--hostname', 'github.com', '--method', 'DELETE', '--input', '-', "repos/$Repository/contents/$repositoryFile") -Step 'committing deletion of the setup script' -InputValue $body -PublicOutput
    $reply = ConvertFrom-Json -InputObject $raw
    if ($reply.commit.sha -cnotmatch '^[a-f0-9]{40}([a-f0-9]{24})?$' -or
        !$reply.PSObject.Properties['content'] -or $null -ne $reply.content) {
        throw 'GitHub did not confirm the deletion commit. Keeping the local copy.'
    }
    return $reply.commit.sha
}

$keystore = $null
try {
    $expected = Read-ExpectedFingerprint
    $directory = (Get-Item -LiteralPath $SigningDirectory).FullName
    $keystore = [System.IO.File]::ReadAllBytes((Join-Path $directory "$aliasName.p12"))
    $password = [System.IO.File]::ReadAllText((Join-Path $directory 'keystore-password.txt'), $utf8)
    # Accept one optional file line ending, retaining significant spaces.
    $password = $password -replace '(?:\r\n|\r|\n)\z', ''
    if (!$password.Length -or $password -match '[\x00\r\n]') {
        throw 'The password file must contain one nonempty line.'
    }

    Test-SigningIdentity -Bytes $keystore -Password $password -Expected $expected
    Write-Host "Verified release certificate SHA-256 $expected."
    if ($VerifyOnly) {
        Write-Host 'Verification complete. GitHub secrets were not modified.'
        return
    }

    $ghPath = (Get-Command gh -CommandType Application | Select-Object -First 1).Source
    Invoke-GitHub -Tokens @('auth', 'status', '--hostname', 'github.com') -Step 'GitHub authentication'
    Invoke-GitHub -Tokens @('api', '--hostname', 'github.com', '--silent', "repos/$Repository/actions/secrets/public-key") -Step "Actions secrets access for $Repository"

    $digest = Get-ScriptDigest ([System.IO.File]::ReadAllBytes($localScript))
    $branch = Get-DefaultBranch
    $message = "Remove one-time Android signing setup ($digest)"
    $cleanup = Get-CleanupState $branch $digest $message

    $values = [ordered] @{
        ANDROID_KEYSTORE_BASE64 = [Convert]::ToBase64String($keystore)
        ANDROID_KEY_ALIAS = $aliasName
        ANDROID_STORE_PASSWORD = $password
        ANDROID_KEY_PASSWORD = $password
    }
    $backup = New-VerifiedSigningBackup -Values $values -Fingerprint $expected -SourceDirectory $directory -BackupRoot $BackupRoot
    Write-Host "Verified backup archive: $($backup.ArchivePath)"
    Write-Host "Recovery key file: $($backup.RecoveryKeyPath)"

    foreach ($name in $values.Keys) {
        Invoke-GitHub -Tokens @('secret', 'set', $name, '--repo', "github.com/$Repository") -Step "setting $name" -InputValue $values[$name]
        Write-Host "Configured $name."
    }
    $commit = Remove-RemoteCopy $branch $digest $message $cleanup
    Write-Host "Configured four secrets and confirmed cleanup commit $commit on $Repository ($branch)."
    if (Test-Path -LiteralPath $localScript -PathType Leaf) {
        if ((Get-ScriptDigest ([System.IO.File]::ReadAllBytes($localScript))) -cne $digest) {
            throw 'The local script was replaced while setup was running. Keeping the replacement.'
        }
        Remove-Item -LiteralPath $localScript -Force -ErrorAction Stop
    }
    Write-Host 'Removed the executed local setup script.'
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
} finally {
    if ($keystore) { [Array]::Clear($keystore, 0, $keystore.Length) }
}
