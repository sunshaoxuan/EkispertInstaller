#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HANDLER="$ROOT_DIR/linux/web/web-handler.sh"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

KIT_DIR="$TEST_ROOT/kit"
mkdir -p "$KIT_DIR"/{archive,docs,history,inbox,logs,web}
printf 'WEB_AUTO_INSTALL_VISIBLE=no\nWEB_UPLOAD_VISIBLE=yes\n' > "$KIT_DIR/web/settings.conf"

cp "$ROOT_DIR/README.md" "$KIT_DIR/docs/README.md"
cp "$ROOT_DIR/UPDATELOG.txt" "$KIT_DIR/docs/UPDATELOG.txt"
cp "$ROOT_DIR/本番導入チェックリスト.txt" "$KIT_DIR/docs/本番導入チェックリスト.txt"
for document in お客様向け日常運用手順書.md 導入手順.md 運用仕様.md 本番導入手順書.md; do
  cp "$ROOT_DIR/docs/$document" "$KIT_DIR/docs/$document"
done

request() {
  printf 'GET %s HTTP/1.1\r\nHost: localhost\r\n\r\n' "$1" | EKISPERT_KIT_DIR="$KIT_DIR" bash "$HANDLER"
}

page="$(request '/')"
grep -q 'ヘルプ文書' <<< "$page"
grep -q 'data-help-key="daily"' <<< "$page"
grep -q 'data-help-key="checklist"' <<< "$page"
grep -q "バージョン $(tr -d '\r\n' < "$ROOT_DIR/VERSION.txt")" <<< "$page"
grep -q 'initializeHelp' <<< "$page"

declare -A expected=(
  [daily]='駅すぱあと更新パッケージ 日常運用手順'
  [overview]='駅すぱあと自動アップグレードツール'
  [changelog]="バージョン $(tr -d '\r\n' < "$ROOT_DIR/VERSION.txt")"
  [install]='導入手順'
  [production]='本番導入手順書'
  [operations]='運用仕様'
  [checklist]='本番導入チェックリスト'
)
for key in daily overview changelog install production operations checklist; do
  response="$(request "/api/help-document?doc=$key")"
  grep -q 'HTTP/1.1 200 OK' <<< "$response"
  grep -q "${expected[$key]}" <<< "$response"
done

invalid="$(request '/api/help-document?doc=../../etc/passwd')"
grep -q 'HTTP/1.1 404 Not Found' <<< "$invalid"
if grep -q 'root:' <<< "$invalid"; then echo '許可外ファイルの内容が返されました。' >&2; exit 1; fi

grep -q "README.md UPDATELOG.txt 本番導入チェックリスト.txt" "$ROOT_DIR/linux/bootstrap.sh"
grep -q "Join-Path \$スクリプトルート 'docs'" "$ROOT_DIR/windows/setup/Install-EkispertAutoUpgrade.ps1"

printf 'ヘルプ文書の配置、表示、許可リスト: PASS\n'
