#!/usr/bin/env bash
set -u

LANG_CODE="ja"
INSTALL_PATH="/usr/local/ekispert"
KIT_DIR="/opt/ekispert-install"
PORT="4747"
REMOVE_KIT="yes"

usage() {
  cat <<'EOF'
Usage:
  uninstall.sh [options]

Options:
  --lang ja|zh|en        Display language. Default: ja
  --install-path PATH    Install path. Default: /usr/local/ekispert
  --kit-dir PATH         Install work base dir. Default: /opt/ekispert-install
  --port PORT            Service port. Default: 4747
  --keep-kit             Keep /opt/ekispert-install
  -h, --help             Show help
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --lang) LANG_CODE="${2:-ja}"; shift 2 ;;
    --install-path) INSTALL_PATH="${2:-/usr/local/ekispert}"; shift 2 ;;
    --kit-dir) KIT_DIR="${2:-/opt/ekispert-install}"; shift 2 ;;
    --port) PORT="${2:-4747}"; shift 2 ;;
    --keep-kit) REMOVE_KIT="no"; shift ;;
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
    ja:title) echo "駅すぱあと Linux アンインストーラ" ;;
    zh:title) echo "駅すぱあと Linux 反安装器" ;;
    en:title) echo "Ekispert Linux Uninstaller" ;;
    ja:need_root) echo "root 権限で実行してください。" ;;
    zh:need_root) echo "请使用 root 权限执行。" ;;
    en:need_root) echo "Please run with root privileges." ;;
    ja:failed) echo "失敗しました。詳細ログを確認してください。" ;;
    zh:failed) echo "执行失败，请查看详细日志。" ;;
    en:failed) echo "Failed. Check the detailed log." ;;
    ja:done) echo "アンインストールが完了しました。" ;;
    zh:done) echo "反安装完成。" ;;
    en:done) echo "Uninstall completed." ;;
    ja:log) echo "ログ" ;;
    zh:log) echo "日志" ;;
    en:log) echo "Log" ;;
    *) echo "$key" ;;
  esac
}

step_text() {
  key="$1"
  case "$LANG_CODE:$key" in
    ja:prepare) echo "ログを準備" ;;
    zh:prepare) echo "准备日志" ;;
    en:prepare) echo "Preparing log" ;;
    ja:stop) echo "サービスを停止" ;;
    zh:stop) echo "停止服务" ;;
    en:stop) echo "Stopping service" ;;
    ja:autostart) echo "自動起動を解除" ;;
    zh:autostart) echo "解除自启动" ;;
    en:autostart) echo "Disabling autostart" ;;
    ja:firewall) echo "ファイアウォール設定を削除" ;;
    zh:firewall) echo "删除防火墙设置" ;;
    en:firewall) echo "Removing firewall rule" ;;
    ja:remove) echo "ファイルを削除" ;;
    zh:remove) echo "删除文件" ;;
    en:remove) echo "Removing files" ;;
    ja:verify) echo "削除結果を確認" ;;
    zh:verify) echo "确认删除结果" ;;
    en:verify) echo "Verifying removal" ;;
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

if [ "$(id -u)" -ne 0 ]; then
  echo "$(msg need_root)"
  exit 1
fi

RUN_ID="$(date +%Y%m%d%H%M%S)"
LOG_BASE="$KIT_DIR/logs"
if [ "$REMOVE_KIT" = "yes" ]; then
  LOG_BASE="/var/tmp/ekispert-uninstall-logs"
fi
mkdir -p "$LOG_BASE" || exit 1
LOG_FILE="$LOG_BASE/uninstall-$RUN_ID.log"
touch "$LOG_FILE" || exit 1

draw_header
echo "$(msg log): $LOG_FILE"
echo

TOTAL=6

print_step 1 "$TOTAL" prepare
{
  echo "run_id=$RUN_ID"
  echo "install_path=$INSTALL_PATH"
  echo "kit_dir=$KIT_DIR"
  echo "remove_kit=$REMOVE_KIT"
  echo "port=$PORT"
} >> "$LOG_FILE"
ok

print_step 2 "$TOTAL" stop
run_logged service eeed stop || true
pkill -f "$INSTALL_PATH/eeed" >> "$LOG_FILE" 2>&1 || true
rm -f /var/run/eeed.pid >> "$LOG_FILE" 2>&1 || true
ok

print_step 3 "$TOTAL" autostart
if command -v chkconfig >/dev/null 2>&1; then
  run_logged chkconfig eeed off || true
  run_logged chkconfig --del eeed || true
fi
ok

print_step 4 "$TOTAL" firewall
if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
  run_logged firewall-cmd --permanent --remove-port="${PORT}/tcp" || true
  run_logged firewall-cmd --reload || true
fi
ok

print_step 5 "$TOTAL" remove
rm -rf "$INSTALL_PATH" >> "$LOG_FILE" 2>&1 || fail
rm -f /etc/eeed.conf >> "$LOG_FILE" 2>&1 || fail
rm -f /etc/init.d/eeed >> "$LOG_FILE" 2>&1 || fail
rm -rf /var/log/ekispert >> "$LOG_FILE" 2>&1 || fail
rm -f /var/run/eeed.pid >> "$LOG_FILE" 2>&1 || true
rm -f /run/eeed.pid >> "$LOG_FILE" 2>&1 || true
rm -f /etc/rc.d/rc*.d/*eeed >> "$LOG_FILE" 2>&1 || true
if [ "$REMOVE_KIT" = "yes" ]; then
  rm -rf "$KIT_DIR" >> "$LOG_FILE" 2>&1 || fail
fi
ok

print_step 6 "$TOTAL" verify
if pgrep -f "$INSTALL_PATH/eeed" >/dev/null 2>&1; then
  fail
fi
if ss -ltnp 2>/dev/null | grep -q ":${PORT}"; then
  fail
fi
for path in "$INSTALL_PATH" /etc/eeed.conf /etc/init.d/eeed /var/log/ekispert; do
  if [ -e "$path" ]; then
    fail
  fi
done
if [ "$REMOVE_KIT" = "yes" ] && [ -e "$KIT_DIR" ]; then
  fail
fi
ok

draw_header
echo "$(msg done)"
echo
echo "$(msg log): $LOG_FILE"
