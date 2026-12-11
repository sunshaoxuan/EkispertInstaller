#!/usr/bin/env bash
set -Eeuo pipefail

KEY_BLOB="${1:-}"
AUTHORIZED_KEYS="${EKISPERT_AUTHORIZED_KEYS:-$HOME/.ssh/authorized_keys}"

if ! [[ "$KEY_BLOB" =~ ^[A-Za-z0-9+/=]+$ ]]; then
  echo '削除対象の SSH 公開鍵が不正です。' >&2
  exit 1
fi
if [ ! -f "$AUTHORIZED_KEYS" ]; then
  echo 'SSH 公開鍵は既に登録されていません。'
  exit 0
fi

MATCH_COUNT="$(awk -v key="$KEY_BLOB" '$2 == key { count++ } END { print count + 0 }' "$AUTHORIZED_KEYS")"
if [ "$MATCH_COUNT" -eq 0 ]; then
  echo 'SSH 公開鍵は既に削除されています。'
  exit 0
fi

AUTHORIZED_KEYS_DIR="$(dirname "$AUTHORIZED_KEYS")"
TEMP_FILE="$(mktemp "$AUTHORIZED_KEYS_DIR/authorized_keys.XXXXXXXX")"
trap 'rm -f "$TEMP_FILE"' EXIT
awk -v key="$KEY_BLOB" '$2 != key' "$AUTHORIZED_KEYS" > "$TEMP_FILE"
chmod 600 "$TEMP_FILE"
mv -f "$TEMP_FILE" "$AUTHORIZED_KEYS"
trap - EXIT
printf 'SSH 公開鍵を authorized_keys から削除しました: %s 件\n' "$MATCH_COUNT"
