#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TEST_ROOT="$PROJECT_ROOT/.test-web-force-auto"
KIT_DIR="$TEST_ROOT/kit"
FAKE_BIN="$TEST_ROOT/bin"
PACKAGE='exp-web-service-20260704_4829-linux_x86_64.tar.gz'
PAYLOAD='same-package-content'

cleanup() { rm -rf "$TEST_ROOT"; }
trap cleanup EXIT
cleanup
mkdir -p "$KIT_DIR"/{inbox,archive,logs,history,web} "$FAKE_BIN"
printf '%s' "$PAYLOAD" > "$KIT_DIR/inbox/$PACKAGE"
printf 'WEB_AUTO_INSTALL_VISIBLE=yes\nWEB_UPLOAD_VISIBLE=yes\n' > "$KIT_DIR/web/settings.conf"

cat > "$FAKE_BIN/systemctl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> '$TEST_ROOT/systemctl.log'
exit 0
EOF
chmod +x "$FAKE_BIN/systemctl"

CONTENT_LENGTH="$(printf '%s' "$PAYLOAD" | wc -c | tr -d ' ')"
{
  printf 'POST /api/upload?filename=%s HTTP/1.1\r\n' "$PACKAGE"
  printf 'Content-Length: %s\r\n' "$CONTENT_LENGTH"
  printf 'X-Ekispert-Auto: 1\r\n'
  printf 'X-Ekispert-Force: 1\r\n'
  printf '\r\n'
  printf '%s' "$PAYLOAD"
} | PATH="$FAKE_BIN:$PATH" EKISPERT_KIT_DIR="$KIT_DIR" bash "$PROJECT_ROOT/linux/web/web-handler.sh" > "$TEST_ROOT/response.txt"

grep -q 'HTTP/1.1 200 OK' "$TEST_ROOT/response.txt"
grep -q '"watch":true' "$TEST_ROOT/response.txt"
grep -qx 'start --no-block ekispert-auto-update.service' "$TEST_ROOT/systemctl.log"
test -f "$KIT_DIR/inbox/$PACKAGE"
test "$(cat "$KIT_DIR/inbox/$PACKAGE")" = "$PAYLOAD"
find "$KIT_DIR/archive/web-replaced" -type f -name "$PACKAGE" -print -quit | grep -q .

printf 'Web 重複アップロードの強制確認後、自動更新開始: PASS\n'
