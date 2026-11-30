#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string] $SigningDirectory,

    [string] $FingerprintPath,

    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9][A-Za-z0-9._-]*$')]
    [string] $Repository = 'suyh1/record-everything',

    [switch] $VerifyOnly
)

$ErrorActionPreference = 'Stop'
$aliasName = 'record-everything-release'
$utf8 = [System.Text.UTF8Encoding]::new($false, $true)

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

# All arguments are fixed tokens or the validated GitHub repository identifier.
# Secrets travel as exact UTF-8 bytes over the child's standard input.
function Invoke-GitHub([string[]] $Tokens, [string] $Step, [string] $InputValue) {
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $ghPath
    $start.Arguments = $Tokens -join ' '
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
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
            throw "gh failed during $Step (exit $($process.ExitCode))."
        }
    } finally {
        if ($payload) { [Array]::Clear($payload, 0, $payload.Length) }
        $process.Dispose()
    }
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

    $values = [ordered] @{
        ANDROID_KEYSTORE_BASE64 = [Convert]::ToBase64String($keystore)
        ANDROID_KEY_ALIAS = $aliasName
        ANDROID_STORE_PASSWORD = $password
        ANDROID_KEY_PASSWORD = $password
    }
    foreach ($name in $values.Keys) {
        Invoke-GitHub -Tokens @('secret', 'set', $name, '--repo', "github.com/$Repository") -Step "setting $name" -InputValue $values[$name]
        Write-Host "Configured $name."
    }
    Write-Host "Configured all four Android signing secrets for $Repository."
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
} finally {
    if ($keystore) { [Array]::Clear($keystore, 0, $keystore.Length) }
}
