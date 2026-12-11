#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HANDLER="$ROOT_DIR/linux/web/web-handler.sh"
TEST_ROOT="$ROOT_DIR/.test-history-detail"
KIT_DIR="$TEST_ROOT/kit"

cleanup() { rm -rf "$TEST_ROOT"; }
trap cleanup EXIT
cleanup
mkdir -p "$KIT_DIR"/{archive,history,inbox,logs,web}
printf 'WEB_AUTO_INSTALL_VISIBLE=no\nWEB_UPLOAD_VISIBLE=yes\n' > "$KIT_DIR/web/settings.conf"

cat > "$KIT_DIR/logs/2026-07.log" <<'EOF'
2026-07-30 03:00:27 [INFO] [更新] 更新開始: exp-web-service-20260802_4841-linux_x86_64.tar.gz, SHA256=first
2026-07-30 03:00:28 [INFO] [更新] 既存サービスを停止します。
2026-07-30 03:00:29 [ERROR] [更新] eeed サービスの開始に失敗しました。
2026-07-30 03:00:30 [INFO] [Web] 経路探索テスト成功: 東京→新宿
2026-07-31 03:00:00 [INFO] [更新] 更新開始: exp-web-service-20260803_4842-linux_x86_64.tar.gz, SHA256=second
2026-07-31 03:00:01 [INFO] [更新] 2 回目の処理です。
EOF
printf '2026-07-30 03:00:27\t2026-07-30 03:00:29\tfailure\texp-web-service-20260802_4841-linux_x86_64.tar.gz\teeed サービスの開始に失敗しました。\n' > "$KIT_DIR/history/20260730030027.tsv"

request() {
  printf 'GET %s HTTP/1.1\r\nHost: localhost\r\n\r\n' "$1" | EKISPERT_KIT_DIR="$KIT_DIR" bash "$HANDLER"
}

history_response="$(request '/api/history')"
grep -q '"detailKey":"20260730030027"' <<< "$history_response"

meta_response="$(request '/api/history-detail?key=20260730030027&mode=meta')"
grep -q 'HTTP/1.1 200 OK' <<< "$meta_response"
grep -q '"inline":true' <<< "$meta_response"

view_response="$(request '/api/history-detail?key=20260730030027&mode=view')"
grep -q 'eeed サービスの開始に失敗しました。' <<< "$view_response"
if grep -q '2 回目の処理です。' <<< "$view_response"; then echo '次回の詳細ログが混入しています。' >&2; exit 1; fi
if grep -q '経路探索テスト成功' <<< "$view_response"; then echo '更新後の Web ログが詳細ログへ混入しています。' >&2; exit 1; fi

download_response="$(request '/api/history-detail?key=20260730030027&mode=download')"
grep -q 'Content-Disposition: attachment; filename="ekispert-update-20260730030027.log"' <<< "$download_response"

printf '2026-07-29 03:00:00 [INFO] [更新] 更新開始: exp-web-service-20260801_4840-linux_x86_64.tar.gz, SHA256=large\n' >> "$KIT_DIR/logs/2026-07.log"
head -c 140000 /dev/zero | tr '\0' 'x' >> "$KIT_DIR/logs/2026-07.log"
printf '\n' >> "$KIT_DIR/logs/2026-07.log"
large_meta="$(request '/api/history-detail?key=20260729030000&mode=meta')"
grep -q '"inline":false' <<< "$large_meta"
large_view="$(request '/api/history-detail?key=20260729030000&mode=view')"
grep -q 'HTTP/1.1 413 Content Too Large' <<< "$large_view"

missing_response="$(request '/api/history-detail?key=20260701000000&mode=meta')"
grep -q 'HTTP/1.1 404 Not Found' <<< "$missing_response"

printf '詳細ログの表示、分離、サイズ判定、ダウンロード: PASS\n'
