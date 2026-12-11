#!/usr/bin/env bash
set -u

LANG_CODE="ja"
INSTALL_PATH="/usr/local/ekispert"
KIT_DIR="/opt/ekispert-install"
UPDATE_FILE=""
SCAN_DIR=""
SCHEDULED_MODE="no"
CONSUME_PACKAGE="yes"
MIN_AGE_SECONDS="30"
OPEN_FIREWALL="yes"
ENABLE_AUTOSTART="yes"
PORT="4747"

usage() {
  cat <<'EOF'
Usage:
  update.sh [options]

Options:
  --lang ja|zh|en        Display language. Default: ja
  --package PATH         Update tar.gz path
  --scan-dir PATH        Directory to scan for update tar.gz files
  --scheduled            Cron mode. Exit 0 when no package exists
  --consume-package      Move the used package into archive after success
  --min-age-seconds N    Ignore scanned files newer than N seconds. Default: 30
  --install-path PATH    Install path. Default: /usr/local/ekispert
  --kit-dir PATH         Work and log base dir. Default: /opt/ekispert-install
  --port PORT            Service port used for checks. Default: 4747
  --no-firewall          Do not open firewalld port
  --no-autostart         Do not configure chkconfig autostart
  -h, --help             Show help
EOF
}

SCRIPT_PATH="${BASH_SOURCE[0]}"
if command -v readlink >/dev/null 2>&1; then
  SCRIPT_PATH="$(readlink -f "$SCRIPT_PATH" 2>/dev/null || echo "$SCRIPT_PATH")"
fi
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_PATH")" && pwd)"
if [ "$(basename "$SCRIPT_DIR")" = "scripts" ]; then
  BUNDLE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
else
  BUNDLE_ROOT="$SCRIPT_DIR"
fi

while [ "$#" -gt 0 ]; do
  case "$1" in
    --lang) LANG_CODE="${2:-ja}"; shift 2 ;;
    --package) UPDATE_FILE="${2:-}"; shift 2 ;;
    --scan-dir) SCAN_DIR="${2:-}"; shift 2 ;;
    --scheduled) SCHEDULED_MODE="yes"; CONSUME_PACKAGE="yes"; shift ;;
    --consume-package) CONSUME_PACKAGE="yes"; shift ;;
    --min-age-seconds) MIN_AGE_SECONDS="${2:-30}"; shift 2 ;;
    --install-path) INSTALL_PATH="${2:-/usr/local/ekispert}"; shift 2 ;;
    --kit-dir) KIT_DIR="${2:-/opt/ekispert-install}"; shift 2 ;;
    --port) PORT="${2:-4747}"; shift 2 ;;
    --no-firewall) OPEN_FIREWALL="no"; shift ;;
    --no-autostart) ENABLE_AUTOSTART="no"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1"; usage; exit 2 ;;
  esac
done

case "$LANG_CODE" in
  ja|zh|en) ;;
  *) LANG_CODE="ja" ;;
esac

msg() {
  key="$1"
  case "$LANG_CODE:$key" in
    ja:title) echo "駅すぱあと Linux アップデータ" ;;
    zh:title) echo "駅すぱあと Linux 升级器" ;;
    en:title) echo "Ekispert Linux Updater" ;;
    ja:need_root) echo "root 権限で実行してください。" ;;
    zh:need_root) echo "请使用 root 权限执行。" ;;
    en:need_root) echo "Please run with root privileges." ;;
    ja:warn_prefix) echo "警告" ;;
    zh:warn_prefix) echo "警告" ;;
    en:warn_prefix) echo "Warning" ;;
    ja:failed) echo "失敗しました。詳細ログを確認してください。" ;;
    zh:failed) echo "执行失败，请查看详细日志。" ;;
    en:failed) echo "Failed. Check the detailed log." ;;
    ja:done) echo "アップデートが完了しました。" ;;
    zh:done) echo "升级完成。" ;;
    en:done) echo "Update completed." ;;
    ja:log) echo "ログ" ;;
    zh:log) echo "日志" ;;
    en:log) echo "Log" ;;
    ja:access) echo "アクセス確認" ;;
    zh:access) echo "访问确认" ;;
    en:access) echo "Access check" ;;
    ja:no_package) echo "更新対象ファイルが見つかりません。" ;;
    zh:no_package) echo "没有找到可升级文件。" ;;
    en:no_package) echo "No update package found." ;;
    *) echo "$key" ;;
  esac
}

step_text() {
  key="$1"
  case "$LANG_CODE:$key" in
    ja:prepare) echo "作業ディレクトリを準備" ;;
    zh:prepare) echo "准备作业目录" ;;
    en:prepare) echo "Preparing work directories" ;;
    ja:check) echo "環境を確認" ;;
    zh:check) echo "检查环境" ;;
    en:check) echo "Checking environment" ;;
    ja:package) echo "更新モジュールを確認" ;;
    zh:package) echo "检查升级包" ;;
    en:package) echo "Checking update package" ;;
    ja:backup) echo "既存環境をバックアップ" ;;
    zh:backup) echo "备份现有环境" ;;
    en:backup) echo "Backing up current installation" ;;
    ja:stop) echo "サービスを停止" ;;
    zh:stop) echo "停止服务" ;;
    en:stop) echo "Stopping service" ;;
    ja:remove) echo "現バージョンを削除" ;;
    zh:remove) echo "删除当前版本" ;;
    en:remove) echo "Removing current version" ;;
    ja:extract) echo "更新モジュールを展開" ;;
    zh:extract) echo "解压升级包" ;;
    en:extract) echo "Extracting update package" ;;
    ja:install) echo "更新モジュールをインストール" ;;
    zh:install) echo "安装升级包" ;;
    en:install) echo "Installing update package" ;;
    ja:start) echo "サービスを起動" ;;
    zh:start) echo "启动服务" ;;
    en:start) echo "Starting service" ;;
    ja:firewall) echo "ファイアウォールを確認" ;;
    zh:firewall) echo "确认防火墙" ;;
    en:firewall) echo "Checking firewall" ;;
    ja:autostart) echo "自動起動を確認" ;;
    zh:autostart) echo "确认自启动" ;;
    en:autostart) echo "Checking autostart" ;;
    ja:verify) echo "動作を検証" ;;
    zh:verify) echo "验证运行状态" ;;
    en:verify) echo "Verifying service" ;;
    *) echo "$key" ;;
  esac
}

clear_screen() {
  if [ -t 1 ]; then
    printf '\033[2J\033[H'
  fi
}

draw_header() {
  clear_screen
  echo "============================================================"
  echo "  $(msg title)"
  echo "============================================================"
  echo
}

print_step() {
  current="$1"
  total="$2"
  key="$3"
  printf '[%02d/%02d] %s ... ' "$current" "$total" "$(step_text "$key")"
}

ok() {
  echo "OK"
}

warn() {
  text="$1"
  echo "  $(msg warn_prefix): $text" >> "$LOG_FILE"
}

fail() {
  echo "NG"
  echo
  echo "$(msg failed)"
  echo "$(msg log): $LOG_FILE"
  exit 1
}

run_logged() {
  echo "+ $*" >> "$LOG_FILE"
  "$@" >> "$LOG_FILE" 2>&1
}

find_latest_package() {
  search_dir="$1"
  min_age="$2"
  [ -d "$search_dir" ] || return 1
  now_epoch="$(date +%s)"
  find "$search_dir" -maxdepth 1 -type f -name 'exp-web-service-*-linux_x86_64.tar.gz' -printf '%T@ %p\n' 2>/dev/null \
    | sort -nr \
    | while read -r mtime path; do
        file_epoch="${mtime%.*}"
        age=$((now_epoch - file_epoch))
        if [ "$age" -ge "$min_age" ]; then
          echo "$path"
          break
        fi
      done
}

fix_runtime_compat() {
  mkdir -p /etc/init.d >> "$LOG_FILE" 2>&1 || return 1
  if [ ! -e "$INSTALL_PATH/libjson-c.so" ] && [ -e /usr/lib64/libjson-c.so.5 ]; then
    ln -sf /usr/lib64/libjson-c.so.5 "$INSTALL_PATH/libjson-c.so" >> "$LOG_FILE" 2>&1 || return 1
  fi
  return 0
}

is_port_busy() {
  check_port="$1"
  ss -ltn 2>/dev/null | awk '{print $4}' | grep -Eq "(^|:)${check_port}$"
}

select_port() {
  if [ "$PORT" = "80" ] && is_port_busy 80; then
    warn "port 80 is already in use. fallback to 4747."
    PORT="4747"
  fi
  if [ "$PORT" != "4747" ] && is_port_busy "$PORT"; then
    warn "requested port $PORT is already in use. fallback to 4747."
    PORT="4747"
  fi
}

apply_config_port() {
  if [ -f /etc/eeed.conf ]; then
    sed -i -E "s/<Server port=\"[0-9]+\"/<Server port=\"${PORT}\"/" /etc/eeed.conf >> "$LOG_FILE" 2>&1 || return 1
  fi
  return 0
}

wait_for_port() {
  i=0
  while [ "$i" -lt 30 ]; do
    if ss -ltnp 2>/dev/null | grep -q ":${PORT}"; then
      return 0
    fi
    sleep 2
    i=$((i + 1))
  done
  return 1
}

if [ "$(id -u)" -ne 0 ]; then
  echo "$(msg need_root)"
  exit 1
fi

if [ -z "$UPDATE_FILE" ]; then
  if [ -n "$SCAN_DIR" ]; then
    UPDATE_FILE="$(find_latest_package "$SCAN_DIR" "$MIN_AGE_SECONDS" || true)"
  fi
fi

if [ -z "$UPDATE_FILE" ] && [ "$SCHEDULED_MODE" != "yes" ]; then
  for p in "$BUNDLE_ROOT"/files/packages/exp-web-service-*-linux_x86_64.tar.gz "$KIT_DIR"/updates/exp-web-service-*-linux_x86_64.tar.gz "$KIT_DIR"/packages/exp-web-service-*-linux_x86_64.tar.gz ./exp-web-service-*-linux_x86_64.tar.gz; do
    if [ -f "$p" ]; then
      UPDATE_FILE="$p"
      break
    fi
  done
fi

if [ -z "$UPDATE_FILE" ] && [ "$SCHEDULED_MODE" = "yes" ]; then
  exit 0
fi

RUN_ID="$(date +%Y%m%d%H%M%S)"
LOG_DIR="$KIT_DIR/logs"
WORK_DIR="$KIT_DIR/work"
ARCHIVE_DIR="$KIT_DIR/archive/$RUN_ID"
LOG_FILE="$LOG_DIR/update-$RUN_ID.log"
LOCK_DIR="$KIT_DIR/update.lock"

mkdir -p "$LOG_DIR" "$WORK_DIR" "$KIT_DIR/packages" "$KIT_DIR/updates" || exit 1
touch "$LOG_FILE" || exit 1

{
  echo "run_id=$RUN_ID"
  echo "install_path=$INSTALL_PATH"
  echo "kit_dir=$KIT_DIR"
  echo "bundle_root=$BUNDLE_ROOT"
  echo "scan_dir=$SCAN_DIR"
  echo "scheduled_mode=$SCHEDULED_MODE"
  echo "consume_package=$CONSUME_PACKAGE"
  echo "min_age_seconds=$MIN_AGE_SECONDS"
  echo "update_file=$UPDATE_FILE"
  echo "port=$PORT"
} >> "$LOG_FILE"

if [ -z "$UPDATE_FILE" ]; then
  echo "no_package_found=true" >> "$LOG_FILE"
  if [ "$SCHEDULED_MODE" = "yes" ]; then
    exit 0
  fi
  draw_header
  echo "$(msg log): $LOG_FILE"
  echo
  echo "$(msg no_package)"
  exit 1
fi

if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  echo "another_update_is_running=true" >> "$LOG_FILE"
  if [ "$SCHEDULED_MODE" = "yes" ]; then
    exit 0
  fi
  draw_header
  echo "$(msg log): $LOG_FILE"
  echo
  echo "Another update is already running."
  exit 1
fi
trap 'rm -rf "$LOCK_DIR"' EXIT
mkdir -p "$ARCHIVE_DIR" || exit 1

draw_header
echo "$(msg log): $LOG_FILE"
echo

TOTAL=12

print_step 1 "$TOTAL" prepare
{
  echo "update_started=true"
} >> "$LOG_FILE"
select_port
echo "selected_port=$PORT" >> "$LOG_FILE"
ok

print_step 2 "$TOTAL" check
OS_TEXT="$(cat /etc/redhat-release 2>/dev/null || true)"
ARCH_TEXT="$(uname -m 2>/dev/null || true)"
MEM_KB="$(awk '/MemTotal/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
echo "os=$OS_TEXT" >> "$LOG_FILE"
echo "arch=$ARCH_TEXT" >> "$LOG_FILE"
echo "mem_kb=$MEM_KB" >> "$LOG_FILE"
case "$OS_TEXT" in
  *"Red Hat Enterprise Linux"*|*"AlmaLinux"*) ;;
  *) warn "OS is outside the recommended family: $OS_TEXT" ;;
esac
[ "$ARCH_TEXT" = "x86_64" ] || warn "Architecture is not x86_64: $ARCH_TEXT"
[ "$MEM_KB" -ge 3145728 ] || warn "Memory is below 3GB: ${MEM_KB}KB"
ok

print_step 3 "$TOTAL" package
if [ -z "$UPDATE_FILE" ] || [ ! -f "$UPDATE_FILE" ]; then
  fail
fi
UPDATE_ABS="$(readlink -f "$UPDATE_FILE")"
SHA256="$(sha256sum "$UPDATE_ABS" | awk '{print $1}')"
echo "$SHA256  $UPDATE_ABS" | tee "$ARCHIVE_DIR/update-package.sha256" >> "$LOG_FILE"
ok

print_step 4 "$TOTAL" backup
cp -a /var/log/ekispert "$ARCHIVE_DIR/" >> "$LOG_FILE" 2>&1 || true
cp -a /etc/eeed.conf "$ARCHIVE_DIR/" >> "$LOG_FILE" 2>&1 || true
cp -a /etc/init.d/eeed "$ARCHIVE_DIR/" >> "$LOG_FILE" 2>&1 || true
if [ -d "$INSTALL_PATH" ]; then
  tar czf "$ARCHIVE_DIR/ekispert-install-backup.tar.gz" -C "$(dirname "$INSTALL_PATH")" "$(basename "$INSTALL_PATH")" >> "$LOG_FILE" 2>&1 || true
fi
curl -sS --connect-timeout 10 "http://localhost:${PORT}/v1/xml/dataversion" > "$ARCHIVE_DIR/dataversion-before.xml" 2>> "$LOG_FILE" || true
ok

print_step 5 "$TOTAL" stop
run_logged service eeed stop || true
pkill -f "$INSTALL_PATH/eeed" >> "$LOG_FILE" 2>&1 || true
rm -f /var/run/eeed.pid >> "$LOG_FILE" 2>&1 || true
ok

print_step 6 "$TOTAL" remove
rm -rf "$INSTALL_PATH" >> "$LOG_FILE" 2>&1 || fail
rm -f /etc/eeed.conf >> "$LOG_FILE" 2>&1 || fail
rm -f /etc/init.d/eeed >> "$LOG_FILE" 2>&1 || fail
ok

print_step 7 "$TOTAL" extract
rm -rf "$WORK_DIR/exp-web-service"
if ! run_logged tar xzf "$UPDATE_ABS" -C "$WORK_DIR"; then
  fail
fi
if [ ! -f "$WORK_DIR/exp-web-service/install.sh" ]; then
  fail
fi
chmod 755 "$WORK_DIR/exp-web-service/install.sh" >> "$LOG_FILE" 2>&1
ok

print_step 8 "$TOTAL" install
cd "$WORK_DIR/exp-web-service" || fail
mkdir -p /etc/init.d >> "$LOG_FILE" 2>&1 || fail
if ! run_logged bash ./install.sh --install_path "$INSTALL_PATH"; then
  fail
fi
fix_runtime_compat || fail
apply_config_port || fail
for path in "$INSTALL_PATH" /etc/eeed.conf /etc/init.d/eeed /var/log/ekispert; do
  if [ ! -e "$path" ]; then
    fail
  fi
done
ok

print_step 9 "$TOTAL" start
if ! run_logged service eeed start; then
  fail
fi
wait_for_port || fail
run_logged service eeed status || true
ok

print_step 10 "$TOTAL" firewall
if [ "$OPEN_FIREWALL" = "yes" ] && command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
  run_logged firewall-cmd --permanent --add-port="${PORT}/tcp" || fail
  run_logged firewall-cmd --reload || fail
else
  warn "firewalld port configuration skipped"
fi
ok

print_step 11 "$TOTAL" autostart
if [ "$ENABLE_AUTOSTART" = "yes" ] && command -v chkconfig >/dev/null 2>&1; then
  run_logged chkconfig --add eeed || true
  run_logged chkconfig eeed on || fail
  run_logged chkconfig --list eeed || true
else
  warn "autostart configuration skipped"
fi
ok

print_step 12 "$TOTAL" verify
if ! ss -ltnp 2>/dev/null | grep -q ":${PORT}"; then
  fail
fi
DATAVERSION_FILE="$LOG_DIR/dataversion-after-update-$RUN_ID.xml"
COURSE_FILE="$LOG_DIR/course-test-after-update-$RUN_ID.xml"
if ! curl -sS --connect-timeout 15 "http://localhost:${PORT}/v1/xml/dataversion" > "$DATAVERSION_FILE"; then
  fail
fi
if ! grep -q 'engineVersion=' "$DATAVERSION_FILE"; then
  fail
fi
cp -a "$DATAVERSION_FILE" "$ARCHIVE_DIR/dataversion-after.xml" >> "$LOG_FILE" 2>&1 || true
if ! curl -sS --connect-timeout 15 "http://localhost:${PORT}/v1/xml/search/course/extreme?viaList=22828:22741" > "$COURSE_FILE"; then
  fail
fi
if ! grep -q '<Course' "$COURSE_FILE"; then
  fail
fi
if [ "$CONSUME_PACKAGE" = "yes" ]; then
  mkdir -p "$ARCHIVE_DIR/package" >> "$LOG_FILE" 2>&1 || fail
  mv -f "$UPDATE_ABS" "$ARCHIVE_DIR/package/" >> "$LOG_FILE" 2>&1 || fail
  echo "consumed_package=$ARCHIVE_DIR/package/$(basename "$UPDATE_ABS")" >> "$LOG_FILE"
fi
ok

draw_header
echo "$(msg done)"
echo
echo "$(msg access):"
echo "  http://$(hostname -I 2>/dev/null | awk '{print $1}'):${PORT}/v1/xml/dataversion"
echo "  http://$(hostname -I 2>/dev/null | awk '{print $1}'):${PORT}/v1/xml/search/course/extreme?viaList=22828:22741"
echo
echo "$(msg log): $LOG_FILE"
echo "archive: $ARCHIVE_DIR"
