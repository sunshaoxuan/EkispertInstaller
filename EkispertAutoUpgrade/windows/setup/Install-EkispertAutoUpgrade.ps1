[CmdletBinding()]
param(
    [ValidateSet('対話','フォルダー','Web')]
    [string]$モード = '対話',
    [string]$基本フォルダー = 'C:\ProgramData\EkispertAutoUpgrade',
    [string]$監視フォルダー,
    [string]$Linuxホスト,
    [int]$Sshポート = 22,
    [string]$Ssh利用者,
    [string]$秘密鍵パス,
    [string]$ホスト鍵指紋,
    [string]$Windows送信時刻 = '02:00',
    [string]$実行時刻 = '03:00',
    [int]$Webポート = 443,
    [string]$Web公開ホスト,
    [int]$Web公開ポート = 443,
    [bool]$Web証明書を信頼済みに登録 = $true,
    [bool]$Web自動インストールを非表示 = $true,
    [bool]$Webアップロード欄を初期表示 = $true,
    [switch]$上書き設定,
    [Alias('FreshInstall')]
    [switch]$完全再インストール,
    [Alias('SettingFile')]
    [string]$設定ファイル,
    [string]$リモート受信フォルダー = '/opt/ekispert-auto-upgrade/inbox',
    [string]$リモート一時送信フォルダー = '/tmp/ekispert-auto-upgrade-upload',
    [string]$Windowsタスク名 = 'EkispertAutoUpgrade-Upload',
    [string]$UnattendedCredential
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$UTF8エンコーディング = [Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $UTF8エンコーディング
[Console]::OutputEncoding = $UTF8エンコーディング
$OutputEncoding = $UTF8エンコーディング
$ツールバージョン = '不明'
$配布ルート = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$unattended = ![string]::IsNullOrWhiteSpace($UnattendedCredential)

function 管理者を確認する {
    $現在のID = [Security.Principal.WindowsIdentity]::GetCurrent()
    $現在の利用者 = [Security.Principal.WindowsPrincipal]::new($現在のID)
    if (-not $現在の利用者.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'このスクリプトは管理者として起動した PowerShell 7 で実行してください。'
    }
    if ($PSVersionTable.PSVersion.Major -lt 7) {
        throw 'PowerShell 7 以上で実行してください。'
    }
}

function 月次ログへ記録する {
    param([string]$レベル, [string]$内容)
    $ログフォルダー = Join-Path $基本フォルダー 'logs'
    New-Item -ItemType Directory -Force -Path $ログフォルダー | Out-Null
    $ログファイル = Join-Path $ログフォルダー ((Get-Date).ToString('yyyy-MM') + '.log')
    $行 = '{0} [{1}] [導入] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $レベル, $内容
    Add-Content -LiteralPath $ログファイル -Value $行 -Encoding utf8
    Write-Host $行
}

function 必須値を取得する {
    param([string]$値, [string]$表示名, [switch]$秘密)
    if (-not [string]::IsNullOrWhiteSpace($値)) { return $値 }
    if ($秘密) {
        $安全文字列 = Read-Host -Prompt $表示名 -AsSecureString
        return [System.Net.NetworkCredential]::new('', $安全文字列).Password
    }
    $入力値 = Read-Host -Prompt $表示名
    if ([string]::IsNullOrWhiteSpace($入力値)) { throw "$表示名 が未入力です。" }
    return $入力値
}

function Sshコマンドを確認する {
    foreach ($コマンド in @('ssh.exe', 'scp.exe', 'ssh-keyscan.exe', 'ssh-keygen.exe')) {
        if (-not (Get-Command $コマンド -ErrorAction SilentlyContinue)) {
            throw "OpenSSH の $コマンド が見つかりません。Windows の OpenSSH クライアントを有効化してください。"
        }
    }
}

function Linux利用者名を確認する {
    param([string]$利用者名, [string]$項目名)
    if ($利用者名 -notmatch '^[a-z_][a-z0-9_-]{0,31}$') {
        throw "$項目名 は Linux の有効な利用者名で指定してください。"
    }
}

function SSH秘密鍵ACLを保護する {
    param([string]$鍵パス)
    $ACL = Get-Acl -LiteralPath $鍵パス
    $ACL.SetAccessRuleProtection($true, $false)
    foreach ($規則 in @($ACL.Access)) { [void]$ACL.RemoveAccessRuleAll($規則) }
    $管理者規則 = [System.Security.AccessControl.FileSystemAccessRule]::new('BUILTIN\Administrators', 'FullControl', 'Allow')
    $SYSTEM規則 = [System.Security.AccessControl.FileSystemAccessRule]::new('SYSTEM', 'Read', 'Allow')
    $ACL.AddAccessRule($管理者規則)
    $ACL.AddAccessRule($SYSTEM規則)
    Set-Acl -LiteralPath $鍵パス -AclObject $ACL
}

function 時刻を確認する {
    param([string]$値, [string]$項目名)
    if ($値 -notmatch '^(?:[01]\d|2[0-3]):[0-5]\d$') {
        throw "$項目名 は HH:mm 形式で指定してください。"
    }
}

function ホスト鍵を登録する {
    param([string]$ホスト, [int]$ポート, [string]$期待指紋, [string]$保存先)
    $走査結果 = & ssh-keyscan.exe -p $ポート $ホスト 2>$null
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($走査結果)) {
        throw 'SSH ホスト鍵を取得できませんでした。接続先、ポート、経路を確認してください。'
    }
    $一時鍵 = Join-Path ([IO.Path]::GetTempPath()) ('ekispert-hostkey-' + [guid]::NewGuid().ToString() + '.txt')
    try {
        if ($unattended) {
            foreach ($line in $走査結果) {
                Set-Content -LiteralPath $一時鍵 -Value $line -Encoding ascii
                $fingerprint = & ssh-keygen.exe -lf $一時鍵 -E sha256 2>$null
                if ($LASTEXITCODE -eq 0 -and ($fingerprint -split '\s+')[1] -ceq $期待指紋) {
                    Set-Content -LiteralPath $保存先 -Value $line -Encoding ascii
                    return $期待指紋
                }
            }
            throw 'None of the server SSH host keys matches the prepared fingerprint.'
        }
        Set-Content -LiteralPath $一時鍵 -Value $走査結果 -Encoding ascii
        $指紋結果 = & ssh-keygen.exe -lf $一時鍵 -E sha256 2>$null
        $実測指紋 = ($指紋結果 | Select-Object -First 1 | ForEach-Object { ($_ -split '\s+')[1] })
        if ([string]::IsNullOrWhiteSpace($実測指紋)) { throw 'SSH ホスト鍵の指紋を算出できませんでした。' }
        月次ログへ記録する 'INFO' "取得した SSH ホスト鍵指紋: $実測指紋"
        if ([string]::IsNullOrWhiteSpace($期待指紋)) {
            $確認 = Read-Host -Prompt "取得した指紋 $実測指紋 を承認して登録しますか。承認する場合は はい と入力してください"
            月次ログへ記録する 'INFO' "SSH ホスト鍵承認選択: $確認"
            if ($確認 -ne 'はい') { throw 'SSH ホスト鍵は登録されませんでした。' }
        }
        elseif ($期待指紋 -ne $実測指紋) {
            throw "SSH ホスト鍵指紋が一致しません。期待値: $期待指紋、取得値: $実測指紋"
        }
        Set-Content -LiteralPath $保存先 -Value $走査結果 -Encoding ascii
        return $実測指紋
    }
    finally {
        Remove-Item -LiteralPath $一時鍵 -Force -ErrorAction SilentlyContinue
    }
}

function リモート実行する {
    param([string]$接続先, [string]$鍵, [string]$既知鍵, [int]$ポート, [string]$命令)
    $結果 = & ssh.exe -i $鍵 -p $ポート -o "UserKnownHostsFile=$既知鍵" -o StrictHostKeyChecking=yes -o BatchMode=yes $接続先 $命令 2>&1
    if ($LASTEXITCODE -ne 0) { throw "リモート処理に失敗しました: $($結果 -join ' ')" }
    return $結果
}

function 鍵認証を確認する {
    param([string]$接続先, [string]$鍵, [string]$既知鍵, [int]$ポート)
    & ssh.exe -i $鍵 -p $ポート -o "UserKnownHostsFile=$既知鍵" -o StrictHostKeyChecking=yes -o BatchMode=yes $接続先 'exit 0' 2>$null
    return ($LASTEXITCODE -eq 0)
}

function Linux提権方式を確認する {
    param([string]$接続先, [string]$鍵, [string]$既知鍵, [int]$ポート)
    & ssh.exe -i $鍵 -p $ポート -o "UserKnownHostsFile=$既知鍵" -o StrictHostKeyChecking=yes -o BatchMode=yes $接続先 'sudo -n true' 2>$null
    if ($LASTEXITCODE -eq 0) { return 'sudo' }
    & ssh.exe -i $鍵 -p $ポート -o "UserKnownHostsFile=$既知鍵" -o StrictHostKeyChecking=yes -o BatchMode=yes $接続先 "su - root -c 'true' </dev/null" 2>$null
    if ($LASTEXITCODE -eq 0) { return 'su' }
    return $null
}

function Root命令を作成する {
    param([ValidateSet('sudo', 'su')][string]$方式, [string]$命令)
    $命令Base64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($命令))
    if ($方式 -eq 'sudo') { return "printf '%s' '$命令Base64' | base64 -d | sudo -n bash" }
    return "su - root -c `"printf '%s' '$命令Base64' | base64 -d | bash`" </dev/null"
}

function 初回公開鍵を登録する {
    param([string]$接続先, [string]$公開鍵, [string]$既知鍵, [int]$ポート, $UnattendedSession)
    $公開鍵Base64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($公開鍵.Trim()))
    $命令 = @'
set -eu
umask 077
mkdir -p "$HOME/.ssh"
touch "$HOME/.ssh/authorized_keys"
chmod 700 "$HOME/.ssh"
chmod 600 "$HOME/.ssh/authorized_keys"
KEY="$(printf '%s' '__PUBLIC_KEY_BASE64__' | base64 -d)"
grep -qxF "$KEY" "$HOME/.ssh/authorized_keys" || printf '%s\n' "$KEY" >> "$HOME/.ssh/authorized_keys"
'@.Replace('__PUBLIC_KEY_BASE64__', $公開鍵Base64)
    if ($UnattendedSession) {
        $UnattendedSession.Connection.RunUserCommand($命令.Replace("`r`n", "`n"))
        return
    }
    Write-Host '初回の SSH 接続です。表示された Linux 利用者のパスワードを入力してください。'
    月次ログへ記録する 'INFO' '初回公開鍵登録を開始します。SSH 利用者のパスワード入力を待機します。'
    $結果 = & ssh.exe -p $ポート -o "UserKnownHostsFile=$既知鍵" -o StrictHostKeyChecking=yes -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive $接続先 $命令 2>&1
    if ($LASTEXITCODE -ne 0) { throw "初回公開鍵登録に失敗しました: $($結果 -join ' ')" }
    月次ログへ記録する 'INFO' '初回公開鍵登録が完了しました。'
}

function 非対話Sudoを登録する {
    param([string]$接続先, [string]$利用者名, [string]$鍵, [string]$既知鍵, [int]$ポート)
    $Sudoers内容 = @"
$利用者名 ALL=(root) NOPASSWD: /usr/bin/true, /usr/bin/mkdir, /usr/bin/mv, /usr/bin/sha256sum, /usr/bin/bash, /usr/bin/systemctl, /usr/bin/install, /usr/bin/cp, /usr/bin/chmod, /usr/bin/firewall-cmd
"@
    $SudoersBase64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Sudoers内容))
    $命令 = @'
set -eu
TEMP_FILE="$(mktemp /tmp/ekispert-sudoers.XXXXXXXX)"
trap 'rm -f "$TEMP_FILE"' EXIT
printf '%s' '__SUDOERS_BASE64__' | base64 -d > "$TEMP_FILE"
sudo visudo -cf "$TEMP_FILE"
sudo install -o root -g root -m 440 "$TEMP_FILE" /etc/sudoers.d/ekispert-auto-upgrade
'@.Replace('__SUDOERS_BASE64__', $SudoersBase64)
    Write-Host 'Linux の sudo パスワードが求められた場合は入力してください。'
    月次ログへ記録する 'INFO' '非対話 sudo 設定を開始します。sudo パスワード入力を待機します。'
    $結果 = & ssh.exe -i $鍵 -p $ポート -o "UserKnownHostsFile=$既知鍵" -o StrictHostKeyChecking=yes -o BatchMode=no $接続先 $命令 2>&1
    if ($LASTEXITCODE -ne 0) { throw "非対話 sudo 設定に失敗しました: $($結果 -join ' ')" }
    月次ログへ記録する 'INFO' '非対話 sudo 設定が完了しました。'
}

管理者を確認する
Sshコマンドを確認する
$バージョンファイル = Join-Path $配布ルート 'VERSION.txt'
if (-not (Test-Path -LiteralPath $バージョンファイル -PathType Leaf)) { throw 'VERSION.txt が見つかりません。配布物が不完全です。' }
$ツールバージョン = (Get-Content -LiteralPath $バージョンファイル -Raw -Encoding utf8).Trim()
if ($ツールバージョン -notmatch '^\d+\.\d+\.\d+$') { throw 'VERSION.txt の形式が不正です。' }

if ([string]::IsNullOrWhiteSpace($設定ファイル)) {
    $同梱設定ファイル = Join-Path $配布ルート 'EkispertAutoUpgrade.config.json'
    if (Test-Path -LiteralPath $同梱設定ファイル -PathType Leaf) { $設定ファイル = $同梱設定ファイル }
}
if (-not [string]::IsNullOrWhiteSpace($設定ファイル)) {
    if (-not (Test-Path -LiteralPath $設定ファイル -PathType Leaf)) { throw '指定された導入設定ファイルが見つかりません。' }
    $導入設定 = Get-Content -LiteralPath $設定ファイル -Raw -Encoding utf8 | ConvertFrom-Json
    foreach ($項目 in @('モード', '基本フォルダー', '監視フォルダー', 'Linuxホスト', 'Sshポート', 'Ssh利用者', '秘密鍵パス', 'ホスト鍵指紋', 'Windows送信時刻', '実行時刻', 'Webポート', 'Web公開ホスト', 'Web公開ポート', 'Web証明書を信頼済みに登録', 'Web自動インストールを非表示', 'Webアップロード欄を初期表示', 'リモート受信フォルダー', 'リモート一時送信フォルダー', 'Windowsタスク名')) {
        if ($導入設定.PSObject.Properties.Name -notcontains $項目) { continue }
        $値 = $導入設定.$項目
        if ($null -ne $値 -and -not [string]::IsNullOrWhiteSpace([string]$値)) { Set-Variable -Name $項目 -Value $値 -Scope Script }
    }
    if ($null -ne $導入設定.上書き設定) { $上書き設定 = [bool]$導入設定.上書き設定 }
}
$完全再インストール既存設定 = $null
if ($unattended) {
    . (Join-Path $PSScriptRoot 'UnattendedInstall.ps1')
    if ($モード -notin @('Web','フォルダー') -or $完全再インストール -or $上書き設定 -or
        $リモート受信フォルダー -cne '/opt/ekispert-auto-upgrade/inbox' -or
        [string]::IsNullOrWhiteSpace($設定ファイル) -or [string]::IsNullOrWhiteSpace($監視フォルダー)) {
        throw 'Fixed configuration is required for unattended fresh installation.'
    }
    $target = Get-EkispertCredentialBinding $導入設定
}
if ($完全再インストール) {
    $事前基本フォルダー = [IO.Path]::GetFullPath($基本フォルダー)
    $事前設定フォルダー = Join-Path $事前基本フォルダー 'config'
    $事前設定パス = if (Test-Path -LiteralPath (Join-Path $事前設定フォルダー 'settings.json') -PathType Leaf) { Join-Path $事前設定フォルダー 'settings.json' } elseif (Test-Path -LiteralPath (Join-Path $事前設定フォルダー 'recovery.json') -PathType Leaf) { Join-Path $事前設定フォルダー 'recovery.json' } else { $null }
    if ($null -ne $事前設定パス) {
        $完全再インストール既存設定 = Get-Content -LiteralPath $事前設定パス -Raw -Encoding utf8 | ConvertFrom-Json
        $再利用項目 = @{
            監視フォルダー = '監視フォルダー'; Linuxホスト = 'Linuxホスト'; Sshポート = 'Sshポート'; Ssh利用者 = 'Ssh利用者'
            Windows送信時刻 = 'Windows送信時刻'; 実行時刻 = 'Linux実行時刻'; Webポート = 'Webポート'; Web公開ホスト = 'Web公開ホスト'
            Web公開ポート = 'Web公開ポート'; Web証明書を信頼済みに登録 = 'Web証明書を信頼済みに登録'; Web自動インストールを非表示 = 'Web自動インストールを非表示'
            Webアップロード欄を初期表示 = 'Webアップロード欄を初期表示'; リモート受信フォルダー = 'リモート受信フォルダー'
            リモート一時送信フォルダー = 'リモート一時送信フォルダー'; Windowsタスク名 = 'Windowsタスク名'; モード = '方式'; ホスト鍵指紋 = 'SSHホスト鍵指紋'
        }
        foreach ($項目 in $再利用項目.GetEnumerator()) {
            if ($完全再インストール既存設定.PSObject.Properties.Name -contains $項目.Value) {
                $再利用値 = $完全再インストール既存設定.PSObject.Properties[$項目.Value].Value
                if ($null -ne $再利用値 -and -not [string]::IsNullOrWhiteSpace([string]$再利用値)) {
                    Set-Variable -Name $項目.Key -Value $再利用値 -Scope Script
                }
            }
        }
        Write-Host "既存の導入設定を完全再インストールへ引き継ぎます: $事前設定パス"
    }
}
if ($モード -notin @('対話', 'フォルダー', 'Web')) { throw '導入設定ファイルの モード は 対話、フォルダー、Web のいずれかで指定してください。' }

if ($モード -eq '対話') {
    Write-Host '駅すぱあと自動アップグレード導入'
    Write-Host '1: 指定フォルダーの更新パッケージを自動送信'
    Write-Host '2: Web 画面から更新パッケージを送信'
    $選択 = Read-Host -Prompt '選択してください'
    月次ログへ記録する 'INFO' "導入方式の選択: $選択"
    $モード = switch ($選択) { '1' { 'フォルダー' } '2' { 'Web' } default { throw '選択値が不正です。' } }
}

時刻を確認する $Windows送信時刻 'Windows送信時刻'
時刻を確認する $実行時刻 '実行時刻'
$監視フォルダー = 必須値を取得する $監視フォルダー '更新パッケージ監視フォルダー'
$Linuxホスト = 必須値を取得する $Linuxホスト 'Linux ホスト名または IP アドレス'
$Ssh利用者 = 必須値を取得する $Ssh利用者 'SSH 利用者名'
Linux利用者名を確認する $Ssh利用者 'SSH 利用者名'
if ($モード -eq 'Web') {
    if ($Webポート -ne 443) { throw 'Webポート は Linux の HTTPS 標準ポート 443 を指定してください。' }
    if ([string]::IsNullOrWhiteSpace($Web公開ホスト)) { $Web公開ホスト = $Linuxホスト }
    if ($Web公開ホスト -notmatch '^[A-Za-z0-9.-]+$') { throw 'Web公開ホスト はホスト名または IP アドレスで指定してください。' }
    if ($Web公開ポート -lt 1 -or $Web公開ポート -gt 65535) { throw 'Web公開ポート が不正です。' }
}

$基本フォルダー = [IO.Path]::GetFullPath($基本フォルダー)
$設定フォルダー = Join-Path $基本フォルダー 'config'
$Sshフォルダー = Join-Path $基本フォルダー 'ssh'
$配布フォルダー = Join-Path $基本フォルダー 'distribution'
$設定パス = Join-Path $設定フォルダー 'settings.json'
$復旧設定パス = Join-Path $設定フォルダー 'recovery.json'
if ($完全再インストール) {
    $既存設定パス = if (Test-Path -LiteralPath $設定パス -PathType Leaf) { $設定パス } elseif (Test-Path -LiteralPath $復旧設定パス -PathType Leaf) { $復旧設定パス } else { $null }
    if ($null -eq $既存設定パス -and (Test-Path -LiteralPath $基本フォルダー -PathType Container)) {
        $推定秘密鍵 = if ([string]::IsNullOrWhiteSpace($秘密鍵パス)) { Join-Path $Sshフォルダー 'id_ed25519' } else { [IO.Path]::GetFullPath($秘密鍵パス) }
        $推定既知鍵 = Join-Path $Sshフォルダー 'known_hosts'
        if ((Test-Path -LiteralPath $推定秘密鍵 -PathType Leaf) -and (Test-Path -LiteralPath "$推定秘密鍵.pub" -PathType Leaf) -and (Test-Path -LiteralPath $推定既知鍵 -PathType Leaf)) {
            $推定接続先 = "$Ssh利用者@$Linuxホスト"
            if (-not (鍵認証を確認する $推定接続先 $推定秘密鍵 $推定既知鍵 $Sshポート)) { throw '旧版の SSH 鍵で Linux に接続できないため、安全な完全削除を続行できません。' }
            $推定提権方式 = Linux提権方式を確認する $推定接続先 $推定秘密鍵 $推定既知鍵 $Sshポート
            if ([string]::IsNullOrWhiteSpace($推定提権方式)) { throw '旧版の Linux 管理者権限を確認できないため、安全な完全削除を続行できません。' }
            New-Item -ItemType Directory -Force -Path $設定フォルダー | Out-Null
            [ordered]@{
                Linuxホスト = $Linuxホスト
                Sshポート = $Sshポート
                Ssh利用者 = $Ssh利用者
                秘密鍵パス = $推定秘密鍵
                既知鍵パス = $推定既知鍵
                SSH公開鍵 = (Get-Content -LiteralPath "$推定秘密鍵.pub" -Raw -Encoding utf8).Trim()
                Linux提権方式 = $推定提権方式
                Windowsタスク名 = $Windowsタスク名
            } | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $復旧設定パス -Encoding utf8
            $既存設定パス = $復旧設定パス
        }
        else {
            Remove-Item -LiteralPath $基本フォルダー -Recurse -Force
        }
    }
    if ($null -ne $既存設定パス) {
        Write-Host '旧版のツール、設定、ログ、専用 SSH 鍵を削除してから新規導入を開始します。'
        $削除スクリプト = Join-Path $PSScriptRoot 'Uninstall-EkispertAutoUpgrade.ps1'
        $再導入設定パス = Join-Path ([IO.Path]::GetTempPath()) ("EkispertAutoUpgrade-reinstall-$([guid]::NewGuid().ToString('N')).json")
        [ordered]@{
            モード = $モード; 基本フォルダー = $基本フォルダー; 監視フォルダー = $監視フォルダー; Linuxホスト = $Linuxホスト; Sshポート = $Sshポート
            Ssh利用者 = $Ssh利用者; 秘密鍵パス = ''; ホスト鍵指紋 = $ホスト鍵指紋; Windows送信時刻 = $Windows送信時刻; 実行時刻 = $実行時刻
            Webポート = $Webポート; Web公開ホスト = $Web公開ホスト; Web公開ポート = $Web公開ポート; Web証明書を信頼済みに登録 = $Web証明書を信頼済みに登録
            Web自動インストールを非表示 = $Web自動インストールを非表示; Webアップロード欄を初期表示 = $Webアップロード欄を初期表示
            リモート受信フォルダー = $リモート受信フォルダー; リモート一時送信フォルダー = $リモート一時送信フォルダー; Windowsタスク名 = $Windowsタスク名
            上書き設定 = $false
        } | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $再導入設定パス -Encoding utf8
        try {
            & pwsh.exe -NoProfile -ExecutionPolicy Bypass -File $削除スクリプト -基本フォルダー $基本フォルダー -設定ファイル $既存設定パス -完全削除 -RemoveSshKey
            if ($LASTEXITCODE -ne 0) { throw '旧版の完全削除に失敗したため、再導入を中止しました。' }
            & pwsh.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -SettingFile $再導入設定パス
            exit $LASTEXITCODE
        }
        finally {
            Remove-Item -LiteralPath $再導入設定パス -Force -ErrorAction SilentlyContinue
        }
    }
    Write-Host '既存の導入状態がないため、新規導入として処理します。'
}
New-Item -ItemType Directory -Force -Path $設定フォルダー, $Sshフォルダー, $配布フォルダー, (Join-Path $基本フォルダー 'archive') | Out-Null
if (-not (Test-Path -LiteralPath $監視フォルダー -PathType Container)) {
    New-Item -ItemType Directory -Force -Path $監視フォルダー | Out-Null
    月次ログへ記録する 'INFO' "更新パッケージ監視フォルダーを作成しました: $監視フォルダー"
}
if (-not [string]::IsNullOrWhiteSpace($秘密鍵パス) -and -not [IO.Path]::IsPathFullyQualified($秘密鍵パス)) {
    throw '秘密鍵パスにはパスワードを入力せず、空欄または既存の秘密鍵ファイルの絶対パスを指定してください。'
}
$秘密鍵パス = if ([string]::IsNullOrWhiteSpace($秘密鍵パス)) { Join-Path $Sshフォルダー 'id_ed25519' } else { [IO.Path]::GetFullPath($秘密鍵パス) }
if (-not (Test-Path -LiteralPath $秘密鍵パス -PathType Leaf)) {
    月次ログへ記録する 'INFO' "専用 SSH 鍵を生成します: $秘密鍵パス"
    & ssh-keygen.exe -t ed25519 -f $秘密鍵パス -N '' -C "ekispert-auto-upgrade@$([Environment]::MachineName)" 2>&1 | ForEach-Object { 月次ログへ記録する 'INFO' "SSH 鍵生成: $_" }
    if ($LASTEXITCODE -ne 0) { throw '専用 SSH 鍵を生成できませんでした。' }
}
if (-not (Test-Path -LiteralPath "$秘密鍵パス.pub" -PathType Leaf)) { throw 'SSH 公開鍵が見つかりません。' }
SSH秘密鍵ACLを保護する $秘密鍵パス
月次ログへ記録する 'INFO' "導入開始: 方式=$モード, Linux=${Linuxホスト}:$Sshポート, 監視=$監視フォルダー, Windows送信=$Windows送信時刻, Linux実行=$実行時刻"
月次ログへ記録する 'INFO' "ツールバージョン: $ツールバージョン"

$既知鍵 = Join-Path $Sshフォルダー 'known_hosts'
$実測指紋 = ホスト鍵を登録する $Linuxホスト $Sshポート $ホスト鍵指紋 $既知鍵

$スクリプトルート = $配布ルート
$Linux配布元 = Join-Path $スクリプトルート 'linux'
foreach ($必要ファイル in @('bootstrap.sh', 'ekispert-update.sh', 'install-web-service.sh', 'uninstall.sh', 'remove-authorized-key.sh', 'web/web-handler.sh', 'web/ekispert-tls-proxy.pl', 'web/ekispert-tls-proxy.service', 'web/onehr-logo.svg')) {
    if (-not (Test-Path -LiteralPath (Join-Path $Linux配布元 $必要ファイル))) { throw "配布ファイルが不足しています: $必要ファイル" }
}
foreach ($必要文書 in @('README.md', 'UPDATELOG.txt', '本番導入チェックリスト.txt', 'docs/お客様向け日常運用手順書.md', 'docs/導入手順.md', 'docs/運用仕様.md', 'docs/本番導入手順書.md')) {
    if (-not (Test-Path -LiteralPath (Join-Path $スクリプトルート $必要文書))) { throw "ヘルプ文書が不足しています: $必要文書" }
}

$設定 = [ordered]@{
    基本フォルダー = $基本フォルダー
    監視フォルダー = [IO.Path]::GetFullPath($監視フォルダー)
    Linuxホスト = $Linuxホスト
    Sshポート = $Sshポート
    Ssh利用者 = $Ssh利用者
    秘密鍵パス = [IO.Path]::GetFullPath($秘密鍵パス)
    既知鍵パス = $既知鍵
    リモート受信フォルダー = $リモート受信フォルダー
    リモート一時送信フォルダー = $リモート一時送信フォルダー
    方式 = $モード
    Windows送信時刻 = $Windows送信時刻
    Linux実行時刻 = $実行時刻
    Webポート = $Webポート
    Web公開ホスト = $Web公開ホスト
    Web公開ポート = $Web公開ポート
    Web証明書を信頼済みに登録 = $Web証明書を信頼済みに登録
    Web自動インストールを非表示 = $Web自動インストールを非表示
    Webアップロード欄を初期表示 = $Webアップロード欄を初期表示
    SSHホスト鍵指紋 = $実測指紋
    SSH公開鍵 = (Get-Content -LiteralPath "$秘密鍵パス.pub" -Raw -Encoding utf8).Trim()
    Windowsタスク名 = $Windowsタスク名
}
if ((Test-Path $設定パス) -and -not $上書き設定) {
    $既存タスク = Get-ScheduledTask -TaskName $Windowsタスク名 -ErrorAction SilentlyContinue
    if ($null -ne $既存タスク) { throw '既存設定があります。置換する場合は -上書き設定 を指定してください。' }
    月次ログへ記録する 'WARN' '前回の導入が完了していないため、既存の一時設定を置換して導入を再開します。'
}

$リモート接続先 = "$Ssh利用者@$Linuxホスト"
$ステージ = "/tmp/ekispert-auto-upgrade-$([guid]::NewGuid().ToString('N'))"
$リモート実行引数 = @{ 接続先 = $リモート接続先; 鍵 = $設定.秘密鍵パス; 既知鍵 = $既知鍵; ポート = $Sshポート }
function Invoke-EkispertInteractiveLinuxSetup {
if (-not (鍵認証を確認する $リモート接続先 $設定.秘密鍵パス $既知鍵 $Sshポート)) {
    初回公開鍵を登録する $リモート接続先 (Get-Content -LiteralPath "$($設定.秘密鍵パス).pub" -Raw) $既知鍵 $Sshポート
    if (-not (鍵認証を確認する $リモート接続先 $設定.秘密鍵パス $既知鍵 $Sshポート)) { throw '公開鍵登録後も SSH 鍵認証に失敗しました。' }
}
$Linux提権方式 = Linux提権方式を確認する $リモート接続先 $設定.秘密鍵パス $既知鍵 $Sshポート
if ([string]::IsNullOrWhiteSpace($Linux提権方式)) {
    非対話Sudoを登録する $リモート接続先 $Ssh利用者 $設定.秘密鍵パス $既知鍵 $Sshポート
    $Linux提権方式 = Linux提権方式を確認する $リモート接続先 $設定.秘密鍵パス $既知鍵 $Sshポート
    if ($Linux提権方式 -ne 'sudo') { throw '非対話 sudo 設定後も提権確認に失敗しました。' }
}
月次ログへ記録する 'INFO' "Linux 提権方式を確認しました: $Linux提権方式"
$設定.Linux提権方式 = $Linux提権方式
$設定 | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $復旧設定パス -Encoding utf8
リモート実行する @リモート実行引数 -命令 "mkdir -p '$ステージ'" | Out-Null
try {
    $転送元 = @(
        (Join-Path $Linux配布元 'bootstrap.sh'),
        (Join-Path $Linux配布元 'ekispert-update.sh'),
        (Join-Path $Linux配布元 'install-web-service.sh'),
        (Join-Path $Linux配布元 'web'),
        (Join-Path $スクリプトルート 'README.md'),
        (Join-Path $スクリプトルート 'UPDATELOG.txt'),
        (Join-Path $スクリプトルート '本番導入チェックリスト.txt'),
        (Join-Path $スクリプトルート 'docs')
    )
    & scp.exe -r -i $設定.秘密鍵パス -P $Sshポート -o "UserKnownHostsFile=$既知鍵" -o StrictHostKeyChecking=yes -o BatchMode=yes @転送元 "${リモート接続先}:$ステージ/" 2>&1 | ForEach-Object { 月次ログへ記録する 'INFO' "配布転送: $_" }
    if ($LASTEXITCODE -ne 0) { throw 'Linux 配布ファイルの転送に失敗しました。' }
    $Web自動インストール引数 = if ($モード -eq 'Web' -and -not $Web自動インストールを非表示) { ' --show-web-auto-install' } else { '' }
    $Webアップロード初期表示引数 = if ($モード -eq 'Web' -and $Webアップロード欄を初期表示) { ' --show-web-upload' } else { '' }
    $Web引数 = if ($モード -eq 'Web') { " --web --web-certificate-host '$Web公開ホスト'$Web自動インストール引数" } else { '' }
    if ($モード -eq 'Web') { $Web引数 += $Webアップロード初期表示引数 }
    $Bootstrap命令 = "bash '$ステージ/bootstrap.sh' --stage '$ステージ' --time '$実行時刻'$Web引数"
    リモート実行する @リモート実行引数 -命令 (Root命令を作成する $Linux提権方式 $Bootstrap命令) | ForEach-Object { 月次ログへ記録する 'INFO' "Linux 導入: $_" }
}
finally {
    try { リモート実行する @リモート実行引数 -命令 "rm -rf '$ステージ'" | Out-Null } catch { 月次ログへ記録する 'WARN' '一時配布フォルダーの削除確認に失敗しました。' }
}
}

if ($unattended) {
    $session = New-EkispertUnattendedSession $target $UnattendedCredential $既知鍵
    try {
        if (-not (鍵認証を確認する $リモート接続先 $設定.秘密鍵パス $既知鍵 $Sshポート)) {
            初回公開鍵を登録する $リモート接続先 (Get-Content -LiteralPath "$($設定.秘密鍵パス).pub" -Raw) $既知鍵 $Sshポート $session
            if (-not (鍵認証を確認する $リモート接続先 $設定.秘密鍵パス $既知鍵 $Sshポート)) {
                throw 'The registered deployment key could not authenticate.'
            }
        }
        リモート実行する @リモート実行引数 -命令 "umask 077 && mkdir '$ステージ'" | Out-Null
        try {
            $webHost = if ($モード -eq 'Web') { $Web公開ホスト } else { '' }
            $bootstrap = @{
                Session = $session; Target = $target; RemoteDirectory = $ステージ
                UserKey = $設定.秘密鍵パス; KnownHostsPath = $既知鍵; RunTime = $実行時刻
                WebHost = $webHost; WebAuto = !$Web自動インストールを非表示
                WebUpload = $Webアップロード欄を初期表示; Root = $配布ルート; WorkDirectory = $基本フォルダー
            }
            Invoke-EkispertUnattendedBootstrap @bootstrap
        }
        finally {
            try { リモート実行する @リモート実行引数 -命令 "rm -rf '$ステージ'" | Out-Null }
            catch { 月次ログへ記録する 'WARN' '一時配布フォルダーの削除確認に失敗しました。' }
        }
        $設定.Linux提権方式 = 'inbox'
        月次ログへ記録する 'INFO' '無人導入: 駅すぱあと本体、サービス、自動起動を確認しました。'
    }
    finally {
        $session.RootPassword = $null
        $session.Connection.Dispose()
    }
}
else { Invoke-EkispertInteractiveLinuxSetup }
$設定 | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $設定パス -Encoding utf8

$アップロードスクリプト元 = Join-Path (Join-Path $配布ルート 'windows') 'Invoke-EkispertPackageUpload.ps1'
$アップロードスクリプト先 = Join-Path $配布フォルダー 'Invoke-EkispertPackageUpload.ps1'
Copy-Item -LiteralPath $アップロードスクリプト元 -Destination $アップロードスクリプト先 -Force
$開始時刻 = [datetime]::ParseExact($Windows送信時刻, 'HH:mm', $null)
$タスク名 = $Windowsタスク名
$操作 = New-ScheduledTaskAction -Execute (Get-Command pwsh.exe).Source -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$アップロードスクリプト先`" -設定パス `"$設定パス`""
$トリガー = New-ScheduledTaskTrigger -Daily -At $開始時刻
$主体 = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName $タスク名 -Action $操作 -Trigger $トリガー -Principal $主体 -Description '駅すぱあと更新パッケージを安全に Linux へ送信します。' -Force | Out-Null
Remove-Item -LiteralPath $復旧設定パス -Force -ErrorAction SilentlyContinue

月次ログへ記録する 'INFO' "Windows 定期タスクを登録しました: $タスク名, 送信時刻=$Windows送信時刻"
if ($モード -eq 'Web') {
    $WebURL = if ($Web公開ポート -eq 443) { "https://$Web公開ホスト/" } else { "https://$Web公開ホスト`:$Web公開ポート/" }
    $証明書フォルダー = Join-Path $基本フォルダー 'certs'
    $証明書パス = Join-Path $証明書フォルダー 'ekispert-web-root-ca.crt'
    $旧証明書パス = Join-Path $証明書フォルダー 'ekispert-web-server.crt'
    $置換対象指紋 = @()
    foreach ($確認パス in @($証明書パス, $旧証明書パス)) {
        if (Test-Path -LiteralPath $確認パス -PathType Leaf) {
            try { $置換対象指紋 += (Get-PfxCertificate -FilePath $確認パス).Thumbprint } catch { 月次ログへ記録する 'WARN' "旧 Web 証明書を読み取れませんでした: $確認パス" }
        }
    }
    New-Item -ItemType Directory -Force -Path $証明書フォルダー | Out-Null
    & scp.exe -i $設定.秘密鍵パス -P $Sshポート -o "UserKnownHostsFile=$既知鍵" -o StrictHostKeyChecking=yes -o BatchMode=yes "${リモート接続先}:/opt/ekispert-auto-upgrade/web/certs/ca.crt" $証明書パス 2>&1 | ForEach-Object { 月次ログへ記録する 'INFO' "Web 証明書取得: $_" }
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $証明書パス -PathType Leaf)) { throw 'Web 自己署名証明書の取得に失敗しました。' }
    Remove-Item -LiteralPath $旧証明書パス -Force -ErrorAction SilentlyContinue
    月次ログへ記録する 'INFO' "Web 私有ルート CA 証明書を保存しました: $証明書パス"
    if ($Web証明書を信頼済みに登録) {
        $証明書 = Get-PfxCertificate -FilePath $証明書パス
        foreach ($旧指紋 in ($置換対象指紋 | Select-Object -Unique)) {
            if ($旧指紋 -ne $証明書.Thumbprint -and (Test-Path -LiteralPath "Cert:\LocalMachine\Root\$旧指紋")) {
                Remove-Item -LiteralPath "Cert:\LocalMachine\Root\$旧指紋" -Force
                月次ログへ記録する 'INFO' "置換前の Web 証明書を信頼済みルートから削除しました: $旧指紋"
            }
        }
        if (-not (Get-ChildItem -Path Cert:\LocalMachine\Root | Where-Object Thumbprint -eq $証明書.Thumbprint)) {
            Import-Certificate -FilePath $証明書パス -CertStoreLocation Cert:\LocalMachine\Root | Out-Null
            月次ログへ記録する 'INFO' "Web 私有ルート CA を Windows の信頼済みルートへ登録しました: $($証明書.Thumbprint)"
        }
        else { 月次ログへ記録する 'INFO' "Web 私有ルート CA は既に Windows の信頼済みルートへ登録済みです: $($証明書.Thumbprint)" }
    }
    月次ログへ記録する 'INFO' "Web 更新画面の公開 URL: $WebURL"
    Write-Host "Web 更新画面: $WebURL"
}
月次ログへ記録する 'INFO' "導入完了: 方式=$モード, SSH 指紋=$実測指紋"
Write-Host "完了しました。月次ログ: $(Join-Path $基本フォルダー 'logs')"
