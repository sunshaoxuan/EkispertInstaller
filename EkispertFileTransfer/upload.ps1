# ========== 設定 ==========
$BaseDir = "C:\EkispertFileTransfer"

$SourceDir = Join-Path $BaseDir "source"
$BackupDir = Join-Path $BaseDir "backup"
$LogDir = Join-Path $BaseDir "logs"
$PrivateKey = Join-Path $BaseDir "ssh\id_rsa"

$HostName = "192.168.20.54"
$Port = 7022
$UserName = "root"

$RemotePath = "/opt/ekispert-install/updates"

# ========== ディレクトリ作成 ==========
New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

# ========== ログ出力 ==========
$LogFile = Join-Path $LogDir ("Transfer_" + (Get-Date -Format "yyyyMMdd") + ".log")

function Write-Log {
    param(
        [string]$Level,
        [string]$Message
    )

    $Time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "$Time [$Level] $Message" | Out-File -FilePath $LogFile -Append -Encoding utf8
	
	Write-Host "[$Level] $Message"
}

$LocalHostName = [System.Net.Dns]::GetHostName()
try {
    $LocalIPs = (
        Get-NetIPAddress -AddressFamily IPv4 |
        Where-Object {
            $_.IPAddress -ne '127.0.0.1' -and
            $_.IPAddress -notlike '169.254.*'
        }
    ).IPAddress -join ', '
}
catch {
    $LocalIPs = "Unknown"
}

Write-Log "INFO" "========== Job Start =========="
Write-Log "INFO" "実行サーバー：$LocalHostName"
Write-Log "INFO" "実行サーバーIP：$LocalIPs"

Write-Log "INFO" "送信元：$SourceDir"
Write-Log "INFO" "送信先：$RemotePath"

Write-Log "INFO" "接続先Host：$HostName"
Write-Log "INFO" "接続先Port：$Port"


$Files = Get-ChildItem $SourceDir -File

if ($Files.Count -eq 0) {
    Write-Log "INFO" "アップロード対象ファイルなし"
	Write-Log "INFO" "========== Job End =========="
    exit
}

# アップロード成功フラグ
$UploadSuccess = $false

# ========== ファイル処理 ==========
Get-ChildItem $SourceDir -File | ForEach-Object {
    $File = $_
	
    # ファイルロック確認
    try {
        $Stream = [System.IO.File]::Open(
            $File.FullName,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::None
        )
        $Stream.Close()
    }
    catch {
        Write-Log "WARN" "ファイルロック中：$($File.FullName)"
        continue
    }
	
    # ファイルサイズ確認
	try {
		$Size1 = $File.Length
		Start-Sleep -Seconds 10
		$Size2 = (Get-Item $File.FullName).Length
		if ($Size1 -ne $Size2) {
			Write-Log "WARN" "ファイルコピー中：$($File.FullName)"
			continue
		}
	}
	catch {
		Write-Log "ERROR" "ファイルチェック失敗：$($File.FullName)"
		continue
	}
	
    try {
        Write-Log "INFO" "アップロード開始：$($File.Name)"

        & scp -i $PrivateKey -P $Port -o StrictHostKeyChecking=no "$($File.FullName)" "${UserName}@${HostName}:${RemotePath}/" 2>&1 | Out-File -FilePath $LogFile -Append -Encoding utf8

        if ($LASTEXITCODE -eq 0) {
			
			$UploadSuccess = $true
			
			$BackupSubDir = Join-Path $BackupDir (Get-Date -Format "yyyyMMdd")
			New-Item -ItemType Directory -Force -Path $BackupSubDir | Out-Null
			try {
				Move-Item $File.FullName (Join-Path $BackupSubDir $File.Name) -Force
				Write-Log "INFO" "アップロード成功：$($File.Name)"
				Write-Log "INFO" "backupフォルダへ移動：$($File.FullName)"
			}
			catch {
				Write-Log "ERROR" "backupフォルダへ移動：$($File.Name) $_"
			}
        } else {
            Write-Log "ERROR" "アップロード失敗（SCPエラー）：$($File.Name)"
        }
    } catch {
        Write-Log "ERROR" "例外発生：$($File.Name) $_"
    }
}

# ========== Linuxインストール ==========
if ($UploadSuccess) {
    Write-Log "INFO" "インストール開始"

	# update.sh は通常の差分アップデートではなく、
	# 「停止 → 削除 → 再インストール → 起動 → 検証」の
	# リデプロイ（再配置）方式で処理を行う。
	#
	# 処理概要：
	# 1. 環境チェック
	# 2. 既存環境のバックアップ（失敗しても継続）
	# 3. サービス停止（失敗しても継続）
	# 4. 既存バージョンの削除
	# 5. 新バージョンのインストール
	# 6. サービス起動
	# 7. 動作検証
	#
	# そのため、初回導入時およびバージョンアップ時の
	# 両方で利用可能な構成となっている。
    & ssh -i $PrivateKey -p $Port -o StrictHostKeyChecking=no "${UserName}@${HostName}" "bash /opt/ekispert-install-kit/update.sh" 2>&1

    
	if ($LASTEXITCODE -eq 0) {

		Write-Log "INFO" "インストール成功"

		Write-Log "INFO" "定期更新設定開始"

		& ssh -i $PrivateKey -p $Port -o StrictHostKeyChecking=no "${UserName}@${HostName}" "bash /opt/ekispert-install-kit/schedule.sh" 2>&1

		if ($LASTEXITCODE -eq 0) {
			Write-Log "INFO" "定期更新設定成功"
		}
		else {
			Write-Log "ERROR" "定期更新設定失敗"
		}

	}
	else {
		Write-Log "ERROR" "インストール失敗"
	}
	
} else {
    Write-Log "INFO" "アップロード成功ファイルなしのため、インストールをスキップ"
}

Write-Log "INFO" "========== Job End =========="