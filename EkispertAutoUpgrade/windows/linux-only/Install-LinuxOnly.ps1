[CmdletBinding()]
param(
    [switch]$LinuxOnly,
    [string]$SettingFile,
    [Alias('h')][switch]$Help
)

$ErrorActionPreference = 'Stop'
function ConvertTo-LinuxShellCommand {
    param([string]$Script)
    $payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Script.Replace("`r`n","`n")))
    "printf %s '$payload' | base64 -d | /bin/bash"
}

if ($Help) {
    '使用方法: Setup-EkispertAutoUpgrade.cmd -LinuxOnly'
    'SSH と su を使って Linux 本体と Web 管理画面を導入します。'
    exit 0
}
if (!$LinuxOnly) { throw 'Setup-EkispertAutoUpgrade.cmd -LinuxOnly を使用してください。' }
$bundle = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$config = Get-Content -LiteralPath $SettingFile -Raw | ConvertFrom-Json
$hostName = [string]$config.Linuxホスト
$user = [string]$config.Ssh利用者
$port = [int]$config.Sshポート
$pin = ([string]$config.ホスト鍵指紋).Trim()
$time = [string]$config.実行時刻
$web = if ($config.Web公開ホスト) { [string]$config.Web公開ホスト } else { $hostName }
$webPort = [int]$config.Web公開ポート
$apiPort = ([string]$config.Apiポート).Trim()
if ($apiPort -and ($apiPort -cnotmatch '^[1-9][0-9]{0,4}$' -or [int]$apiPort -gt 65535 -or $apiPort -eq '443')) {
    throw 'Apiポートには、Web 管理用の 443 を除く 1～65535 の TCP ポートを指定するか、空欄にしてください。'
}
if ($hostName -notmatch '^[A-Za-z0-9][A-Za-z0-9.:-]{0,252}$' -or
    $user -cnotmatch '^[a-z_][a-z0-9_-]{0,31}$' -or $user -ceq 'root' -or
    $port -lt 1 -or $port -gt 65535) {
    throw 'EkispertAutoUpgrade.config.json に Linux ホスト、SSH ポート、一般ユーザーを設定してください。'
}
if ($pin -and $pin -cnotmatch '^SHA256:[A-Za-z0-9+/]{43}$') {
    throw 'ホスト鍵指紋には SHA256 の指紋を設定してください。初回接続時に確認する場合は空欄にしてください。'
}
if ($web -notmatch '^[A-Za-z0-9](?:[A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$' -or
    $webPort -lt 1 -or $webPort -gt 65535 -or [int]$config.Webポート -ne 443 -or
    $time -notmatch '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$') {
    throw 'Web のホスト名または IPv4 アドレス、HTTPS ポート、実行時刻（HH:mm）を確認してください。'
}
$commands = @('ssh.exe','scp.exe','ssh-keygen.exe','tar.exe')
if ($pin) { $commands += 'ssh-keyscan.exe' }
foreach ($command in $commands) {
    Get-Command $command -CommandType Application -ErrorAction Stop | Out-Null
}

$vendor = 'exp-web-service-20261201_4939-linux_x86_64.tar.gz'
$vendorHash = 'a35b6b5b47e4cfcd00e42a351c75044752561ab548e61d4ad8c2fc9fc98a92ea'
$vendorPath = Join-Path $bundle "packages/$vendor"
if ((Get-FileHash -LiteralPath $vendorPath).Hash -ne $vendorHash) { throw '公式パッケージの SHA256 が一致しません。' }

$ticket = 'ekispert-linuxonly-' + [guid]::NewGuid().ToString('N')
$local = Join-Path ([IO.Path]::GetTempPath()) $ticket
$remote = "/tmp/$ticket"
$destination = "$user@$hostName"
$madeKey = $false
$enrolled = $false
$cleanupFailed = $false
New-Item -ItemType Directory -Path $local -ErrorAction Stop | Out-Null
try {
    $firstTrust = @()
    if ($pin) {
        $known = Join-Path $local 'known_hosts'
        $matched = $false
        foreach ($line in (& ssh-keyscan.exe -T 5 -p $port $hostName 2>$null)) {
            Set-Content -LiteralPath $known -Value $line -Encoding ascii
            $digest = & ssh-keygen.exe -lf $known -E sha256 2>$null
            if ($LASTEXITCODE -eq 0 -and ($digest -split '\s+')[1] -ceq $pin) {
                $matched = $true
                break
            }
        }
        if (!$matched) { throw 'SSH のホスト鍵指紋が一致しません。接続先のサーバーを確認してください。' }
    }
    else {
        $sshDirectory = Join-Path $env:USERPROFILE '.ssh'
        New-Item -ItemType Directory -Path $sshDirectory -Force | Out-Null
        $known = Join-Path $sshDirectory 'known_hosts'
        $firstTrust = @('-o','StrictHostKeyChecking=ask')
    }
    $options = Join-Path $local 'ssh.conf'
    $knownForSsh = $known.Replace('\','/')
    @"
Host *
    UserKnownHostsFile "$knownForSsh"
    GlobalKnownHostsFile "$knownForSsh"
    StrictHostKeyChecking yes
    UpdateHostKeys no
    ConnectTimeout 15
    NumberOfPasswordPrompts 1
    ForwardAgent no
"@ | Set-Content -LiteralPath $options -Encoding utf8NoBOM
    $common = @('-F', $options)
    $key = Join-Path $local 'ephemeral'
    & ssh-keygen.exe -q -t ed25519 -N '' -f $key -C $ticket
    if ($LASTEXITCODE) { throw '一時 SSH 鍵を作成できませんでした。' }
    $publicKey = (Get-Content -LiteralPath "$key.pub" -Raw).Trim()
    if ($publicKey -cnotmatch '^ssh-ed25519 [A-Za-z0-9+/=]+ ekispert-linuxonly-[a-f0-9]{32}$') {
        throw '作成した SSH 公開鍵の形式が正しくありません。'
    }
    $keyBlob = ($publicKey -split ' ')[1]
    $tool = Join-Path $local 'tool.tar'
    $linux = Join-Path $bundle 'linux'
    $source = @('-C',$linux,'bootstrap.sh','ekispert-update.sh','install-web-service.sh','web',
        '-C',$bundle,'README.md','UPDATELOG.txt','本番導入チェックリスト.txt','docs')
    & tar.exe -cf $tool @source
    if ($LASTEXITCODE) { throw 'Linux 導入用のファイルを準備できませんでした。' }
    $toolHash = (Get-FileHash -LiteralPath $tool).Hash.ToLowerInvariant()

    $register = @'
set -eu
umask 077
mkdir -- '__REMOTE__'
mkdir -p -- "$HOME/.ssh"
auth="$HOME/.ssh/authorized_keys"
test ! -L "$auth"
if test -s "$auth" && [ "$(tail -c 1 "$auth" | wc -l)" -eq 0 ]; then printf '\n' >> "$auth"; fi
expiry=$(date -d '+30 minutes' +%Y%m%d%H%M%S)
printf '%s %s\n' "no-agent-forwarding,no-port-forwarding,no-X11-forwarding,no-user-rc,expiry-time=\"$expiry\"" '__KEY__' >> "$auth"
chmod 600 "$auth"
'@.Replace('__REMOTE__',$remote).Replace('__KEY__',$publicKey).Replace("`r`n","`n")
    $keySsh = @('-i',$key,'-o','IdentitiesOnly=yes','-o','BatchMode=yes')
    if (!$pin) {
        Write-Host 'SSH が未登録のホスト鍵を表示した場合は、接続先と指紋を照合してから確認してください。'
    }
    Write-Host 'SSH の入力欄が表示されたら、Linux 一般ユーザーのパスワードを入力してください。'
    $madeKey = $true
    & ssh.exe @firstTrust @common -p $port -o PubkeyAuthentication=no $destination (ConvertTo-LinuxShellCommand $register)
    if ($LASTEXITCODE) { throw 'Linux 一般ユーザーでの SSH 接続または一時アクセスの設定に失敗しました。' }
    $enrolled = $true

    $scpHost = if ($hostName.Contains(':')) { "[$hostName]" } else { $hostName }
    $path = "$user@${scpHost}:$remote/"
    Write-Host 'Linux 導入用ファイルと公式データを転送しています。'
    & scp.exe @common @keySsh -P $port $tool $vendorPath $path
    if ($LASTEXITCODE) { throw 'Linux へのファイル転送に失敗しました。' }
    $webAuto = if ($config.Web自動インストールを非表示 -eq $false) { 'yes' } else { 'no' }
    $webUpload = if ($config.Webアップロード欄を初期表示 -eq $false) { 'no' } else { 'yes' }
    $rootScript = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'install-root.sh')).Replace("`r`n","`n")
    $prelude = "set -- '$remote' '$toolHash' '$vendor' '$vendorHash' '$web' '$time' '$webAuto' '$webUpload' '$apiPort'"
    $rootCommand = 'LC_ALL=C su - root -c "' + (ConvertTo-LinuxShellCommand "$prelude`n$rootScript") + '"'
    Write-Host 'su の入力欄が表示されたら、Linux の root パスワードを入力してください。'
    & ssh.exe @common @keySsh -tt -p $port $destination $rootCommand
    if ($LASTEXITCODE) { throw 'Linux の導入が完了しませんでした。上の Linux 側の出力を確認してください。' }
}
finally {
    if ($madeKey) {
        $cleanup = @'
set -eu
auth="$HOME/.ssh/authorized_keys"
if test -f "$auth" && test ! -L "$auth"; then
  tmp=$(mktemp "$HOME/.ssh/ekispert-key.XXXXXXXX")
  trap 'rm -f -- "$tmp"' EXIT
  awk -v ticket='__TICKET__' -v blob='__BLOB__' '!(NF >= 3 && $NF == ticket && $(NF-1) == blob)' "$auth" > "$tmp"
  chmod 600 "$tmp"
  mv -f -- "$tmp" "$auth"
fi
rm -rf -- '__REMOTE__'
'@.Replace('__TICKET__',$ticket).Replace('__BLOB__',$keyBlob).Replace('__REMOTE__',$remote).Replace("`r`n","`n")
        & ssh.exe @common @keySsh -p $port $destination (ConvertTo-LinuxShellCommand $cleanup) 2>&1 | Out-Null
        if ($LASTEXITCODE -and $enrolled) {
            $cleanupFailed = $true
            Write-Warning 'Linux 側の一時ファイルと鍵の削除を確認できませんでした。一時 SSH 鍵には有効期限があります。'
        }
    }
    foreach ($file in 'known_hosts','ssh.conf','ephemeral','ephemeral.pub','tool.tar') {
        $filePath = Join-Path $local $file
        if (Test-Path -LiteralPath $filePath) { Remove-Item -LiteralPath $filePath -Force }
    }
    [IO.Directory]::Delete($local)
}
if ($cleanupFailed) { throw 'Linux サービスは導入済みです。一時 SSH アクセスの削除を確認できませんでした。' }
$urlPort = if ($webPort -eq 443) { '' } else { ":${webPort}" }
Write-Host "Web 管理画面: https://${web}${urlPort}/"
