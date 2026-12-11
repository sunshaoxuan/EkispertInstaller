. (Join-Path $PSScriptRoot 'UnattendedCredentials.ps1')

function New-EkispertUnattendedSession {
    param($Target, [string]$CredentialPath, [string]$KnownHostsPath)
    Import-EkispertUnattendedSsh
    $envelope = Read-EkispertUnattendedCredential $CredentialPath $Target
    $keyType = ((Get-Content -LiteralPath $KnownHostsPath -TotalCount 1) -split '\s+')[1]
    Remove-Item -LiteralPath $CredentialPath -ErrorAction Stop
    try {
        $ssh = [Ekispert.Setup.UnattendedSsh]::new($Target.Host, $Target.Port, $Target.User,
            $envelope.UserPassword, $keyType, $Target.Fingerprint)
        [pscustomobject]@{ Connection = $ssh; RootPassword = $envelope.RootPassword }
    }
    catch { throw 'SSH authentication failed. Check the prepared credential, pinned host and authentication policy.' }
    finally {
        $envelope.UserPassword = $null
        $envelope.RootPassword = $null
    }
}

function Invoke-EkispertUnattendedBootstrap {
    param($Session, $Target, [string]$RemoteDirectory, [string]$UserKey,
        [string]$KnownHostsPath, [string]$RunTime, [AllowEmptyString()][string]$WebHost,
        [bool]$WebAuto, [bool]$WebUpload, [string]$Root, [string]$WorkDirectory)

    $vendor = 'exp-web-service-20261201_4939-linux_x86_64.tar.gz'
    $vendorHash = 'a35b6b5b47e4cfcd00e42a351c75044752561ab548e61d4ad8c2fc9fc98a92ea'
    $package = Join-Path $Root "packages/$vendor"
    if ((Get-FileHash -LiteralPath $package).Hash -ne $vendorHash) {
        throw 'The bundled official package failed verification.'
    }
    $archive = Join-Path $WorkDirectory ([guid]::NewGuid().ToString('N') + '.tar')
    try {
        $inputs = @('-C', "$Root/linux", 'bootstrap.sh', 'ekispert-update.sh',
            'install-web-service.sh', 'web', '-C', $Root, 'README.md', 'UPDATELOG.txt',
            '本番導入チェックリスト.txt', 'docs')
        & "$env:SystemRoot\System32\tar.exe" -cf $archive @inputs
        if ($LASTEXITCODE) { throw 'Could not build the verified Linux transfer archive.' }
        $archiveHash = (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant()
        $scpCommon = @('-i', $UserKey, '-P', $Target.Port, '-o', "UserKnownHostsFile=$KnownHostsPath",
            '-o', 'StrictHostKeyChecking=yes', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=15')
        $server = if ($Target.Host.Contains(':')) { "[$($Target.Host)]" } else { $Target.Host }
        $destination = "$($Target.User)@${server}:$RemoteDirectory"
        & "$env:SystemRoot\System32\OpenSSH\scp.exe" @scpCommon $archive "$destination/tool.tar"
        if ($LASTEXITCODE) { throw 'Could not transfer the Linux installer.' }
        & "$env:SystemRoot\System32\OpenSSH\scp.exe" @scpCommon $package "$destination/$vendor"
        if ($LASTEXITCODE) { throw 'Could not transfer the bundled official package.' }

        $arguments = @($RemoteDirectory, $Target.User, $archiveHash, $vendor, $vendorHash,
            $RunTime, $WebHost, $(if ($WebAuto) { 'yes' } else { 'no' }), $(if ($WebUpload) { 'yes' } else { 'no' }))
        $quoted = ($arguments | ForEach-Object {
            if ($_.Contains("'")) { throw 'Invalid Linux deployment argument.' }
            "'$_'"
        }) -join ' '
        $script = [IO.File]::ReadAllText((Join-Path $Root 'linux/install-unattended.sh')).Replace("`r`n", "`n")
        $Session.Connection.RunSuCommand($Session.RootPassword, "set -- $quoted`n$script")
    }
    finally { Remove-Item -LiteralPath $archive -ErrorAction SilentlyContinue }
}
