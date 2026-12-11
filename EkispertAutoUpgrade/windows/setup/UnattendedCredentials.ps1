function Get-EkispertCredentialBinding {
    param($Config)
    $target = [ordered]@{
        Host = [string]$Config.Linuxホスト
        Port = [int]$Config.Sshポート
        User = [string]$Config.Ssh利用者
        Fingerprint = [string]$Config.ホスト鍵指紋
    }
    if ($target.Host -notmatch '^[A-Za-z0-9][A-Za-z0-9.:-]{0,252}$' -or
        $target.Port -lt 1 -or $target.Port -gt 65535 -or
        $target.User -cnotmatch '^[a-z_][a-z0-9_-]{0,31}$' -or $target.User -ceq 'root' -or
        $target.Fingerprint -cnotmatch '^SHA256:[A-Za-z0-9+/]{43}$') {
        throw 'Unattended configuration requires a host, valid SSH port, ordinary login and verified SHA256 host fingerprint.'
    }
    [pscustomobject]$target
}

function Read-EkispertUnattendedCredential {
    param([string]$Path, $Target, [Security.Cryptography.X509Certificates.X509Certificate2[]]$Recipient)
    try {
        if (!$Recipient) {
            $Recipient = @(Get-ChildItem -LiteralPath Cert:\LocalMachine\My |
                Where-Object { $_.HasPrivateKey -and $_.Subject -ceq "CN=Ekispert Unattended Setup $env:COMPUTERNAME" })
        }
        if (!$Recipient) { throw 'No prepared LocalMachine recipient.' }
        $pem = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Path).Path).Trim()
        if ($pem -cnotmatch '\A-----BEGIN CMS-----\s+([A-Za-z0-9+/=\s]+)-----END CMS-----\z') {
            throw 'Unsupported CMS file.'
        }
        $encoded = [Convert]::FromBase64String($Matches[1])
        $clearText = $null
        foreach ($certificate in $Recipient) {
            $key = [Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($certificate)
            if (!$key) { continue }
            try {
                $message = [Security.Cryptography.Pkcs.EnvelopedCms]::new()
                $message.Decode($encoded)
                if ($message.RecipientInfos.Count -ne 1) { throw 'Expected one CMS recipient.' }
                $message.Decrypt($message.RecipientInfos[0], $key)
                $clearText = [Text.Encoding]::UTF8.GetString($message.ContentInfo.Content)
                break
            }
            catch [Security.Cryptography.CryptographicException] { }
            finally { $key.Dispose() }
        }
        if ($null -eq $clearText) { throw 'No prepared key could decrypt the credential.' }
        $credential = $clearText | ConvertFrom-Json -ErrorAction Stop
        $expires = [datetimeoffset]$credential.Expires
        if ($credential.Schema -ne 1 -or $expires -le [datetimeoffset]::UtcNow -or
            $credential.Host -cne $Target.Host -or $credential.Port -ne $Target.Port -or
            $credential.User -cne $Target.User -or $credential.Fingerprint -cne $Target.Fingerprint) {
            throw 'Invalid credential binding.'
        }
        foreach ($value in $credential.UserPassword, $credential.RootPassword) {
            if ($value -isnot [string] -or !$value.Length -or $value -match '[\x00-\x1F\x7F]') {
                throw 'Invalid password format.'
            }
        }
        $credential
    }
    catch { throw 'The encrypted credential cannot be opened, is expired, or does not match this server.' }
}

function Import-EkispertUnattendedSsh {
    if ('Ekispert.Setup.UnattendedSsh' -as [type]) { return }
    $library = Join-Path $PSScriptRoot 'ssh'
    $context = [Runtime.Loader.AssemblyLoadContext]::Default
    foreach ($file in 'Microsoft.Extensions.DependencyInjection.Abstractions.dll',
        'Microsoft.Extensions.Logging.Abstractions.dll','BouncyCastle.Cryptography.dll','Renci.SshNet.dll') {
        $path = Join-Path $library $file
        $identity = [Reflection.AssemblyName]::GetAssemblyName($path)
        if (![AppDomain]::CurrentDomain.GetAssemblies().Where({ $_.GetName().Name -eq $identity.Name }).Count) {
            [void]$context.LoadFromAssemblyPath($path)
        }
    }
    $references = @(Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' |
        Select-Object -ExpandProperty FullName)
    $references += Join-Path $library 'Renci.SshNet.dll'
    $parameters = @{
        Path = (Join-Path $PSScriptRoot 'UnattendedSsh.cs')
        ReferencedAssemblies = $references
        CompilerOptions = '/nowarn:1701'
        ErrorAction = 'Stop'
    }
    Add-Type @parameters
}
