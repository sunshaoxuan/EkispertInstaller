#!/usr/bin/env bash
set -Eeuo pipefail

KIT_DIR='/opt/ekispert-auto-upgrade'
REMOVE_EKISPERT='no'
PURGE='no'

usage() {
  cat <<'EOF'
使用方法: uninstall.sh [--remove-ekispert] [--purge]
  --remove-ekispert  駅すぱあと本体、設定、起動スクリプトを削除します。
  --purge            更新パッケージ、バックアップ、月次ログ、アップデート履歴を含めて削除します。
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --remove-ekispert) REMOVE_EKISPERT='yes'; shift ;;
    --purge) PURGE='yes'; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "不明な引数です: $1"; usage; exit 2 ;;
  esac
done

if [ "$(id -u)" -ne 0 ]; then echo 'root 権限で実行してください。'; exit 1; fi
log() { printf '%s [削除] %s\n' "$(date '+%F %T')" "$1"; }

log '駅すぱあと自動アップグレードの削除を開始します。'
systemctl disable --now ekispert-tls-proxy.service ekispert-auto-update.timer >/dev/null 2>&1 || true
systemctl stop ekispert-auto-update.service >/dev/null 2>&1 || true
rm -f /etc/systemd/system/ekispert-tls-proxy.service /etc/systemd/system/ekispert-auto-update.service /etc/systemd/system/ekispert-auto-update.timer /etc/systemd/system/ekispert-web.socket /etc/systemd/system/ekispert-web@.service
rm -f /etc/systemd/system/ekispert-tls-proxy.service.d/90-linux-profile.conf
rmdir /etc/systemd/system/ekispert-tls-proxy.service.d 2>/dev/null || true
rm -f /etc/sudoers.d/ekispert-auto-upgrade
systemctl daemon-reload
if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
  firewall-cmd --permanent --remove-port=443/tcp >/dev/null 2>&1 || true
  firewall-cmd --reload >/dev/null 2>&1 || true
fi
log 'HTTPS サービス、systemd タイマー、443 番ポートの設定を削除しました。'

if [ "$REMOVE_EKISPERT" = 'yes' ]; then
  service eeed stop >/dev/null 2>&1 || true
  EEE_D_PIDS="$(pgrep -f '^/usr/local/ekispert/eeed( |$)' || true)"
  if [ -n "$EEE_D_PIDS" ]; then
    kill $EEE_D_PIDS >/dev/null 2>&1 || true
    sleep 2
    EEE_D_PIDS="$(pgrep -f '^/usr/local/ekispert/eeed( |$)' || true)"
    [ -z "$EEE_D_PIDS" ] || kill -9 $EEE_D_PIDS >/dev/null 2>&1 || true
  fi
  if command -v chkconfig >/dev/null 2>&1; then chkconfig --del eeed >/dev/null 2>&1 || true; fi
  rm -rf /usr/local/ekispert
  rm -f /etc/eeed.conf /etc/init.d/eeed /etc/systemd/system/eeed.service /var/run/eeed.pid /run/eeed.pid
  systemctl daemon-reload
  if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
    firewall-cmd --permanent --remove-port=4747/tcp >/dev/null 2>&1 || true
    firewall-cmd --reload >/dev/null 2>&1 || true
  fi
  log '駅すぱあと本体、設定、起動スクリプトを削除しました。'
fi

if [ "$PURGE" = 'yes' ]; then
  if [ -L "$KIT_DIR" ]; then
    echo "導入キットのパスがシンボリックリンクのため削除を中止します: $KIT_DIR" >&2
    exit 1
  fi
  rm -rf "$KIT_DIR"
  log '更新パッケージ、バックアップ、月次ログ、アップデート履歴を含む導入キットを削除しました。'
else
  find "$KIT_DIR" -mindepth 1 -maxdepth 1 ! -name logs ! -name history -exec rm -rf {} + 2>/dev/null || true
  log '月次ログとアップデート履歴を残して導入キットの実行ファイルとデータを削除しました。'
fi
log '削除処理が完了しました。'
