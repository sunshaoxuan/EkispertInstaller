$ErrorActionPreference = 'Stop'

$ルート = Split-Path -Parent $PSScriptRoot
$導入 = Get-Content -LiteralPath (Join-Path $ルート 'windows\setup\Install-EkispertAutoUpgrade.ps1') -Raw
$削除 = Get-Content -LiteralPath (Join-Path $ルート 'windows\setup\Uninstall-EkispertAutoUpgrade.ps1') -Raw
$入口 = Get-Content -LiteralPath (Join-Path $ルート 'Setup-EkispertAutoUpgrade.cmd') -Raw

foreach ($必須 in @("Alias('FreshInstall')", '-完全削除 -RemoveSshKey', "Join-Path `$設定フォルダー 'recovery.json'", 'Remove-Item -LiteralPath $復旧設定パス', 'New-Item -ItemType Directory -Force -Path $監視フォルダー', '既存の導入設定を完全再インストールへ引き継ぎます', 'EkispertAutoUpgrade-reinstall-', 'Remove-Item -LiteralPath $再導入設定パス')) {
    if (-not $導入.Contains($必須)) { throw "完全再インストールに必要な処理がありません: $必須" }
}
if ($導入 -match '-完全削除 -RemoveSshKey[^\r\n]*-駅すぱあと本体も削除') { throw '完全再インストールが駅すぱあと本体を削除します。' }
if (-not $削除.Contains("Alias('RemoveSshKey')") -or -not $削除.Contains('remove-authorized-key.sh')) { throw 'SSH 公開鍵の削除処理がありません。' }
if (-not $入口.Contains('%*')) { throw 'セットアップ入口が完全再インストール引数を転送しません。' }
if ($入口 -notmatch '-SettingFile.+EkispertAutoUpgrade\.config\.json') { throw 'セットアップ入口の設定ファイル指定が不正です。' }

Write-Output '完全再インストール構成: PASS'
