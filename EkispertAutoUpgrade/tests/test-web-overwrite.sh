#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/linux/install-web-service.sh"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

KIT_DIR="$TEST_ROOT/kit"
SYSTEMD_DIR="$TEST_ROOT/systemd"
STUB_DIR="$TEST_ROOT/stubs"
STATE_FILE="$TEST_ROOT/service-state"
CALLS_FILE="$TEST_ROOT/systemctl-calls"
mkdir -p "$KIT_DIR"/{logs,web/certs} "$SYSTEMD_DIR" "$STUB_DIR"
printf 'active\n' > "$STATE_FILE"
printf '2\n' > "$KIT_DIR/web/certs/version"
printf 'test\n' > "$KIT_DIR/web/certs/server.crt"
printf 'test\n' > "$KIT_DIR/web/certs/server.key"
printf 'test\n' > "$KIT_DIR/web/certs/ca.crt"
printf 'test\n' > "$KIT_DIR/web/certs/ca.key"
cp "$ROOT_DIR/linux/web/ekispert-tls-proxy.service" "$KIT_DIR/web/ekispert-tls-proxy.service"

cat > "$STUB_DIR/systemctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS_FILE"
case "${1:-}" in
  is-active)
    [ "${*: -1}" != 'firewalld' ] && [ "$(cat "$STATE_FILE")" = 'active' ]
    ;;
  stop) printf 'inactive\n' > "$STATE_FILE" ;;
  start) printf 'active\n' > "$STATE_FILE" ;;
  enable) [ "${2:-}" != '--now' ] || printf 'active\n' > "$STATE_FILE" ;;
  *) exit 0 ;;
esac
EOF
cat > "$STUB_DIR/ss" <<'EOF'
#!/usr/bin/env bash
if [ "${ALWAYS_BUSY:-no}" = 'yes' ] || [ "$(cat "$STATE_FILE")" = 'active' ]; then printf 'LISTEN 0 128 *:443 *:*\n'; fi
EOF
cat > "$STUB_DIR/perl" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$STUB_DIR/id" <<'EOF'
#!/usr/bin/env bash
[ "${1:-}" = '-u' ] && { printf '0\n'; exit 0; }
exec /usr/bin/id "$@"
EOF
chmod +x "$STUB_DIR"/*

PATH="$STUB_DIR:$PATH" CALLS_FILE="$CALLS_FILE" STATE_FILE="$STATE_FILE" EKISPERT_KIT_DIR="$KIT_DIR" EKISPERT_SYSTEMD_DIR="$SYSTEMD_DIR" bash "$SCRIPT" --certificate-host 127.0.0.1

[ "$(cat "$STATE_FILE")" = 'active' ]
grep -q '^stop ekispert-tls-proxy.service$' "$CALLS_FILE"
grep -q '^disable ekispert-tls-proxy.service$' "$CALLS_FILE"
grep -q '^stop ekispert-web.socket$' "$CALLS_FILE"
grep -q '^enable --now ekispert-tls-proxy.service$' "$CALLS_FILE"
test -f "$SYSTEMD_DIR/ekispert-tls-proxy.service"
grep -q 'HTTPS 更新画面を有効化しました。' "$KIT_DIR/logs/$(date +%Y-%m).log"

printf 'active\n' > "$STATE_FILE"
if PATH="$STUB_DIR:$PATH" CALLS_FILE="$CALLS_FILE" STATE_FILE="$STATE_FILE" ALWAYS_BUSY=yes EKISPERT_PORT_RELEASE_ATTEMPTS=1 EKISPERT_KIT_DIR="$KIT_DIR" EKISPERT_SYSTEMD_DIR="$SYSTEMD_DIR" bash "$SCRIPT" --certificate-host 127.0.0.1 >/dev/null 2>&1; then
  echo '他サービスが 443 を使用する場合も成功しました。' >&2
  exit 1
fi
[ "$(cat "$STATE_FILE")" = 'active' ]

printf 'Web 上書きテスト: 合格\n'
