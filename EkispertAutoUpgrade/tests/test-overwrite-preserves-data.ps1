$ErrorActionPreference = 'Stop'

$ルート = Split-Path $PSScriptRoot -Parent
$対象 = @(
    (Join-Path $ルート 'windows\setup\Install-EkispertAutoUpgrade.ps1'),
    (Join-Path $ルート 'linux\bootstrap.sh'),
    (Join-Path $ルート 'linux\install-web-service.sh')
)

foreach ($パス in $対象) {
    $内容 = Get-Content -Raw -LiteralPath $パス
    if ($内容 -match '(?im)^\s*rm\s+-(?:r|f|rf|fr)+\s+[^\r\n]*(?:logs|history|archive|inbox)') {
        throw "上書き導入処理に運用データの削除命令があります: $パス"
    }
    if ($内容 -match '(?i)Remove-Item[^\r\n]*(?:logs|history|archive|inbox)') {
        throw "上書き導入処理に Windows 運用データの削除命令があります: $パス"
    }
}

$Bootstrap = Get-Content -Raw -LiteralPath (Join-Path $ルート 'linux\bootstrap.sh')
if ($Bootstrap -notmatch 'mkdir -p "\$KIT_DIR"/\{[^\r\n]*inbox[^\r\n]*archive[^\r\n]*work[^\r\n]*logs[^\r\n]*history[^\r\n]*web[^\r\n]*\}') {
    throw 'Linux の運用データディレクトリーを保持する処理が見つかりません。'
}

Write-Host '上書き導入時のログ、履歴、アーカイブ、受信データ保持を確認しました。'
