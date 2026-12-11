$ErrorActionPreference = 'Stop'

$ルート = Split-Path $PSScriptRoot -Parent
$対象 = @(
    (Join-Path $ルート 'Setup-EkispertAutoUpgrade.cmd'),
    (Join-Path $ルート 'Uninstall-EkispertAutoUpgrade.cmd')
)

foreach ($ファイル in $対象) {
    $バイト = [IO.File]::ReadAllBytes($ファイル)
    if ($バイト | Where-Object { $_ -gt 127 }) { throw "$ファイル は ASCII ではありません。" }
    for ($位置 = 0; $位置 -lt $バイト.Length; $位置++) {
        if ($バイト[$位置] -eq 10 -and ($位置 -eq 0 -or $バイト[$位置 - 1] -ne 13)) {
            throw "$ファイル に CRLF ではない改行があります。"
        }
    }
    $内容 = [Text.Encoding]::ASCII.GetString($バイト)
    if ($内容 -notmatch 'pwsh\.exe -NoProfile -ExecutionPolicy Bypass -File') { throw "$ファイル の PowerShell 入口が不正です。" }
    if ($内容 -match '設定ファイル|完全削除|駅すぱあと本体も削除') { throw "$ファイル に日文引数または駅すぱあと本体の削除引数が残っています。" }

    $一時ファイル = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName() + '.cmd')
    try {
        $試験内容 = [regex]::Replace($内容, '(?m)^pwsh\.exe .+$', 'echo CMD_PARSE_OK')
        [IO.File]::WriteAllText($一時ファイル, $試験内容, [Text.Encoding]::ASCII)
        $結果 = & cmd.exe /d /c $一時ファイル 2>&1
        if ($LASTEXITCODE -ne 0 -or ($結果 -join "`n") -notmatch 'CMD_PARSE_OK') { throw "$ファイル を cmd.exe で解析できません。" }
    }
    finally {
        Remove-Item -LiteralPath $一時ファイル -Force -ErrorAction SilentlyContinue
    }
}

$導入内容 = Get-Content -LiteralPath (Join-Path $ルート 'windows\setup\Install-EkispertAutoUpgrade.ps1') -Raw
if ($導入内容 -notmatch 'Join-Path \$配布ルート ''EkispertAutoUpgrade\.config\.json''') { throw '同梱設定ファイルの自動読込がありません。' }
if (Test-Path -LiteralPath (Join-Path $ルート 'Install-EkispertAutoUpgrade.ps1')) { throw '導入 PowerShell が配布ルートに露出しています。' }
if (Test-Path -LiteralPath (Join-Path $ルート 'Uninstall-EkispertAutoUpgrade.ps1')) { throw '削除 PowerShell が配布ルートに露出しています。' }

Write-Output 'CMD 入口テスト: 合格'
