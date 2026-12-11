# 駅すぱあと Linux インストールキット

生成日：2026-05-26

## 内容

- `files/packages/exp-web-service-20260601_4796-linux_x86_64.tar.gz`：検証済みインストーラ。
- `files/config/eeed.conf`：検証環境で生成された設定ファイルの控え。
- `files/config/eeed.init.d`：検証環境で生成された起動スクリプトの控え。
- `files/logs/`：インストール、アンインストール、アップデート、dataversion、経路探索の検証ログ。
- `install.sh`：Red Hat 用インストールスクリプト。
- `update.sh`：Red Hat 用アップデートスクリプト。
- `schedule.sh`：Red Hat 用定期アップデート設定スクリプト。
- `uninstall.sh`：Red Hat 用アンインストールスクリプト。
- `docs/ekispert-intranet-linux-install.md`：インストール手順書。
- `docs/ekispert-intranet-linux-environment.md`：検証環境記録。
- `docs/ekispert-route-test-report.md`：大森(東京都) から 谷町四丁目 までの経路探索テスト報告書。
- `checksums/sha256-all.txt`：キット内ファイルの SHA256 一覧。

## 検証済みアクセス

```text
http://<SERVER_IP_OR_FQDN>:4747/v1/xml/dataversion
```

## 検証済みバージョン

```text
apiVersion="1.27.0.0"
engineVersion="202606_01a"
```

## スクリプト実行例

顧客環境では `<SERVER_IP_OR_FQDN>`、`<SSH_USER>`、`<INSTALL_PACKAGE>` を現地値に置き換えること。

インストール：

```bash
sudo bash install.sh
```

アップデート：

```bash
sudo bash update.sh
```

Linux 版の更新では、提供された新しい `exp-web-service-[YYYYMMDD_XXX]-linux_x86_64.tar.gz` をアップデート用ファイルとして使用する。単独の差分データファイルは前提にしない。

任意のフォルダから手動で最新 tgz を探してアップデート：

```bash
sudo bash update.sh --scan-dir /opt/ekispert-install/updates --min-age-seconds 0
```

定期アップデート設定：

```bash
sudo bash schedule.sh --install --scan-dir /opt/ekispert-install/updates --minute '*/10'
```

定期実行時は、対象フォルダに tgz が存在しない場合は何も変更せず正常終了する。tgz が存在する場合は最新ファイルを使用してアップデートし、成功後に使用済みファイルをアーカイブへ移動する。

アンインストール：

```bash
sudo bash uninstall.sh
```

## 検証結果

検証環境で以下を確認済み。

- アンインストールスクリプト
- インストールスクリプト
- アップデートスクリプト
- dataversion 外部アクセス
- 東京から新宿の経路探索
- 大森(東京都) から 谷町四丁目 の経路探索

正式導入前には、導入当日の改訂情報とダウンロード先を再確認すること。

