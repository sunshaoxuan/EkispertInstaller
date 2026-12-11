#!/usr/bin/env bash
set -u

LANG_CODE="ja"
ACTION="install"
KIT_DIR="/opt/ekispert-install"
SCAN_DIR="/opt/ekispert-install/updates"
PORT="4747"
CRON_SCHEDULE="0 4 * * *"
CRON_FILE="/etc/cron.d/ekispert-auto-update"

usage() {
  cat <<'EOF'
Usage:
  schedule.sh [options]

Options:
  --install             Install cron schedule. Default
  --remove              Remove cron schedule
  --scan-dir PATH       Directory to scan. Default: /opt/ekispert-install/updates
  --kit-dir PATH        Work and log base dir. Default: /opt/ekispert-install
  --port PORT           Service port used for checks. Default: 4747
  --lang ja|zh|en       Display language. Default: ja
  -h, --help            Show help
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --install) ACTION="install"; shift ;;
    --remove) ACTION="remove"; shift ;;
    --scan-dir) SCAN_DIR="${2:-/opt/ekispert-install/updates}"; shift 2 ;;
    --kit-dir) KIT_DIR="${2:-/opt/ekispert-install}"; shift 2 ;;
    --port) PORT="${2:-4747}"; shift 2 ;;
    --lang) LANG_CODE="${2:-ja}"; shift 2 ;;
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
    ja:need_root) echo "root 権限で実行してください。" ;;
    zh:need_root) echo "请使用 root 权限执行。" ;;
    en:need_root) echo "Please run with root privileges." ;;
    ja:installed) echo "定期アップデート設定を作成しました。" ;;
    zh:installed) echo "已创建定时升级配置。" ;;
    en:installed) echo "Scheduled update configuration created." ;;
    ja:removed) echo "定期アップデート設定を削除しました。" ;;
    zh:removed) echo "已删除定时升级配置。" ;;
    en:removed) echo "Scheduled update configuration removed." ;;
    *) echo "$key" ;;
  esac
}

if [ "$(id -u)" -ne 0 ]; then
  echo "$(msg need_root)"
  exit 1
fi

SCRIPT_PATH="${BASH_SOURCE[0]}"
if command -v readlink >/dev/null 2>&1; then
  SCRIPT_PATH="$(readlink -f "$SCRIPT_PATH" 2>/dev/null || echo "$SCRIPT_PATH")"
fi
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_PATH")" && pwd)"
UPDATE_SCRIPT="$SCRIPT_DIR/update.sh"

if [ "$ACTION" = "remove" ]; then
  rm -f "$CRON_FILE"
  echo "$(msg removed)"
  exit 0
fi

if [ ! -f "$UPDATE_SCRIPT" ]; then
  echo "update.sh not found: $UPDATE_SCRIPT"
  exit 1
fi

mkdir -p "$KIT_DIR/logs" "$SCAN_DIR"

cat > "$CRON_FILE" <<EOF
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

$CRON_SCHEDULE root bash '$UPDATE_SCRIPT' --scheduled --scan-dir '$SCAN_DIR' --kit-dir '$KIT_DIR' --port '$PORT' >> '$KIT_DIR/logs/auto-update-cron.log' 2>&1
EOF

chmod 644 "$CRON_FILE"
echo "$(msg installed)"
echo "$CRON_FILE"
