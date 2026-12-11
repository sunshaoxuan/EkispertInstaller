[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$deployment = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$credential = Join-Path $deployment 'unattended.cms'
$status = Join-Path $deployment 'setup-status.txt'
if (([Security.Principal.WindowsIdentity]::GetCurrent()).User.Value -ne 'S-1-5-18') {
    throw 'Run the prepared Setup launcher to start the authorized installation task.'
}
if (!(Test-Path -LiteralPath $credential -PathType Leaf)) {
    if (!(Test-Path -LiteralPath $status -PathType Leaf)) {
        Set-Content -LiteralPath $status -Value 'No prepared credential is available.'
    }
    exit 1
}
$env:Path = "$PSHOME;$env:SystemRoot\System32;$env:SystemRoot\System32\OpenSSH;$env:SystemRoot"
Set-Content -LiteralPath $status -Value 'Installation is running.'
try {
    & (Join-Path $PSScriptRoot 'Install-EkispertAutoUpgrade.ps1') -SettingFile (Join-Path $deployment 'EkispertAutoUpgrade.config.json') -UnattendedCredential $credential *>> (Join-Path $deployment 'setup.log')
    Set-Content -LiteralPath $status -Value 'Installation succeeded. Ekispert and its startup settings have been verified.'
    exit 0
}
catch {
    $_.Exception.Message | Add-Content -LiteralPath (Join-Path $deployment 'setup.log')
    Set-Content -LiteralPath $status -Value 'Installation failed. The deployment administrator can inspect setup.log.'
    exit 1
}
