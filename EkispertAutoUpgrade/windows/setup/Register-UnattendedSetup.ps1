[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ConfigurationPath,
    [Parameter(Mandatory)][string]$EncryptedCredentialPath,
    [Parameter(Mandatory)][string]$LaunchUser
)

$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Windows administrator authorization is required to prepare the one-click launcher.'
}
. (Join-Path $PSScriptRoot 'UnattendedCredentials.ps1')
$source = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$parent = Join-Path $env:ProgramFiles 'EkispertAutoUpgrade'
$deployment = Join-Path $parent 'deployment'
$engine = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
if (!(Test-Path -LiteralPath $engine -PathType Leaf) -or (Test-Path -LiteralPath $parent)) {
    throw 'Prepare a clean Windows endpoint with the PowerShell 7 MSI installation.'
}
$engineVersion = & $engine -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()'
if ($LASTEXITCODE -or [version]$engineVersion -lt [version]'7.4') {
    throw 'The unattended deployment requires PowerShell 7.4 or newer.'
}
$operator = [Security.Principal.NTAccount]::new($LaunchUser).Translate([Security.Principal.SecurityIdentifier])
if ($operator.Value -in @('S-1-1-0','S-1-5-11','S-1-5-32-545')) {
    throw 'Specify the authorized Windows installation user, rather than a broad group.'
}
$config = Get-Content -LiteralPath $ConfigurationPath -Raw | ConvertFrom-Json -AsHashtable
$template = Get-Content -LiteralPath (Join-Path $source 'EkispertAutoUpgrade.config.json') -Raw | ConvertFrom-Json -AsHashtable
if (@($config.Keys | Where-Object { $_ -cnotin $template.Keys }).Count -gt 0 -or
    $config.モード -notin @('Web','フォルダー') -or !$config.監視フォルダー -or
    $config.上書き設定 -or $config.リモート受信フォルダー -cne '/opt/ekispert-auto-upgrade/inbox') {
    throw 'Provide a complete, approved, fresh-install configuration without password fields.'
}
$target = Get-EkispertCredentialBinding $config
$probe = Read-EkispertUnattendedCredential $EncryptedCredentialPath $target
$probe.UserPassword = $null
$probe.RootPassword = $null
$config.基本フォルダー = Join-Path $parent 'state'
$config.秘密鍵パス = ''

$scheduler = New-Object -ComObject 'Schedule.Service'
$scheduler.Connect()
$folder = $scheduler.GetFolder('\')
$taskName = 'EkispertAutoUpgrade-Setup'
if (@($folder.GetTasks(1) | Where-Object Name -EQ $taskName).Count -gt 0) {
    throw 'A prepared Ekispert Setup task already exists.'
}

function Set-EkispertPreparedAcl {
    param([string]$Path, [switch]$CredentialFile)
    $inheritance = [Security.AccessControl.InheritanceFlags]::None
    if ($CredentialFile) { $acl = [Security.AccessControl.FileSecurity]::new() }
    else {
        $acl = [Security.AccessControl.DirectorySecurity]::new()
        $inheritance = [Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    }
    $admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    $system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in $system, $admins) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl',$inheritance,'None','Allow'))
    }
    if (!$CredentialFile) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($operator,'ReadAndExecute',$inheritance,'None','Allow'))
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

[void](New-Item -ItemType Directory -Path $parent)
Set-EkispertPreparedAcl $parent
[void](New-Item -ItemType Directory -Path $deployment)
foreach ($record in Get-Content -LiteralPath (Join-Path $source 'SHA256SUMS.txt') -Encoding utf8) {
    if ($record -notmatch '^([a-f0-9]{64})  ([^\\:]+)$') { throw 'Invalid distribution manifest.' }
    $hash = $Matches[1]
    $member = $Matches[2]
    if ($member.Split('/') -contains '..' -or $member.StartsWith('/') -or $member -match '[*?]') {
        throw 'Distribution path escapes the approved release directory.'
    }
    $original = Join-Path $source $member
    $destination = Join-Path $deployment $member
    [void][IO.Directory]::CreateDirectory((Split-Path $destination -Parent))
    Copy-Item -LiteralPath $original -Destination $destination
    if ((Get-FileHash -LiteralPath $destination).Hash -ne $hash) { throw "Distribution file mismatch: $member" }
}
$config | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $deployment 'EkispertAutoUpgrade.config.json') -Encoding utf8
$credential = Join-Path $deployment 'unattended.cms'
Copy-Item -LiteralPath $EncryptedCredentialPath -Destination $credential
Set-EkispertPreparedAcl $credential -CredentialFile

$task = $scheduler.NewTask(0)
$task.RegistrationInfo.Description = 'Run the fixed, prepared Ekispert installation once.'
$task.Principal.UserId = 'SYSTEM'
$task.Principal.LogonType = 5
$task.Principal.RunLevel = 1
$task.Settings.ExecutionTimeLimit = 'PT25M'
$task.Settings.DisallowStartIfOnBatteries = $false
$task.Settings.StopIfGoingOnBatteries = $false
$task.Settings.MultipleInstances = 2
$action = $task.Actions.Create(0)
$action.Path = $engine
$action.WorkingDirectory = $deployment
$runner = Join-Path $deployment 'windows\setup\Run-UnattendedSetup.ps1'
$action.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$runner`""
$sddl = "D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;GRGX;;;$($operator.Value))"
[void]$folder.RegisterTaskDefinition($taskName,$task,2,'SYSTEM',$null,5,$sddl)
"Prepared. The customer can double-click $(Join-Path $deployment 'Setup-EkispertAutoUpgrade.cmd')."
