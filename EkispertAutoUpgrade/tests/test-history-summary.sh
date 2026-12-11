#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HANDLER="$ROOT_DIR/linux/web/web-handler.sh"
UPDATER="$ROOT_DIR/linux/ekispert-update.sh"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

KIT_DIR="$TEST_ROOT/kit"
STUB_DIR="$TEST_ROOT/stubs"
mkdir -p "$KIT_DIR"/{archive,history,inbox,logs,web} "$STUB_DIR"
printf 'WEB_AUTO_INSTALL_VISIBLE=no\n' > "$KIT_DIR/web/settings.conf"

cat > "$STUB_DIR/systemctl" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = 'show' ]; then
  case "$*" in
    *ExecMainStatus*) printf '0\n' ;;
    *) printf 'inactive\n' ;;
  esac
  exit 0
fi
if [ "${1:-}" = 'is-active' ]; then exit 0; fi
exit 0
EOF
cat > "$STUB_DIR/curl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *search/course/extreme*) printf '<ResultSet engineVersion="202607_03a"><Course><Point><Name>東京</Name></Point><Point><Name>新宿</Name></Point></Course></ResultSet>\n' ;;
  *) printf '<Result engineVersion="202607_03a"/>\n' ;;
esac
EOF
cat > "$STUB_DIR/id" <<'EOF'
#!/usr/bin/env bash
[ "${1:-}" = '-u' ] && { printf '0\n'; exit 0; }
exec /usr/bin/id "$@"
EOF
cat > "$STUB_DIR/flock" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$STUB_DIR"/*

cat > "$KIT_DIR/logs/2026-06.log" <<'EOF'
2026-06-01 00:31:00 [INFO] [更新] 更新開始: exp-web-service-20260601_4812-linux_x86_64.tar.gz, SHA256=old
2026-06-01 00:32:00 [INFO] [更新] 実行: tar xzf package
2026-06-01 00:35:00 [INFO] [更新] 更新完了: /opt/archive/1
2026-06-15 00:05:00 [INFO] [更新] 更新開始: exp-web-service-20260615_4813-linux_x86_64.tar.gz, SHA256=broken
2026-06-15 00:06:00 [ERROR] [更新] 展開したパッケージに install.sh がありません。
EOF
cat > "$KIT_DIR/logs/2026-07.log" <<'EOF'
2026-07-03 00:30:00 [INFO] [更新] 更新開始: exp-web-service-20260703_4815-linux_x86_64.tar.gz, SHA256=running
2026-07-03 00:30:01 [INFO] [更新] インストール処理中です。
EOF
printf '%s\t%s\t%s\t%s\t%s\n' '2026-06-01 00:31:00' '2026-06-01 00:35:00' 'success' 'exp-web-service-20260601_4812-linux_x86_64.tar.gz' '摘要記録を優先しました。' > "$KIT_DIR/history/20260601003100-1.tsv"
printf '%s\t%s\t%s\t%s\t%s\n' '2026-07-02 00:30:00' '2026-07-02 00:35:00' 'success' 'exp-web-service-20260702_4814-linux_x86_64.tar.gz' '正常にアップデートが完了しました。' > "$KIT_DIR/history/20260702003000-2.tsv"
printf '%s\t%s\t%s\t%s\t%s\n' '2026-07-03 00:30:00' '' 'running' 'exp-web-service-20260703_4815-linux_x86_64.tar.gz' 'アップデートを実行しています。' > "$KIT_DIR/history/20260703003000-3.tsv"

request() {
  local target="$1"
  printf 'GET %s HTTP/1.1\r\nHost: localhost\r\n\r\n' "$target" | PATH="$STUB_DIR:$PATH" EKISPERT_KIT_DIR="$KIT_DIR" bash "$HANDLER"
}

response="$(request '/api/history')"
body="${response#*$'\r\n\r\n'}"
grep -q '"state":"normal"' <<< "$body"
grep -q '"currentPackage":"exp-web-service-20260702_4814-linux_x86_64.tar.gz"' <<< "$body"
grep -q '"engineVersion":"202607_03a"' <<< "$body"
grep -q '"lastUpdated":"2026-07-02 00:35:00"' <<< "$body"
grep -q '"status":"failure","package":"exp-web-service-20260615_4813-linux_x86_64.tar.gz"' <<< "$body"
grep -q '摘要記録を優先しました。' <<< "$body"
grep -q '"startedAt":"2026-07-03 00:30:00","completedAt":"","status":"running","package":"exp-web-service-20260703_4815-linux_x86_64.tar.gz","message":"アップデートを実行しています。"' <<< "$body"
[ "$(grep -o '"startedAt"' <<< "$body" | wc -l | tr -d ' ')" = '4' ]
if grep -q '実行: tar' <<< "$body"; then echo '詳細ログが摘要 API に含まれています。' >&2; exit 1; fi

EMPTY_KIT="$TEST_ROOT/empty-kit"
mkdir -p "$EMPTY_KIT"/{archive,history,inbox,logs,web}
printf 'WEB_AUTO_INSTALL_VISIBLE=no\n' > "$EMPTY_KIT/web/settings.conf"
printf '2026-07-15 20:09:51 [INFO] [導入] Linux 導入完了\n' > "$EMPTY_KIT/logs/2026-07.log"
empty_response="$(printf 'GET /api/history HTTP/1.1\r\nHost: localhost\r\n\r\n' | PATH="$STUB_DIR:$PATH" EKISPERT_KIT_DIR="$EMPTY_KIT" bash "$HANDLER")"
empty_body="${empty_response#*$'\r\n\r\n'}"
grep -q '"currentPackage":"既存導入（engineVersion 202607_03a）"' <<< "$empty_body"
grep -q '"engineVersion":"202607_03a"' <<< "$empty_body"
grep -q '"lastUpdated":"2026-07-15 20:09:51"' <<< "$empty_body"
grep -q '"status":"success","package":"既存導入（engineVersion 202607_03a）"' <<< "$empty_body"
grep -q '既存の駅すぱあとを確認し、自動アップグレードツールの導入が完了しました。' <<< "$empty_body"

page="$(request '/')"
grep -q 'システム状態' <<< "$page"
grep -q '適用中のバージョン' <<< "$page"
grep -q '最終更新日時' <<< "$page"
grep -q 'アップデート処理履歴' <<< "$page"
grep -q 'initializeHistory' <<< "$page"
if grep -q '月次ログ' <<< "$page"; then echo '月次ログの表示文言がページに残っています。' >&2; exit 1; fi

route_response="$(request '/api/route-test')"
grep -q 'HTTP/1.1 200 OK' <<< "$route_response"
grep -q '"from":"東京","to":"新宿","courseCount":1,"engineVersion":"202607_03a","elapsedMs":' <<< "$route_response"

FAILED_KIT="$TEST_ROOT/failed-kit"
mkdir -p "$FAILED_KIT"
printf 'invalid\n' > "$FAILED_KIT/wrong-package.zip"
if PATH="$STUB_DIR:$PATH" bash "$UPDATER" --kit-dir "$FAILED_KIT" --package "$FAILED_KIT/wrong-package.zip" >/dev/null 2>&1; then
  echo '不正パッケージの更新が成功扱いになりました。' >&2
  exit 1
fi
failed_record="$(find "$FAILED_KIT/history" -type f -name '*.tsv' -print -quit)"
grep -q $'\tfailure\twrong-package.zip\t更新パッケージ名が許可形式ではありません。' "$failed_record"

printf 'history summary tests: PASS\n'
