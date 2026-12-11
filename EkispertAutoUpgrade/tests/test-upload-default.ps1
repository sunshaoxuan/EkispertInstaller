$ErrorActionPreference = 'Stop'

$ルート = Split-Path $PSScriptRoot -Parent
$設定 = Get-Content -Raw (Join-Path $ルート 'EkispertAutoUpgrade.config.json') | ConvertFrom-Json
$導入 = Get-Content -Raw (Join-Path $ルート 'windows\setup\Install-EkispertAutoUpgrade.ps1')
$Bootstrap = Get-Content -Raw (Join-Path $ルート 'linux\bootstrap.sh')
$Web導入 = Get-Content -Raw (Join-Path $ルート 'linux\install-web-service.sh')
$Web画面 = Get-Content -Raw (Join-Path $ルート 'linux\web\web-handler.sh')

if ($設定.モード -ne 'Web') { throw '顧客設定のモードが Web ではありません。' }
if (-not $設定.Webアップロード欄を初期表示) { throw 'アップロード欄の初期表示が有効ではありません。' }
if (-not $導入.Contains(' --show-web-upload')) { throw 'PowerShell から初期表示設定が渡されません。' }
if (-not $Bootstrap.Contains('--show-web-upload')) { throw 'bootstrap が初期表示設定を受け取りません。' }
if (-not $Web導入.Contains('WEB_UPLOAD_VISIBLE=%s')) { throw 'Linux 設定へ初期表示値が保存されません。' }
if (-not $Web画面.Contains('setHeroMode(uploadInitiallyVisible)')) { throw 'Web 画面が初期表示値を使用しません。' }

Write-Host 'Web アップロード欄の初期表示設定を確認しました。'
