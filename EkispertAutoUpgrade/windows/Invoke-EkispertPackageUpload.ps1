[CmdletBinding()]
param([Parameter(Mandatory)][string]$設定パス)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$UTF8エンコーディング = [Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $UTF8エンコーディング
[Console]::OutputEncoding = $UTF8エンコーディング
$OutputEncoding = $UTF8エンコーディング

function 月次ログへ記録する {
    param([string]$レベル, [string]$内容)
    $ログフォルダー = Join-Path $設定.基本フォルダー 'logs'
    New-Item -ItemType Directory -Force -Path $ログフォルダー | Out-Null
    $ログファイル = Join-Path $ログフォルダー ((Get-Date).ToString('yyyy-MM') + '.log')
    Add-Content -LiteralPath $ログファイル -Value ('{0} [{1}] [送信] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $レベル, $内容) -Encoding utf8
}

function ロックされていないか確認する {
    param([IO.FileInfo]$ファイル)
    try {
        $ストリーム = [IO.File]::Open($ファイル.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
        $ストリーム.Dispose()
        $初期サイズ = $ファイル.Length
        Start-Sleep -Seconds 5
        return $初期サイズ -eq (Get-Item -LiteralPath $ファイル.FullName).Length
    }
    catch { return $false }
}

function 安全なSsh実行 {
    param([string]$命令)
    $結果 = & ssh.exe -i $設定.秘密鍵パス -p $設定.Sshポート -o "UserKnownHostsFile=$($設定.既知鍵パス)" -o StrictHostKeyChecking=yes -o BatchMode=yes "$($設定.Ssh利用者)@$($設定.Linuxホスト)" $命令 2>&1
    if ($LASTEXITCODE -ne 0) { throw "SSH 実行に失敗しました: $($結果 -join ' ')" }
    return $結果
}

function Root命令を作成する {
    param([ValidateSet('sudo', 'su')][string]$方式, [string]$命令)
    $命令Base64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($命令))
    if ($方式 -eq 'sudo') { return "printf '%s' '$命令Base64' | base64 -d | sudo -n bash" }
    return "su - root -c `"printf '%s' '$命令Base64' | base64 -d | bash`" </dev/null"
}

if (-not (Test-Path -LiteralPath $設定パス -PathType Leaf)) { throw '設定ファイルが見つかりません。' }
$設定 = Get-Content -LiteralPath $設定パス -Raw | ConvertFrom-Json
月次ログへ記録する 'INFO' "確認開始: $($設定.監視フォルダー)"
$対象一覧 = Get-ChildItem -LiteralPath $設定.監視フォルダー -File -Filter 'exp-web-service-*-linux_x86_64.tar.gz' | Sort-Object LastWriteTime
if (-not $対象一覧) { 月次ログへ記録する 'INFO' '更新対象はありません。'; exit 0 }

foreach ($対象 in $対象一覧) {
    if (-not (ロックされていないか確認する $対象)) { 月次ログへ記録する 'WARN' "コピー中またはロック中のため保留: $($対象.Name)"; continue }
    $ハッシュ = (Get-FileHash -LiteralPath $対象.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    月次ログへ記録する 'INFO' "送信開始: $($対象.Name), SHA256=$ハッシュ"
    $Linux提権方式 = if ($設定.PSObject.Properties.Name -contains 'Linux提権方式') { [string]$設定.Linux提権方式 } else { 'sudo' }
    $受信専用 = $Linux提権方式 -eq 'inbox'
    $転送中 = if ($受信専用) {
        "$($設定.リモート受信フォルダー)/.upload-$([guid]::NewGuid().ToString('N')).part"
    } else {
        "$($設定.リモート一時送信フォルダー)/$($対象.Name).part"
    }
    try {
        if (!$受信専用) {
            安全なSsh実行 "mkdir -p '$($設定.リモート一時送信フォルダー)'" | Out-Null
            安全なSsh実行 (Root命令を作成する $Linux提権方式 "mkdir -p '$($設定.リモート受信フォルダー)'") | Out-Null
        }
        $server = if ($設定.Linuxホスト.Contains(':')) { "[$($設定.Linuxホスト)]" } else { $設定.Linuxホスト }
        & scp.exe -i $設定.秘密鍵パス -P $設定.Sshポート -o "UserKnownHostsFile=$($設定.既知鍵パス)" -o StrictHostKeyChecking=yes -o BatchMode=yes $対象.FullName "$($設定.Ssh利用者)@${server}:$転送中" 2>&1 | ForEach-Object { 月次ログへ記録する 'INFO' "SCP: $_" }
        if ($LASTEXITCODE -ne 0) { throw 'SCP が失敗しました。' }
        $検証結果 = 安全なSsh実行 "sha256sum '$転送中'"
        if (($検証結果 -join ' ') -notmatch [regex]::Escape($ハッシュ)) { throw 'Linux 側の SHA256 が一致しません。' }
        $移動命令 = "mv -fT -- '$転送中' '$($設定.リモート受信フォルダー)/$($対象.Name)'"
        if (!$受信専用) { $移動命令 = Root命令を作成する $Linux提権方式 $移動命令 }
        安全なSsh実行 $移動命令 | Out-Null
        $退避先 = Join-Path (Join-Path $設定.基本フォルダー 'archive') (Get-Date -Format 'yyyy-MM')
        New-Item -ItemType Directory -Force -Path $退避先 | Out-Null
        Move-Item -LiteralPath $対象.FullName -Destination (Join-Path $退避先 $対象.Name) -Force
        月次ログへ記録する 'INFO' "送信とローカル退避が完了: $($対象.Name)"
    }
    catch {
        月次ログへ記録する 'ERROR' "送信失敗: $($対象.Name), $($_.Exception.Message)"
        if ($受信専用) {
            try { 安全なSsh実行 "rm -f -- '$転送中'" | Out-Null }
            catch { 月次ログへ記録する 'WARN' '転送途中ファイルの削除を確認できませんでした。' }
        }
    }
}
