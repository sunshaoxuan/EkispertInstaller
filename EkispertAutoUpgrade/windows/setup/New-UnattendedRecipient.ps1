# Run once on the intended Windows installation computer as an administrator.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$PublicCertificatePath)

$ErrorActionPreference = 'Stop'
if (Test-Path -LiteralPath $PublicCertificatePath) { throw 'The certificate output already exists.' }
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Open PowerShell as a Windows administrator before creating the machine certificate.'
}

$parameters = @{
    Type = 'DocumentEncryptionCert'
    Provider = 'Microsoft Software Key Storage Provider'
    KeyProtection = 'None'
    KeyAlgorithm = 'RSA'
    KeyLength = 3072
    KeyExportPolicy = 'NonExportable'
    CertStoreLocation = 'Cert:\LocalMachine\My'
    Subject = "CN=Ekispert Unattended Setup $env:COMPUTERNAME"
    NotAfter = (Get-Date).AddYears(1)
}
try {
    $certificate = New-SelfSignedCertificate @parameters
}
catch {
    if ($_.Exception.HResult -eq -2146434962 -or $_.Exception.Message -match '(?i)0x8010006e|SCARD_W_CANCELLED_BY_USER') {
        throw 'Windows certificate enrollment returned 0x8010006E with the software provider specified. Check the destination Windows certificate provider policy.'
    }
    throw
}
Export-Certificate -Cert $certificate -FilePath $PublicCertificatePath | Out-Null
"Public recipient certificate exported. Thumbprint: $($certificate.Thumbprint)"
