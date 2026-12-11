$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../windows/setup/UnattendedCredentials.ps1')
$temp = Join-Path $PSScriptRoot ('.test-unattended-' + [guid]::NewGuid().ToString('N') + '.cms')
$valid = $null
$wrong = $null

function Assert-RejectedCredential {
    param($Target, $Certificate)
    $rejected = $false
    try { $null = Read-EkispertUnattendedCredential $temp $Target $Certificate }
    catch { $rejected = $true }
    if (!$rejected) { throw 'Invalid credential was accepted.' }
}

try {
    $certificateArgs = @{
        Type='DocumentEncryptionCert'; KeyAlgorithm='RSA'; KeyLength=2048
        KeyExportPolicy='NonExportable'; CertStoreLocation='Cert:\CurrentUser\My'
    }
    $valid = New-SelfSignedCertificate @certificateArgs -Subject "CN=Ekispert test $([guid]::NewGuid())"
    $wrong = New-SelfSignedCertificate @certificateArgs -Subject "CN=Ekispert test $([guid]::NewGuid())"
    $target = [pscustomobject]@{Host='ekispert.example.invalid';Port=22;User='deploy';Fingerprint=('SHA256:' + 'A'*43)}
    $data = @{
        Schema=1; Host=$target.Host; Port=$target.Port; User=$target.User; Fingerprint=$target.Fingerprint
        Expires=[datetimeoffset]::UtcNow.AddMinutes(10).ToString('O')
        UserPassword=[guid]::NewGuid().ToString(); RootPassword=[guid]::NewGuid().ToString()
    }
    $data | ConvertTo-Json -Compress | Protect-CmsMessage -To $valid -OutFile $temp
    $result = Read-EkispertUnattendedCredential $temp $target $valid
    if ($result.UserPassword -cne $data.UserPassword -or $result.RootPassword -cne $data.RootPassword) {
        throw 'Credential roundtrip failed.'
    }
    Assert-RejectedCredential $target $wrong
    $differentServer = [pscustomobject]@{Host='other.example.invalid';Port=22;User='deploy';Fingerprint=$target.Fingerprint}
    Assert-RejectedCredential $differentServer $valid
    $data.Expires = [datetimeoffset]::UtcNow.AddMinutes(-1).ToString('O')
    $data | ConvertTo-Json -Compress | Protect-CmsMessage -To $valid -OutFile $temp
    Assert-RejectedCredential $target $valid
    'Credential encryption, wrong key, wrong target and expiry: PASS'
}
finally {
    if ($valid) { Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($valid.Thumbprint)" }
    if ($wrong) { Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($wrong.Thumbprint)" }
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp }
}
