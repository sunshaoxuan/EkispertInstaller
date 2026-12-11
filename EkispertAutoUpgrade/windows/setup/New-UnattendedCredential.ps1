# Run at the packaging desk, never as part of the customer's Setup.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ConfigurationPath,
    [Parameter(Mandatory)][string]$PublicCertificatePath,
    [Parameter(Mandatory)][string]$OutputPath,
    [ValidateRange(1, 168)][int]$ValidHours = 24
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'UnattendedCredentials.ps1')
if (Test-Path -LiteralPath $OutputPath) { throw 'The encrypted credential output already exists.' }
$target = Get-EkispertCredentialBinding (Get-Content -LiteralPath $ConfigurationPath -Raw | ConvertFrom-Json)
$recipient = [Security.Cryptography.X509Certificates.X509Certificate2]::new(
    (Resolve-Path -LiteralPath $PublicCertificatePath).Path)
$userSecret = $null
$rootSecret = $null
$record = $null
try {
    $userSecret = Read-Host -AsSecureString 'SSH password for the ordinary Linux account'
    $rootSecret = Read-Host -AsSecureString 'Linux root password for su'
    $record = [ordered]@{
        Schema = 1; Host = $target.Host; Port = $target.Port; User = $target.User
        Fingerprint = $target.Fingerprint; Expires = [DateTimeOffset]::UtcNow.AddHours($ValidHours).ToString('O')
        UserPassword = [Net.NetworkCredential]::new('', $userSecret).Password
        RootPassword = [Net.NetworkCredential]::new('', $rootSecret).Password
    }
    foreach ($value in $record.UserPassword, $record.RootPassword) {
        if (!$value.Length -or $value -match '[\x00-\x1F\x7F]') { throw 'Passwords must be non-empty and contain no terminal control characters.' }
    }
    $record | ConvertTo-Json -Compress | Protect-CmsMessage -To $recipient -OutFile $OutputPath
    'Encrypted credential created.'
}
finally {
    if ($record) { $record.Clear() }
    if ($userSecret) { $userSecret.Dispose() }
    if ($rootSecret) { $rootSecret.Dispose() }
    $recipient.Dispose()
}
