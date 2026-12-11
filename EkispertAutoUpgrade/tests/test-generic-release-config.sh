#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="$ROOT_DIR/EkispertAutoUpgrade.config.json"

grep -Fq '"基本フォルダー": "C:\\EkispertAutoUpgrade"' "$CONFIG"
grep -Fq '"監視フォルダー": "C:\\EkispertAutoUpgrade\\updatepack"' "$CONFIG"
grep -Fq '"Linuxホスト": ""' "$CONFIG"
grep -Fq '"Ssh利用者": ""' "$CONFIG"
grep -Fq '"秘密鍵パス": ""' "$CONFIG"
grep -Fq '"Web公開ホスト": ""' "$CONFIG"
grep -Fq '"上書き設定": false' "$CONFIG"

if grep -Eq '133\.51\.233\.215|tuadmin|D:\\\\EkispertAutoUpgrade' "$CONFIG"; then
  echo '配布設定に個別顧客の値が残っています。' >&2
  exit 1
fi

printf '汎用配布設定テンプレート: PASS\n'
