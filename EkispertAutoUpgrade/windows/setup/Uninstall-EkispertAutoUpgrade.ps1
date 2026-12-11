[CmdletBinding()]
param(
    [string]$基本フォルダー = 'C:\ProgramData\EkispertAutoUpgrade',
    [string]$設定ファイル,
    [switch]$駅すぱあと本体も削除,
    [switch]$完全削除,
    [Alias('RemoveSshKey')]
    [switch]$SSH公開鍵も削除
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$UTF8エンコーディング = [Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $UTF8エンコーディング
[Console]::OutputEncoding = $UTF8エンコーディング
$OutputEncoding = $UTF8エンコーディング
$配布ルート = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))

function 管理者を確認する {
    if ($PSVersionTable.PSVersion.Major -lt 7) { throw 'PowerShell 7 以上で実行してください。' }
    $ID = [Security.Principal.WindowsIdentity]::GetCurrent()
    $利用者 = [Security.Principal.WindowsPrincipal]::new($ID)
    if (-not $利用者.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'このスクリプトは管理者として起動した PowerShell 7 で実行してください。' }
}

function 記録する {
    param([string]$レベル, [string]$内容)
    $ログフォルダー = Join-Path $基本フォルダー 'logs'
    New-Item -ItemType Directory -Force -Path $ログフォルダー | Out-Null
    $行 = '{0} [{1}] [削除] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $レベル, $内容
    Add-Content -LiteralPath (Join-Path $ログフォルダー ((Get-Date).ToString('yyyy-MM') + '.log')) -Value $行 -Encoding utf8
    Write-Host $行
}

function Root命令を作成する {
    param([ValidateSet('sudo', 'su')][string]$方式, [string]$命令)
    $命令Base64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($命令))
    if ($方式 -eq 'sudo') { return "printf '%s' '$命令Base64' | base64 -d | sudo -n bash" }
    return "su - root -c `"printf '%s' '$命令Base64' | base64 -d | bash`" </dev/null"
}

管理者を確認する
$基本フォルダー = [IO.Path]::GetFullPath($基本フォルダー)
if ([string]::IsNullOrWhiteSpace($設定ファイル)) { $設定ファイル = Join-Path $基本フォルダー 'config\settings.json' }
if (-not (Test-Path -LiteralPath $設定ファイル -PathType Leaf)) { throw "導入設定が見つかりません: $設定ファイル" }
$設定 = Get-Content -LiteralPath $設定ファイル -Raw -Encoding utf8 | ConvertFrom-Json
foreach ($項目 in @('Linuxホスト', 'Sshポート', 'Ssh利用者', '秘密鍵パス', '既知鍵パス')) {
    if ([string]::IsNullOrWhiteSpace([string]$設定.$項目)) { throw "導入設定の $項目 が不足しています。" }
}
$Windowsタスク名 = if ($設定.PSObject.Properties.Name -contains 'Windowsタスク名' -and -not [string]::IsNullOrWhiteSpace([string]$設定.Windowsタスク名)) { [string]$設定.Windowsタスク名 } else { 'EkispertAutoUpgrade-Upload' }
if ($設定.PSObject.Properties.Name -contains 'Linux提権方式' -and $設定.Linux提権方式 -eq 'inbox') {
    throw '無人導入の削除には Linux 管理者の操作が必要です。無人導入手順書の削除手順を参照してください。'
}
$Windowsタスク = Get-ScheduledTask -TaskName $Windowsタスク名 -ErrorAction SilentlyContinue
if ($null -ne $Windowsタスク -and $Windowsタスク.State -eq 'Running') { throw 'Windows の送信タスクが実行中です。完了後に削除を実行してください。' }
if ($null -ne $Windowsタスク) { Disable-ScheduledTask -TaskName $Windowsタスク名 | Out-Null }
foreach ($コマンド in @('ssh.exe', 'scp.exe')) { if (-not (Get-Command $コマンド -ErrorAction SilentlyContinue)) { throw "OpenSSH の $コマンド が見つかりません。" } }

$公開鍵Blob = $null
if ($SSH公開鍵も削除) {
    $公開鍵パス = "$($設定.秘密鍵パス).pub"
    if (Test-Path -LiteralPath $公開鍵パス -PathType Leaf) {
        $公開鍵行 = (Get-Content -LiteralPath $公開鍵パス -Raw -Encoding utf8).Trim()
        $公開鍵要素 = $公開鍵行 -split '\s+'
        if ($公開鍵要素.Count -lt 2 -or $公開鍵要素[1] -notmatch '^[A-Za-z0-9+/=]+$') { throw 'SSH 公開鍵ファイルの形式が不正です。' }
        $公開鍵Blob = $公開鍵要素[1]
    }
    elseif ($設定.PSObject.Properties.Name -contains 'SSH公開鍵' -and -not [string]::IsNullOrWhiteSpace([string]$設定.SSH公開鍵)) {
        $公開鍵要素 = ([string]$設定.SSH公開鍵).Trim() -split '\s+'
        if ($公開鍵要素.Count -lt 2 -or $公開鍵要素[1] -notmatch '^[A-Za-z0-9+/=]+$') { throw '保存済み SSH 公開鍵の形式が不正です。' }
        $公開鍵Blob = $公開鍵要素[1]
    }
    else { 記録する 'WARN' '削除対象を特定できる SSH 公開鍵情報がないため、authorized_keys の削除を省略します。' }
}

$接続先 = "$($設定.Ssh利用者)@$($設定.Linuxホスト)"
$Linux提権方式 = if ($設定.PSObject.Properties.Name -contains 'Linux提権方式') { [string]$設定.Linux提権方式 } else { 'sudo' }
$一時フォルダー = "/tmp/ekispert-uninstall-$([guid]::NewGuid().ToString('N'))"
$SSH公開鍵削除完了 = $false
$削除引数 = @()
if ($駅すぱあと本体も削除) { $削除引数 += '--remove-ekispert' }
if ($完全削除) { $削除引数 += '--purge' }
記録する 'INFO' "Linux 削除を開始します: $($設定.Linuxホスト)"
try {
    & ssh.exe -i $設定.秘密鍵パス -p $設定.Sshポート -o "UserKnownHostsFile=$($設定.既知鍵パス)" -o StrictHostKeyChecking=yes -o BatchMode=yes $接続先 "mkdir -p '$一時フォルダー'" 2>&1 | ForEach-Object { 記録する 'INFO' "Linux 削除準備: $_" }
    if ($LASTEXITCODE -ne 0) { throw 'Linux の削除準備に失敗しました。' }
    $削除スクリプト = @((Join-Path $配布ルート 'linux\uninstall.sh'))
    if ($SSH公開鍵も削除) { $削除スクリプト += (Join-Path $配布ルート 'linux\remove-authorized-key.sh') }
    & scp.exe -i $設定.秘密鍵パス -P $設定.Sshポート -o "UserKnownHostsFile=$($設定.既知鍵パス)" -o StrictHostKeyChecking=yes -o BatchMode=yes @削除スクリプト "${接続先}:$一時フォルダー/" 2>&1 | ForEach-Object { 記録する 'INFO' "削除スクリプト転送: $_" }
    if ($LASTEXITCODE -ne 0) { throw 'Linux の削除スクリプト転送に失敗しました。' }
    $リモート引数 = $削除引数 -join ' '
    $削除命令 = "bash '$一時フォルダー/uninstall.sh' $リモート引数"
    & ssh.exe -i $設定.秘密鍵パス -p $設定.Sshポート -o "UserKnownHostsFile=$($設定.既知鍵パス)" -o StrictHostKeyChecking=yes -o BatchMode=yes $接続先 (Root命令を作成する $Linux提権方式 $削除命令) 2>&1 | ForEach-Object { 記録する 'INFO' "Linux 削除: $_" }
    if ($LASTEXITCODE -ne 0) { throw 'Linux の削除処理に失敗しました。' }
    if ($SSH公開鍵も削除 -and -not [string]::IsNullOrWhiteSpace($公開鍵Blob)) {
        $鍵削除命令 = "bash '$一時フォルダー/remove-authorized-key.sh' '$公開鍵Blob'; result=`$?; rm -rf '$一時フォルダー'; exit `$result"
        & ssh.exe -i $設定.秘密鍵パス -p $設定.Sshポート -o "UserKnownHostsFile=$($設定.既知鍵パス)" -o StrictHostKeyChecking=yes -o BatchMode=yes $接続先 $鍵削除命令 2>&1 | ForEach-Object { 記録する 'INFO' "SSH 公開鍵削除: $_" }
        if ($LASTEXITCODE -ne 0) { throw 'SSH 公開鍵の削除に失敗しました。' }
        $SSH公開鍵削除完了 = $true
    }
}
finally {
    if (-not $SSH公開鍵削除完了) {
        & ssh.exe -i $設定.秘密鍵パス -p $設定.Sshポート -o "UserKnownHostsFile=$($設定.既知鍵パス)" -o StrictHostKeyChecking=yes -o BatchMode=yes $接続先 "rm -rf '$一時フォルダー'" 2>$null | Out-Null
    }
}

Unregister-ScheduledTask -TaskName $Windowsタスク名 -Confirm:$false -ErrorAction SilentlyContinue
記録する 'INFO' "Windows 定期タスクを削除しました: $Windowsタスク名"
foreach ($証明書名 in @('ekispert-web-root-ca.crt', 'ekispert-web-server.crt')) {
    $証明書パス = Join-Path (Join-Path $基本フォルダー 'certs') $証明書名
    if (Test-Path -LiteralPath $証明書パス -PathType Leaf) {
        try {
            $証明書指紋 = (Get-PfxCertificate -FilePath $証明書パス).Thumbprint
            if (Test-Path -LiteralPath "Cert:\LocalMachine\Root\$証明書指紋") {
                Remove-Item -LiteralPath "Cert:\LocalMachine\Root\$証明書指紋" -Force
                記録する 'INFO' "Web 証明書を Windows の信頼済みルートから削除しました: $証明書指紋"
            }
        }
        catch { 記録する 'WARN' "Web 証明書の信頼設定を削除できませんでした: $証明書パス" }
    }
}
if ($完全削除) {
    Remove-Item -LiteralPath $基本フォルダー -Recurse -Force
    Write-Host 'Windows の設定、鍵、アーカイブ、月次ログを削除しました。'
}
else { 記録する 'INFO' 'Windows の月次ログを残して設定と配布ファイルを保持しました。' }
Write-Host '削除処理が完了しました。'
