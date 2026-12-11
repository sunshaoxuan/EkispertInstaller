$ErrorActionPreference = 'Stop'

$ルート = Split-Path $PSScriptRoot -Parent
$導入スクリプト = Get-Content -LiteralPath (Join-Path $ルート 'windows\setup\Install-EkispertAutoUpgrade.ps1') -Raw
$設定 = Get-Content -LiteralPath (Join-Path $ルート 'EkispertAutoUpgrade.config.json') -Raw | ConvertFrom-Json

if ($設定.Windows送信時刻 -ne '02:00') { throw 'Windows 送信時刻の既定値が 02:00 ではありません。' }
if ($設定.実行時刻 -ne '03:00') { throw 'Linux 実行時刻の既定値が 03:00 ではありません。' }
if (-not $導入スクリプト.Contains("ParseExact(`$Windows送信時刻, 'HH:mm'")) {
    throw 'Windows 定期タスクが Windows送信時刻を使用していません。'
}
if (-not $導入スクリプト.Contains("--time '`$実行時刻'")) {
    throw 'Linux timer が実行時刻を使用していません。'
}
if (-not $導入スクリプト.Contains('Windows送信時刻 = $Windows送信時刻')) {
    throw '導入済み設定へ Windows送信時刻が保存されません。'
}

Write-Host 'Windows 送信時刻と Linux 実行時刻の分離を確認しました。'
