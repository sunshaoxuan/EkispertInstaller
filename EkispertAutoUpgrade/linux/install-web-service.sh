#!/usr/bin/env bash
set -Eeuo pipefail

KIT_DIR="${EKISPERT_KIT_DIR:-/opt/ekispert-auto-upgrade}"
SYSTEMD_DIR="${EKISPERT_SYSTEMD_DIR:-/etc/systemd/system}"
TLS_PORT="${EKISPERT_TLS_PORT:-443}"
PORT_RELEASE_ATTEMPTS="${EKISPERT_PORT_RELEASE_ATTEMPTS:-10}"
CERTIFICATE_HOST=''
SHOW_AUTO_INSTALL='no'
SHOW_UPLOAD='no'
while [ "$#" -gt 0 ]; do
  case "$1" in
    --certificate-host) CERTIFICATE_HOST="${2:-}"; shift 2 ;;
    --show-auto-install) SHOW_AUTO_INSTALL='yes'; shift ;;
    --show-upload) SHOW_UPLOAD='yes'; shift ;;
    *) echo "不明な引数です: $1"; exit 2 ;;
  esac
done
if [ "$(id -u)" -ne 0 ]; then echo 'root 権限で実行してください。'; exit 1; fi
WEB_DEPENDENCIES_READY='yes'
for command_name in openssl perl ss; do
  if ! command -v "$command_name" >/dev/null 2>&1; then WEB_DEPENDENCIES_READY='no'; fi
done
if command -v perl >/dev/null 2>&1 && ! perl -MIO::Socket::SSL -e 1 >/dev/null 2>&1; then
  WEB_DEPENDENCIES_READY='no'
fi
if [ "$WEB_DEPENDENCIES_READY" != 'yes' ]; then
  if ! command -v dnf >/dev/null 2>&1; then
    echo 'Web 方式の依存パッケージを自動導入するための dnf が見つかりません。'
    exit 1
  fi
  echo 'Web 方式の依存パッケージを導入します: perl perl-IO-Socket-SSL openssl iproute'
  if ! dnf install -y perl perl-IO-Socket-SSL openssl iproute; then
    echo 'Web 方式の依存パッケージを導入できませんでした。Red Hat のリポジトリー設定を確認してください。'
    exit 1
  fi
fi
for command_name in bash systemctl sha256sum head mktemp openssl perl ss; do
  if ! command -v "$command_name" >/dev/null 2>&1; then echo "必要な Red Hat 標準コマンドが見つかりません: $command_name"; exit 1; fi
done
if ! perl -MIO::Socket::SSL -e 1 >/dev/null 2>&1; then echo 'Perl の IO::Socket::SSL が見つかりません。Red Hat の Perl SSL モジュールを導入してください。'; exit 1; fi
if [ -n "$CERTIFICATE_HOST" ] && ! [[ "$CERTIFICATE_HOST" =~ ^[A-Za-z0-9.-]+$ ]]; then echo '証明書のホスト名または IP アドレスが不正です。'; exit 1; fi
mkdir -p "$KIT_DIR/web"
rm -f "$KIT_DIR/web/credentials.conf"
printf 'WEB_AUTO_INSTALL_VISIBLE=%s\nWEB_UPLOAD_VISIBLE=%s\n' "$SHOW_AUTO_INSTALL" "$SHOW_UPLOAD" > "$KIT_DIR/web/settings.conf"
chmod 600 "$KIT_DIR/web/settings.conf"
PREVIOUS_TLS_ACTIVE='no'
if systemctl is-active --quiet ekispert-tls-proxy.service 2>/dev/null; then PREVIOUS_TLS_ACTIVE='yes'; fi
restore_previous_service() {
  local result=$?
  if [ "$result" -ne 0 ] && [ "$PREVIOUS_TLS_ACTIVE" = 'yes' ]; then
    systemctl start ekispert-tls-proxy.service >/dev/null 2>&1 || true
  fi
  exit "$result"
}
trap restore_previous_service EXIT
systemctl stop ekispert-tls-proxy.service >/dev/null 2>&1 || true
systemctl disable ekispert-tls-proxy.service >/dev/null 2>&1 || true
systemctl stop ekispert-web.socket >/dev/null 2>&1 || true
systemctl disable ekispert-web.socket >/dev/null 2>&1 || true
for ((attempt = 1; attempt <= PORT_RELEASE_ATTEMPTS; attempt++)); do
  if ! ss -H -ltn "sport = :$TLS_PORT" | grep -q .; then break; fi
  sleep 1
done
if ss -H -ltn "sport = :$TLS_PORT" | grep -q .; then echo "HTTPS ポート $TLS_PORT は本ツール以外のサービスが使用しています。"; exit 1; fi
CERT_DIR="$KIT_DIR/web/certs"
CERT_FILE="$CERT_DIR/server.crt"
KEY_FILE="$CERT_DIR/server.key"
CA_CERT_FILE="$CERT_DIR/ca.crt"
CA_KEY_FILE="$CERT_DIR/ca.key"
CERT_VERSION_FILE="$CERT_DIR/version"
mkdir -p "$CERT_DIR"
if [ ! -f "$CERT_FILE" ] || [ ! -f "$KEY_FILE" ] || [ ! -f "$CA_CERT_FILE" ] || [ "$(cat "$CERT_VERSION_FILE" 2>/dev/null || true)" != '2' ]; then
  SAN_ITEMS=''
  for host in $CERTIFICATE_HOST $(hostname -I 2>/dev/null || true); do
    [ -n "$host" ] || continue
    if [[ "$host" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then SAN_ITEMS="${SAN_ITEMS:+$SAN_ITEMS,}IP:$host"; else SAN_ITEMS="${SAN_ITEMS:+$SAN_ITEMS,}DNS:$host"; fi
  done
  [ -n "$SAN_ITEMS" ] || SAN_ITEMS='DNS:localhost,IP:127.0.0.1'
  CERT_COMMON_NAME="${CERTIFICATE_HOST:-$(hostname -f 2>/dev/null || hostname)}"
  rm -f "$CERT_DIR"/server.csr "$CERT_DIR"/server.ext "$CERT_DIR"/ca.srl "$CERT_FILE" "$KEY_FILE" "$CA_CERT_FILE" "$CA_KEY_FILE"
  openssl req -x509 -newkey rsa:4096 -sha256 -nodes -days 3650 -keyout "$CA_KEY_FILE" -out "$CA_CERT_FILE" -subj '/CN=Ekispert Auto Upgrade Local Root CA' -addext 'basicConstraints=critical,CA:TRUE' -addext 'keyUsage=critical,keyCertSign,cRLSign'
  openssl req -new -newkey rsa:4096 -sha256 -nodes -keyout "$KEY_FILE" -out "$CERT_DIR/server.csr" -subj "/CN=$CERT_COMMON_NAME"
  printf 'subjectAltName=%s\nbasicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n' "$SAN_ITEMS" > "$CERT_DIR/server.ext"
  openssl x509 -req -in "$CERT_DIR/server.csr" -CA "$CA_CERT_FILE" -CAkey "$CA_KEY_FILE" -CAcreateserial -out "$CERT_FILE" -days 3649 -sha256 -extfile "$CERT_DIR/server.ext"
  rm -f "$CERT_DIR/server.csr" "$CERT_DIR/server.ext" "$CERT_DIR/ca.srl"
  printf '2\n' > "$CERT_VERSION_FILE"
  chmod 600 "$KEY_FILE" "$CA_KEY_FILE" "$CERT_VERSION_FILE"
  chmod 644 "$CERT_FILE" "$CA_CERT_FILE"
  printf '%s [INFO] [Web] 10 年間有効な私有ルート CA と HTTPS サーバー証明書を生成しました: SAN=%s\n' "$(date '+%F %T')" "$SAN_ITEMS" >> "$KIT_DIR/logs/$(date +%Y-%m).log"
fi
rm -f "$SYSTEMD_DIR/ekispert-web.socket" "$SYSTEMD_DIR/ekispert-web@.service"
install -m 644 "$KIT_DIR/web/ekispert-tls-proxy.service" "$SYSTEMD_DIR/ekispert-tls-proxy.service"
systemctl daemon-reload
systemctl enable --now ekispert-tls-proxy.service
if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
  firewall-cmd --permanent --add-port="$TLS_PORT/tcp"
  firewall-cmd --reload
fi
printf '%s [INFO] [Web] HTTPS 更新画面を有効化しました。公開ポート=%s、HTTP の内部待受は作成しません。\n' "$(date '+%F %T')" "$TLS_PORT" >> "$KIT_DIR/logs/$(date +%Y-%m).log"
printf '%s [INFO] [Web] Web 自動インストール表示=%s\n' "$(date '+%F %T')" "$SHOW_AUTO_INSTALL" >> "$KIT_DIR/logs/$(date +%Y-%m).log"
printf '%s [INFO] [Web] Web アップロード初期表示=%s\n' "$(date '+%F %T')" "$SHOW_UPLOAD" >> "$KIT_DIR/logs/$(date +%Y-%m).log"
trap - EXIT
