#!/usr/bin/env bash
set -Eeuo pipefail

[[ $EUID -eq 0 && $# -eq 9 ]] || exit 1
incoming=$1
tool_hash=$2
vendor_name=$3
vendor_hash=$4
web=$5
time=$6
web_auto=$7
web_upload=$8
requested_port=$9
kit=/opt/ekispert-auto-upgrade
eeed_config=/etc/eeed.conf

systemctl list-units --no-legend >/dev/null

dependencies=(tar gzip iproute initscripts findutils json-c openssl perl perl-IO-Socket-SSL)
command -v curl >/dev/null || dependencies+=(curl)
command -v pgrep >/dev/null || dependencies+=(procps-ng)
command -v flock >/dev/null || dependencies+=(util-linux)
if grep -Eq '^PLATFORM_ID="?platform:el(9|10)"?$' /etc/os-release; then
  dependencies+=(libxcrypt-compat.x86_64 glibc-gconv-extra)
fi
missing=()
for package in "${dependencies[@]}"; do
  rpm -q "$package" >/dev/null || missing+=("$package")
done
if (("${#missing[@]}")); then
  printf 'Linux の依存パッケージを導入します: %s\n' "${missing[*]}"
  if ! dnf install -y "${missing[@]}"; then
    echo 'Linux の依存パッケージを導入できませんでした。有効なリポジトリーを確認してください。' >&2
    exit 1
  fi
fi

unavailable=()
for tool in tar gzip ss find curl pgrep flock openssl perl sha256sum; do
  command -v "$tool" >/dev/null || unavailable+=("$tool")
done
perl -MIO::Socket::SSL -e 1 >/dev/null 2>&1 || unavailable+=('Perl IO::Socket::SSL')
# System dependencies of the bundled eeed and its modules, including the updater's json-c alias.
for lib in ld-linux-x86-64.so.2 libc.so.6 libm.so.6 librt.so.1 libpthread.so.0 libdl.so.2 libcrypt.so.1 libjson-c.so.5; do
  [[ -r "/usr/lib64/$lib" ]] || unavailable+=("$lib")
done
if (("${#unavailable[@]}")); then
  printf 'Linux の導入に必要なファイルまたはコマンドがありません: %s\n' "${unavailable[*]}" >&2
  exit 1
fi

install -d -m 0755 "$kit"
exec 8>"$kit/linux-only-setup.lock"
flock -n 8
stage=$(mktemp -d "$kit/.linux-only-setup.XXXXXXXX")
backup=''
port_change_started=''
port_change_failure='ポート変更を完了できませんでした。'
save_port_change() {
  local state=$1 message=$2 history="$kit/history" temporary stamp
  stamp=${port_change_started//[^0-9]/}
  mkdir -p -- "$history" || return 1
  temporary=$(mktemp "$history/.port-change.XXXXXXXX") || return 1
  if ! printf '%s\t%s\t%s\tポート変更 %s → %s\t%s\tport-change\n' \
       "$port_change_started" "$(date '+%F %T')" "$state" "$current_port" "$api_port" "$message" > "$temporary" ||
     ! mv -fT -- "$temporary" "$history/$stamp-port-change-$$.tsv"; then
    rm -f -- "$temporary"
    return 1
  fi
}
cleanup() {
  local status=$?
  trap - EXIT
  if [[ -n "$backup" ]]; then
    printf '駅すぱあとの API ポートを %s に戻しています。\n' "$current_port" >&2
    if ! mv -fT -- "$backup" "$eeed_config" ||
       ! systemctl restart eeed.service 8>&- 9>&- ||
       ! wait_for_engine "$current_port"; then
      printf '変更前の API ポート %s の応答を確認できませんでした。eeed.service と %s を確認してください。\n' "$current_port" "$eeed_config" >&2
      port_change_failure='ポート変更に失敗しました。変更前のポートの復旧を確認できませんでした。'
    else
      port_change_failure='ポート変更に失敗したため、変更前のポートに復旧しました。'
    fi
  fi
  if [[ -n "$port_change_started" ]]; then
    save_port_change failure "$port_change_failure" || echo 'ポート変更の履歴を保存できませんでした。' >&2
  fi
  rm -rf -- "$stage"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp --no-dereference -- "$incoming/tool.tar" "$stage/tool.tar"
[[ -f "$stage/tool.tar" && ! -L "$stage/tool.tar" ]]
printf '%s  %s\n' "$tool_hash" "$stage/tool.tar" | sha256sum -c
tar -xf "$stage/tool.tar" -C "$stage"
source "$stage/web/eeed-port.sh"
if [[ -n "$requested_port" ]] && { ! valid_eeed_port "$requested_port" || [[ "$requested_port" == 443 ]]; }; then
  echo '駅すぱあとの API ポートが無効です。443 は HTTPS 管理画面で使用します。' >&2
  exit 1
fi

probe_engine() {
  local data
  data=$(curl -fsS --max-time 3 "http://127.0.0.1:$1/v1/xml/dataversion") || return
  [[ "$data" =~ engineVersion=\"([^\"]+)\" ]] || return 1
  printf '%s\n' "${BASH_REMATCH[1]}"
}
wait_for_engine() {
  local deadline=$((SECONDS + 180)) version
  until version=$(probe_engine "$1" 2>/dev/null) && [[ "$version" == "$current_version" ]]; do
    (( SECONDS < deadline )) || return 1
    sleep 2
  done
}
allow_api_port() {
  local zone rule="$1/tcp" runtime_added=no
  if ! command -v firewall-cmd >/dev/null 2>&1 || ! systemctl is-active --quiet firewalld; then return 0; fi
  zone=$(firewall-cmd --get-default-zone) || return 1
  if ! firewall-cmd --zone="$zone" --query-port="$rule" >/dev/null; then
    firewall-cmd --zone="$zone" --add-port="$rule" || return 1
    runtime_added=yes
  fi
  if ! firewall-cmd --permanent --zone="$zone" --query-port="$rule" >/dev/null &&
     ! firewall-cmd --permanent --zone="$zone" --add-port="$rule"; then
    if [[ "$runtime_added" == yes ]]; then firewall-cmd --zone="$zone" --remove-port="$rule" || true; fi
    return 1
  fi
  printf 'firewalld のゾーン %s で駅すぱあとの API ポート %s を許可しました。\n' "$zone" "$rule"
}

exec 9>"$kit/update.lock"
flock -n 9 || { echo '駅すぱあとの更新処理を実行中です。完了後にセットアップを再実行してください。' >&2; exit 1; }
current_port=''
current_version=''
if [[ -e "$eeed_config" || -d /usr/local/ekispert || -f /etc/systemd/system/eeed.service ]]; then
  current_port=$(read_eeed_port "$eeed_config") ||
    { echo '既存の駅すぱあとの API ポートを取得できませんでした。' >&2; exit 1; }
  current_version=$(probe_engine "$current_port") ||
    { printf '既存の駅すぱあとが API ポート %s で応答していません。\n' "$current_port" >&2; exit 1; }
fi
api_port=${requested_port:-${current_port:-4747}}
if [[ "$api_port" == 443 ]]; then echo 'ポート 443 は HTTPS 管理画面で使用します。' >&2; exit 1; fi
if [[ -n "$current_port" && "$api_port" != "$current_port" ]]; then
  port_change_started=$(date '+%F %T')
fi
if [[ "$api_port" != "$current_port" ]]; then
  listeners=$(ss -Hltn "sport = :$api_port")
  if [[ -n "$listeners" ]]; then
    printf '駅すぱあとの API ポート %s は使用中です。\n' "$api_port" >&2
    port_change_failure="ポート $api_port は使用中です。既存のポートを保持しました。"
    exit 1
  fi
fi

cp --no-dereference -- "$incoming/$vendor_name" "$stage/$vendor_name"
[[ -f "$stage/$vendor_name" && ! -L "$stage/$vendor_name" ]]
printf '%s  %s\n' "$vendor_hash" "$stage/$vendor_name" | sha256sum -c
options=(--stage "$stage" --time "$time" --web --web-certificate-host "$web")
[[ "$web_auto" != yes ]] || options+=(--show-web-auto-install)
[[ "$web_upload" != yes ]] || options+=(--show-web-upload)
bash "$stage/bootstrap.sh" "${options[@]}" 8>&- 9>&-
if [[ -z "$current_port" ]]; then
  exec 9>&-
  bash "$kit/ekispert-update.sh" --package "$stage/$vendor_name" --port "$api_port" 8>&-
else
  systemctl enable eeed.service
  echo '既存の駅すぱあとデータを保持しました。'
fi
for unit in eeed.service ekispert-auto-update.timer ekispert-tls-proxy.service; do
  systemctl is-enabled --quiet "$unit"
done
systemctl is-active --quiet ekispert-tls-proxy.service
if [[ -n "$current_port" && "$api_port" != "$current_port" ]]; then
  [[ -f "$eeed_config" && ! -L "$eeed_config" ]] ||
    { echo 'ポート変更には通常のファイルとして /etc/eeed.conf が必要です。' >&2; exit 1; }
  saved_config=$(mktemp /etc/.eeed.conf.XXXXXXXX)
  if ! cp -a -- "$eeed_config" "$saved_config"; then rm -f -- "$saved_config"; exit 1; fi
  backup=$saved_config
  if ! write_eeed_port "$eeed_config" "$api_port" ||
     ! systemctl restart eeed.service 8>&- 9>&- ||
     ! wait_for_engine "$api_port"; then
    printf '駅すぱあとの API ポートを %s に変更できませんでした。\n' "$api_port" >&2
    exit 1
  fi
fi
engine_version=$(probe_engine "$api_port")
allow_api_port "$api_port" || { printf 'firewalld で駅すぱあとの API ポート %s/tcp を許可できませんでした。\n' "$api_port" >&2; exit 1; }
if [[ -n "$backup" ]]; then rm -f -- "$backup"; backup=''; fi
if [[ -n "$port_change_started" ]]; then
  save_port_change success "ポート $api_port で API の応答を確認しました。" ||
    echo 'API ポートは変更されましたが、履歴を保存できませんでした。' >&2
  port_change_started=''
fi
printf 'Linux 導入完了。駅すぱあとデータ: %s、API ポート: %s\n' "$engine_version" "$api_port"
