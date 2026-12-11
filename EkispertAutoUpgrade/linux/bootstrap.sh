#!/usr/bin/env bash
set -Eeuo pipefail

KIT_DIR='/opt/ekispert-auto-upgrade'
STAGE=''
RUN_TIME='03:00'
INSTALL_WEB='no'
WEB_CERTIFICATE_HOST=''
SHOW_WEB_AUTO_INSTALL='no'
SHOW_WEB_UPLOAD='no'

usage() {
  cat <<'EOF'
使用方法: bootstrap.sh --stage 配布フォルダー [--time HH:mm] [--web] [--web-certificate-host ホスト名またはIPアドレス] [--show-web-auto-install] [--show-web-upload]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --stage) STAGE="${2:-}"; shift 2 ;;
    --time) RUN_TIME="${2:-}"; shift 2 ;;
    --web) INSTALL_WEB='yes'; shift ;;
    --web-certificate-host) WEB_CERTIFICATE_HOST="${2:-}"; shift 2 ;;
    --show-web-auto-install) SHOW_WEB_AUTO_INSTALL='yes'; shift ;;
    --show-web-upload) SHOW_WEB_UPLOAD='yes'; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "不明な引数です: $1"; usage; exit 2 ;;
  esac
done

if [ "$(id -u)" -ne 0 ]; then echo 'root 権限で実行してください。'; exit 1; fi
if [ -z "$STAGE" ] || [ ! -f "$STAGE/ekispert-update.sh" ]; then echo '配布フォルダーが不正です。'; exit 1; fi
if ! [[ "$RUN_TIME" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; then echo '実行時刻は HH:mm 形式で指定してください。'; exit 1; fi

mkdir -p "$KIT_DIR"/{inbox,archive,work,logs,history,web,docs}
LOG_FILE="$KIT_DIR/logs/$(date +%Y-%m).log"
log() { printf '%s [%s] [導入] %s\n' "$(date '+%F %T')" "$1" "$2" | tee -a "$LOG_FILE"; }
log INFO "Linux 導入開始: 実行時刻=$RUN_TIME, Web=$INSTALL_WEB, Web自動インストール表示=$SHOW_WEB_AUTO_INSTALL, Webアップロード初期表示=$SHOW_WEB_UPLOAD"

install -m 750 "$STAGE/ekispert-update.sh" "$KIT_DIR/ekispert-update.sh"
install -m 750 "$STAGE/install-web-service.sh" "$KIT_DIR/install-web-service.sh"
install -m 750 "$STAGE/bootstrap.sh" "$KIT_DIR/bootstrap.sh"
if [ -d "$STAGE/web" ]; then
  rm -f "$KIT_DIR/web/ekispert-web.socket" "$KIT_DIR/web/ekispert-web@.service"
  cp -a "$STAGE/web/." "$KIT_DIR/web/"
  chmod 750 "$KIT_DIR/web/web-handler.sh"
  chmod 640 "$KIT_DIR/web/ekispert-tls-proxy.service"
  chmod 750 "$KIT_DIR/web/ekispert-tls-proxy.pl"
fi

for document in README.md UPDATELOG.txt 本番導入チェックリスト.txt; do
  if [ ! -f "$STAGE/$document" ]; then echo "ヘルプ文書が見つかりません: $document"; exit 1; fi
  install -m 640 "$STAGE/$document" "$KIT_DIR/docs/$document"
done
for document in お客様向け日常運用手順書.md 導入手順.md 運用仕様.md 本番導入手順書.md; do
  if [ ! -f "$STAGE/docs/$document" ]; then echo "ヘルプ文書が見つかりません: docs/$document"; exit 1; fi
  install -m 640 "$STAGE/docs/$document" "$KIT_DIR/docs/$document"
done
log INFO 'Web ヘルプ文書を配置しました: 7 件'

cat > /etc/systemd/system/ekispert-auto-update.service <<EOF
[Unit]
Description=駅すぱあと自動アップデート

[Service]
Type=oneshot
ExecStart=$KIT_DIR/ekispert-update.sh --scheduled
EOF

IFS=':' read -r HOUR MINUTE <<< "$RUN_TIME"
cat > /etc/systemd/system/ekispert-auto-update.timer <<EOF
[Unit]
Description=駅すぱあと更新パッケージ確認タイマー

[Timer]
OnCalendar=*-*-* $HOUR:$MINUTE:00
Persistent=true
Unit=ekispert-auto-update.service

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now ekispert-auto-update.timer
log INFO '駅すぱあと更新タイマーを有効化しました。'

if [ "$INSTALL_WEB" = 'yes' ]; then
  WEB_AUTO_OPTION=()
  [ "$SHOW_WEB_AUTO_INSTALL" != 'yes' ] || WEB_AUTO_OPTION+=(--show-auto-install)
  [ "$SHOW_WEB_UPLOAD" != 'yes' ] || WEB_AUTO_OPTION+=(--show-upload)
  "$KIT_DIR/install-web-service.sh" --certificate-host "$WEB_CERTIFICATE_HOST" "${WEB_AUTO_OPTION[@]}"
  log INFO 'Web 更新画面を HTTPS 443 番ポートで有効化しました。'
fi
log INFO 'Linux 導入完了'
