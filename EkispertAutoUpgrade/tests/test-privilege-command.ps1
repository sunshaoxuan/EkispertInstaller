$ErrorActionPreference = 'Stop'

$ルート = Split-Path $PSScriptRoot -Parent
$対象 = @(
    (Join-Path $ルート 'windows\setup\Install-EkispertAutoUpgrade.ps1'),
    (Join-Path $ルート 'windows\setup\Uninstall-EkispertAutoUpgrade.ps1'),
    (Join-Path $ルート 'windows\Invoke-EkispertPackageUpload.ps1')
)
$元命令 = "printf '日本語と引用符'`ntrue"

foreach ($ファイル in $対象) {
    $トークン = $null
    $解析エラー = $null
    $構文木 = [System.Management.Automation.Language.Parser]::ParseFile($ファイル, [ref]$トークン, [ref]$解析エラー)
    if ($解析エラー.Count) { throw "$ファイル の構文解析に失敗しました。" }
    $関数 = $構文木.FindAll({ param($要素) $要素 -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $要素.Name -eq 'Root命令を作成する' }, $true)
    if ($関数.Count -ne 1) { throw "$ファイル の Root命令を作成する が一意ではありません。" }
    . ([scriptblock]::Create($関数[0].Extent.Text))

    foreach ($方式 in @('sudo', 'su')) {
        $生成命令 = Root命令を作成する $方式 $元命令
        if ($生成命令 -notmatch "base64 -d") { throw "$ファイル の $方式 命令に base64 復号がありません。" }
        if ($方式 -eq 'sudo' -and $生成命令 -notmatch 'sudo -n bash$') { throw "$ファイル の sudo 命令が不正です。" }
        if ($方式 -eq 'su' -and $生成命令 -notmatch '^su - root -c ".+" </dev/null$') { throw "$ファイル の su 命令が不正です。" }
        if ($生成命令 -notmatch "printf '%s' '([^']+)'") { throw "$ファイル の Base64 を取得できません。" }
        $復号結果 = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Matches[1]))
        if ($復号結果 -ne $元命令) { throw "$ファイル の $方式 命令が元の命令と一致しません。" }
    }
}

$導入内容 = Get-Content -LiteralPath (Join-Path $ルート 'windows\setup\Install-EkispertAutoUpgrade.ps1') -Raw
if ($導入内容 -notmatch "su - root -c 'true' </dev/null") { throw '免パスワード su の検出処理がありません。' }
if ($導入内容 -notmatch 'Linux提権方式') { throw '提権方式の保存処理がありません。' }

Write-Output '提権命令テスト: 合格'
