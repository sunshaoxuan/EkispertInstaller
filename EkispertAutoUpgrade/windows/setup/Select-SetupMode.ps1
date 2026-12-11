$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$form = [Windows.Forms.Form]::new()
$form.Text = '駅すぱあと 自動更新ツール セットアップ'
$form.StartPosition = [Windows.Forms.FormStartPosition]::CenterScreen
$form.FormBorderStyle = [Windows.Forms.FormBorderStyle]::FixedDialog
$form.AutoScaleMode = [Windows.Forms.AutoScaleMode]::Dpi
$form.AutoScaleDimensions = [Drawing.SizeF]::new(96, 96)
$form.ClientSize = [Drawing.Size]::new(490, 348)
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.BackColor = [Drawing.SystemColors]::Window
$form.Font = [Drawing.Font]::new('Meiryo UI', 10)

function Add-SetupLabel {
    param([string]$Text, [int]$Top, [int]$Height)
    $label = [Windows.Forms.Label]::new()
    $label.Text = $Text
    $label.SetBounds(24, $Top, 442, $Height)
    $form.Controls.Add($label)
    $label
}
function Add-SetupButton {
    param([string]$Text, [Windows.Forms.DialogResult]$Result, [int]$Left, [int]$Top, [int]$Width)
    $button = [Windows.Forms.Button]::new()
    $button.Text = $Text
    $button.DialogResult = $Result
    $button.SetBounds($Left, $Top, $Width, 44)
    $form.Controls.Add($button)
    $button
}

$heading = Add-SetupLabel '導入方法を選択してください' 22 35
$heading.Font = [Drawing.Font]::new($form.Font.FontFamily, 15, [Drawing.FontStyle]::Bold)
$linux = Add-SetupButton 'Linux のみ導入' OK 24 66 442
$null = Add-SetupLabel "Linux に本体と Web 管理画面を導入します。`nWindows の管理者権限は不要です。" 118 46
$full = Add-SetupButton '完全導入' Yes 24 172 442
$null = Add-SetupLabel "Windows の定期送信と Linux の導入を設定します。`nWindows の管理者権限が必要です。" 224 46
$cancel = Add-SetupButton 'キャンセル' Cancel 354 280 112
$form.CancelButton = $cancel
$form.ActiveControl = $linux
$linux.TabIndex = 0
$full.TabIndex = 1
$cancel.TabIndex = 2

try {
    $selection = $form.ShowDialog()
} finally {
    $form.Dispose()
}

$bundle = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$config = Join-Path $bundle 'EkispertAutoUpgrade.config.json'
if ($selection -eq [Windows.Forms.DialogResult]::OK) {
    $global:LASTEXITCODE = 0
    & (Join-Path $bundle 'windows/linux-only/Install-LinuxOnly.ps1') -LinuxOnly -SettingFile $config
    exit $LASTEXITCODE
}
if ($selection -ne [Windows.Forms.DialogResult]::Yes) { exit 0 }

$installer = Join-Path $PSScriptRoot 'Install-EkispertAutoUpgrade.ps1'
$user = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if ($user.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $global:LASTEXITCODE = 0
    & $installer -SettingFile $config
    exit $LASTEXITCODE
}

$arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $installer),
    '-SettingFile', ('"{0}"' -f $config))
try {
    $process = Start-Process -FilePath (Join-Path $PSHOME 'pwsh.exe') -ArgumentList $arguments -Verb RunAs -Wait -PassThru
    exit $process.ExitCode
} catch {
    $failure = $_.Exception.GetBaseException()
    if ($failure -is [ComponentModel.Win32Exception] -and $failure.NativeErrorCode -eq 1223) { exit 0 }
    Write-Error '完全導入を開始できませんでした。Windows の管理者権限を確認してください。'
}
