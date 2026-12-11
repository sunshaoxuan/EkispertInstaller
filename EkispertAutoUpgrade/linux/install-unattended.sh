#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

if [[ $EUID -ne 0 || $# -ne 9 ]]; then
  echo 'Invalid unattended deployment invocation.'
  exit 1
fi
incoming=$1
account=$2
tool_hash=$3
vendor_name=$4
vendor_hash=$5
run_time=$6
web_host=$7
web_auto=$8
web_upload=$9
kit=/opt/ekispert-auto-upgrade
engine=202612_01a

install -d -m 0755 "$kit"
install -d -m 0750 "$kit/logs"
exec >> "$kit/logs/unattended-setup.log" 2>&1
trap 'status=$?; printf "Unattended setup exit: %s\n" "$status"' EXIT
exec 8>"$kit/setup.lock"
flock -n 8
systemctl list-units --no-legend >/dev/null

root_stage=$(mktemp -d "$kit/.setup.XXXXXXXX")
trap 'status=$?; rm -r -- "$root_stage"; printf "Unattended setup exit: %s\n" "$status"' EXIT
for artifact in tool.tar "$vendor_name"; do
  cp --no-dereference -- "$incoming/$artifact" "$root_stage/$artifact"
  [[ -f "$root_stage/$artifact" && ! -L "$root_stage/$artifact" ]]
done
printf '%s  %s\n%s  %s\n' "$tool_hash" "$root_stage/tool.tar" "$vendor_hash" "$root_stage/$vendor_name" | sha256sum -c

version_url=http://127.0.0.1:4747/v1/xml/dataversion
already_installed=no
if [[ -e /etc/eeed.conf || -e /usr/local/ekispert || -e /etc/systemd/system/eeed.service ]]; then
  if ! curl -fsS --max-time 5 "$version_url" | grep -q "engineVersion=\"$engine\""; then
    echo 'An existing Ekispert instance requires its regular maintenance procedure.'
    exit 1
  fi
  already_installed=yes
fi

if grep -Eq '^PLATFORM_ID="?platform:el9(")?$' /etc/os-release; then
  rpm -q libxcrypt-compat glibc-gconv-extra json-c >/dev/null ||
    dnf -y install libxcrypt-compat glibc-gconv-extra json-c
fi

tar -xf "$root_stage/tool.tar" -C "$root_stage"
bootstrap_args=(--stage "$root_stage" --time "$run_time")
if [[ -n "$web_host" ]]; then
  bootstrap_args+=(--web --web-certificate-host "$web_host")
  [[ "$web_auto" != yes ]] || bootstrap_args+=(--show-web-auto-install)
  [[ "$web_upload" != yes ]] || bootstrap_args+=(--show-web-upload)
fi
(umask 022; bash "$root_stage/bootstrap.sh" "${bootstrap_args[@]}")
if [[ "$already_installed" == no ]]; then
  bash "$kit/ekispert-update.sh" --package "$root_stage/$vendor_name"
fi
systemctl enable eeed.service
systemctl is-enabled --quiet eeed.service
systemctl is-enabled --quiet ekispert-auto-update.timer
systemctl is-active --quiet eeed.service
systemctl is-active --quiet ekispert-auto-update.timer
if [[ -n "$web_host" ]]; then
  systemctl is-enabled --quiet ekispert-tls-proxy.service
  systemctl is-active --quiet ekispert-tls-proxy.service
fi
curl -fsS --max-time 10 "$version_url" | grep -q "engineVersion=\"$engine\""

# Delegate the package inbox only. System services and their files stay root-owned.
[[ -d "$kit/inbox" && ! -L "$kit/inbox" ]]
chown -- "$account" "$kit/inbox"
chmod 0700 "$kit/inbox"
