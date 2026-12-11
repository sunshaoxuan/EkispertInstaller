#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT
AUTHORIZED_KEYS="$TEST_ROOT/authorized_keys"
TARGET='QUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVo='
OTHER='YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXo='

cat > "$AUTHORIZED_KEYS" <<EOF
ssh-ed25519 $OTHER retained@example
ssh-ed25519 $TARGET first@example
ssh-ed25519 $TARGET duplicate@example
EOF

EKISPERT_AUTHORIZED_KEYS="$AUTHORIZED_KEYS" bash "$ROOT_DIR/linux/remove-authorized-key.sh" "$TARGET"
grep -Fq "$OTHER" "$AUTHORIZED_KEYS"
if grep -Fq "$TARGET" "$AUTHORIZED_KEYS"; then
  echo '削除対象の公開鍵が残っています。' >&2
  exit 1
fi
[ "$(stat -c '%a' "$AUTHORIZED_KEYS")" = '600' ]
EKISPERT_AUTHORIZED_KEYS="$AUTHORIZED_KEYS" bash "$ROOT_DIR/linux/remove-authorized-key.sh" "$TARGET"
if EKISPERT_AUTHORIZED_KEYS="$AUTHORIZED_KEYS" bash "$ROOT_DIR/linux/remove-authorized-key.sh" 'invalid-key!' >/dev/null 2>&1; then
  echo '不正な公開鍵を受け付けました。' >&2
  exit 1
fi

printf 'SSH 公開鍵の完全一致削除と再実行: PASS\n'
