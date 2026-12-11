# 駅すぱあと自動アップグレードツール Linux 版 1.0.31

駅すぱあと本体と HTTPS 管理を Linux サーバーに設置します。ブラウザーから更新パッケージのアップロード、実行履歴の表示と経路探索の確認ができます。

## 導入

Red Hat 系 x86_64 の systemd 対応環境で、一般ユーザーから `su -` などにより root へ切り替えます。アーカイブを展開したディレクトリーで、Web アクセスに使用する実際の DNS 名または IPv4 アドレスを指定します。

```bash
bash Install-EkispertAutoUpgrade.sh --web-host ekispert.example.internal
```

新規環境には同梱データ `20261201_4939` を導入します。既存の駅すぱあとがポート 4747 で正常応答する場合は、データを維持したまま管理機能を構成します。Linux の更新確認は既定で毎日 03:00 です。変更する場合は `--time HH:mm` を指定します。

完了後、表示された HTTPS URL をブラウザーで開きます。Web ユーザー名は `admin` です。パスワードはサーバーで `cat /opt/ekispert-auto-upgrade/web/admin-login` を root として実行して確認します。使用するブラウザーには、信頼できる方法でサーバーの CA 証明書 `/opt/ekispert-auto-upgrade/web/certs/ca.crt` を配布してください。

[導入手順](docs/導入手順.md) と [日常運用](docs/お客様向け日常運用手順書.md) に詳細があります。
