#!/usr/bin/env bash
set -Eeuo pipefail

KIT_DIR='/opt/ekispert-auto-upgrade'
INBOX_DIR="$KIT_DIR/inbox"
ARCHIVE_DIR="$KIT_DIR/archive"
WORK_DIR="$KIT_DIR/work"
HISTORY_DIR="$KIT_DIR/history"
INSTALL_PATH='/usr/local/ekispert'
PORT=''
SERVICE_NAME='eeed'
SCHEDULED='no'
PACKAGE=''

usage() {
  cat <<'EOF'
使用方法: ekispert-update.sh [--scheduled] [--package ファイル] [--kit-dir フォルダー] [--install-path フォルダー] [--port ポート番号] [--service-name サービス名]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --scheduled) SCHEDULED='yes'; shift ;;
    --package) PACKAGE="${2:-}"; shift 2 ;;
    --kit-dir) KIT_DIR="${2:-}"; shift 2 ;;
    --install-path) INSTALL_PATH="${2:-}"; shift 2 ;;
    --port) PORT="${2:-}"; shift 2 ;;
    --service-name) SERVICE_NAME="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "不明な引数です: $1"; usage; exit 2 ;;
  esac
done

if [[ ! "$KIT_DIR" = /* ]] || [[ ! "$INSTALL_PATH" = /* ]]; then echo '作業フォルダーとインストールフォルダーは絶対パスで指定してください。'; exit 2; fi
source "$(dirname -- "$0")/web/eeed-port.sh"
if [[ -n "$PORT" ]] && ! valid_eeed_port "$PORT"; then echo 'ポート番号が不正です。'; exit 2; fi
if ! [[ "$SERVICE_NAME" =~ ^[a-zA-Z][a-zA-Z0-9_-]{0,63}$ ]]; then echo 'サービス名が不正です。'; exit 2; fi
INBOX_DIR="$KIT_DIR/inbox"
ARCHIVE_DIR="$KIT_DIR/archive"
WORK_DIR="$KIT_DIR/work"
HISTORY_DIR="$KIT_DIR/history"
ETC_DIR="${EKISPERT_ETC_DIR:-/etc}"
SYSTEMD_DIR="${EKISPERT_SYSTEMD_DIR:-/etc/systemd/system}"
CONFIG_PATH="$ETC_DIR/$SERVICE_NAME.conf"
INIT_SCRIPT="$ETC_DIR/init.d/$SERVICE_NAME"
SERVICE_UNIT="$SYSTEMD_DIR/$SERVICE_NAME.service"

if [ "$(id -u)" -ne 0 ]; then echo 'root 権限で実行してください。'; exit 1; fi
mkdir -p "$INBOX_DIR" "$ARCHIVE_DIR" "$WORK_DIR" "$KIT_DIR/logs" "$HISTORY_DIR"
LOG_FILE="$KIT_DIR/logs/$(date +%Y-%m).log"
HISTORY_RECORD=''
HISTORY_STARTED_AT=''
HISTORY_PACKAGE=''
HISTORY_FINALIZED='no'
LAST_ERROR=''
log() { printf '%s [%s] [更新] %s\n' "$(date '+%F %T')" "$1" "$2" | tee -a "$LOG_FILE"; }
run() { log INFO "実行: $*"; "$@" 9>&- >> "$LOG_FILE" 2>&1; }
run_in_directory() { local directory="$1"; shift; log INFO "実行: 作業フォルダー=$directory, $*"; (cd "$directory" && "$@") 9>&- >> "$LOG_FILE" 2>&1; }
save_history() {
  local state="$1" message="$2" completed_at="${3:-}" temp
  [ -n "$HISTORY_RECORD" ] || return 0
  temp="$HISTORY_RECORD.tmp"
  printf '%s\t%s\t%s\t%s\t%s\n' "$HISTORY_STARTED_AT" "$completed_at" "$state" "$HISTORY_PACKAGE" "$message" > "$temp"
  mv -f "$temp" "$HISTORY_RECORD"
  case "$state" in success|failure) HISTORY_FINALIZED='yes' ;; esac
}
finish_on_exit() {
  local exit_code="$?" message
  trap - EXIT
  if [ -n "$HISTORY_RECORD" ] && [ "$HISTORY_FINALIZED" != 'yes' ]; then
    message="$LAST_ERROR"
    [ -n "$message" ] || message="更新処理中にエラーが発生しました。終了コード: $exit_code"
    save_history failure "$message" "$(date '+%F %T')"
  fi
  exit "$exit_code"
}
fail() { LAST_ERROR="$1"; log ERROR "$1"; exit 1; }
stop_service() {
  if command -v systemctl >/dev/null 2>&1 && systemctl cat "$SERVICE_NAME.service" >/dev/null 2>&1; then
    systemctl stop "$SERVICE_NAME.service" 9>&-
  else
    service "$SERVICE_NAME" stop 9>&-
  fi
}
start_service() {
  if command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload 9>&-
    systemctl start "$SERVICE_NAME.service" 9>&-
  else
    service "$SERVICE_NAME" start 9>&-
  fi
}
install_native_service() {
  mkdir -p "$SYSTEMD_DIR"
  cat > "$SERVICE_UNIT" <<EOF
[Unit]
Description=駅すぱあと Web サービス
After=network.target

[Service]
Type=forking
ExecStart=$INIT_SCRIPT start
ExecStop=$INIT_SCRIPT stop
TimeoutStartSec=120
TimeoutStopSec=120

[Install]
WantedBy=multi-user.target
EOF
  chmod 644 "$SERVICE_UNIT"
  run systemctl daemon-reload
  run systemctl enable "$SERVICE_NAME.service"
  log INFO "systemd サービスを作成しました: $SERVICE_UNIT"
}

exec 9>"$KIT_DIR/update.lock"
if ! flock -n 9; then
  INHERITED_LOCK='no'
  for service_pid in $(pgrep -x "$SERVICE_NAME" 2>/dev/null || true); do
    for descriptor in "/proc/$service_pid/fd/"*; do
      [ "$(readlink "$descriptor" 2>/dev/null || true)" != "$KIT_DIR/update.lock" ] || INHERITED_LOCK='yes'
    done
  done
  if [ "$INHERITED_LOCK" = 'yes' ]; then
    log WARN '旧版で駅すぱあとサービスが更新ロックを継承しています。サービスを停止してロックを回復します。'
    stop_service >> "$LOG_FILE" 2>&1 || true
    for _ in $(seq 1 10); do
      if flock -n 9; then INHERITED_LOCK='recovered'; break; fi
      sleep 1
    done
    [ "$INHERITED_LOCK" = 'recovered' ] || { log ERROR '継承された更新ロックを回復できませんでした。'; exit 75; }
    log INFO '継承された更新ロックを回復しました。'
  else
    log ERROR '別の更新処理が実行中です。今回の更新タスクを失敗として終了します。'
    exit 75
  fi
fi

if [ -z "$PACKAGE" ]; then
  PACKAGE="$(find "$INBOX_DIR" -maxdepth 1 -type f -name 'exp-web-service-*-linux_x86_64.tar.gz' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n 1 | cut -d' ' -f2-)"
fi
if [ -z "$PACKAGE" ]; then
  log INFO '更新対象パッケージはありません。'
  exit 0
fi
RUN_ID="$(date +%Y%m%d%H%M%S)"
HISTORY_STARTED_AT="$(date '+%F %T')"
HISTORY_PACKAGE="$(basename "$PACKAGE")"
HISTORY_RECORD="$HISTORY_DIR/$RUN_ID-$$.tsv"
trap finish_on_exit EXIT
save_history running 'アップデートを実行しています。'
[ -f "$PACKAGE" ] || fail "更新パッケージが見つかりません: $HISTORY_PACKAGE"
case "$(basename "$PACKAGE")" in exp-web-service-*-linux_x86_64.tar.gz) ;; *) fail '更新パッケージ名が許可形式ではありません。' ;; esac
if [[ -z "$PORT" ]]; then
  PORT=$(read_eeed_port "$CONFIG_PATH") || fail "既存の駅すぱあと設定から待受ポートを取得できません: $CONFIG_PATH"
fi

RUN_ARCHIVE="$ARCHIVE_DIR/$RUN_ID"
mkdir -p "$RUN_ARCHIVE"
log INFO "更新開始: $(basename "$PACKAGE"), SHA256=$(sha256sum "$PACKAGE" | awk '{print $1}'), サービス=$SERVICE_NAME, ポート=$PORT"

if [ -d "$INSTALL_PATH" ] || [ -f "$INIT_SCRIPT" ]; then
  log INFO '既存の駅すぱあとを検出しました。停止、退避、削除を実行します。'
  stop_service >> "$LOG_FILE" 2>&1 || log WARN "$SERVICE_NAME 停止コマンドは正常終了しませんでした。"
  cp -a "$CONFIG_PATH" "$INIT_SCRIPT" "$SERVICE_UNIT" "$RUN_ARCHIVE/" >> "$LOG_FILE" 2>&1 || true
  [ ! -d "$INSTALL_PATH" ] || tar -C "$(dirname "$INSTALL_PATH")" -czf "$RUN_ARCHIVE/ekispert-before.tar.gz" "$(basename "$INSTALL_PATH")" >> "$LOG_FILE" 2>&1 || true
  rm -rf "$INSTALL_PATH"
  rm -f "$CONFIG_PATH" "$INIT_SCRIPT" "/var/run/$SERVICE_NAME.pid" "/run/$SERVICE_NAME.pid"
else
  log INFO '既存の駅すぱあとを検出しませんでした。初回インストールとして処理します。'
fi

EXTRACT_DIR="$WORK_DIR/$RUN_ID"
rm -rf "$EXTRACT_DIR"
mkdir -p "$EXTRACT_DIR"
run tar xzf "$PACKAGE" -C "$EXTRACT_DIR"
VENDOR_INSTALL="$EXTRACT_DIR/exp-web-service/install.sh"
[ -f "$VENDOR_INSTALL" ] || fail '展開したパッケージに install.sh がありません。'
chmod 750 "$VENDOR_INSTALL"
run_in_directory "$EXTRACT_DIR/exp-web-service" bash ./install.sh --install_path "$INSTALL_PATH"

if [ ! -e "$INSTALL_PATH/libjson-c.so" ] && [ -e /usr/lib64/libjson-c.so.5 ]; then
  run ln -s /usr/lib64/libjson-c.so.5 "$INSTALL_PATH/libjson-c.so"
fi
[ -d "$INSTALL_PATH" ] && [ -f "$CONFIG_PATH" ] && [ -f "$INIT_SCRIPT" ] || fail '駅すぱあとの生成物が不足しています。'
if ! write_eeed_port "$CONFIG_PATH" "$PORT"; then fail "駅すぱあとの待受ポート $PORT を設定できません。"; fi
chmod 750 "$INIT_SCRIPT"
if command -v chkconfig >/dev/null 2>&1; then
  run chkconfig --add "$SERVICE_NAME" || true
  run chkconfig "$SERVICE_NAME" on
fi
install_native_service
log INFO "実行: $SERVICE_NAME サービスを systemd 管理下で開始"
start_service >> "$LOG_FILE" 2>&1 || fail '駅すぱあとサービスの起動に失敗しました。'

HEALTH_RESPONSE="$RUN_ARCHIVE/dataversion-after.xml"
STABLE_COUNT=0
for _ in $(seq 1 150); do
  if pgrep -x "$SERVICE_NAME" >/dev/null 2>&1 \
    && curl -fsS --connect-timeout 5 "http://127.0.0.1:$PORT/v1/xml/dataversion" > "$HEALTH_RESPONSE" 2>/dev/null \
    && grep -q 'engineVersion=' "$HEALTH_RESPONSE"; then
    STABLE_COUNT=$((STABLE_COUNT + 1))
    [ "$STABLE_COUNT" -lt 3 ] || break
  else
    STABLE_COUNT=0
  fi
  sleep 2
done
[ "$STABLE_COUNT" -ge 3 ] || fail "駅すぱあとがポート $PORT で安定稼働していません。"
log INFO "起動確認完了: プロセスとデータバージョン応答を 3 回連続で確認しました。"

COURSE_RESPONSE="$RUN_ARCHIVE/course-tokyo-shinjuku-after.xml"
if ! curl -fsS --connect-timeout 15 "http://127.0.0.1:$PORT/v1/xml/search/course/extreme?viaList=22828:22741&answerCount=1" > "$COURSE_RESPONSE" 2>/dev/null \
  || ! grep -q '<Course' "$COURSE_RESPONSE" \
  || ! grep -q '<Name>東京</Name>' "$COURSE_RESPONSE" \
  || ! grep -q '<Name>新宿</Name>' "$COURSE_RESPONSE"; then
  fail '東京から新宿の経路探索テストに失敗しました。'
fi
COURSE_COUNT="$(grep -o '<Course' "$COURSE_RESPONSE" | wc -l | tr -d ' ')"
COURSE_ENGINE_VERSION="$(sed -n 's/.*engineVersion="\([^"]*\)".*/\1/p' "$COURSE_RESPONSE" | head -n 1)"
[ -n "$COURSE_ENGINE_VERSION" ] || fail '経路探索結果から engineVersion を確認できませんでした。'
log INFO "経路探索確認完了: 東京→新宿, 経路数=$COURSE_COUNT, engineVersion=$COURSE_ENGINE_VERSION"

mkdir -p "$RUN_ARCHIVE/package"
mv -f "$PACKAGE" "$RUN_ARCHIVE/package/"
rm -rf "$EXTRACT_DIR"
save_history success '正常にアップデートが完了しました。' "$(date '+%F %T')"
log INFO "更新完了: $RUN_ARCHIVE"
