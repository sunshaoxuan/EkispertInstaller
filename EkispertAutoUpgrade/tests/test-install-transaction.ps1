$ErrorActionPreference = 'Stop'
$ルート = Split-Path -Parent $PSScriptRoot
$スクリプト = Get-Content -LiteralPath (Join-Path $ルート 'windows\setup\Install-EkispertAutoUpgrade.ps1') -Raw

$Linux導入位置 = $スクリプト.IndexOf('リモート実行する @リモート実行引数 -命令 (Root命令を作成する $Linux提権方式 $Bootstrap命令)')
$設定保存位置 = $スクリプト.IndexOf('$設定 | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $設定パス -Encoding utf8')
$未完了判定位置 = $スクリプト.IndexOf('Get-ScheduledTask -TaskName $Windowsタスク名 -ErrorAction SilentlyContinue')

if ($Linux導入位置 -lt 0 -or $設定保存位置 -lt 0 -or $設定保存位置 -lt $Linux導入位置) {
    throw 'Linux 導入成功前に Windows 設定が保存される構造です。'
}
if ($未完了判定位置 -lt 0) {
    throw '未完了導入の再開判定が見つかりません。'
}

Write-Output '導入トランザクションと未完了再開: PASS'
