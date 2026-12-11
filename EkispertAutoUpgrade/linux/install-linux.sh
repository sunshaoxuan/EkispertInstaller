#!/usr/bin/env bash
set -Eeuo pipefail

web_host=''
run_time=03:00
usage() {
  cat <<'EOF'
Usage: bash Install-EkispertAutoUpgrade.sh --web-host HOST [--time HH:mm]

HOST is the DNS name or IPv4 address used to access the management page.
EOF
}
fail() { printf '%s\n' "$*" >&2; exit 1; }
while (($#)); do
  case "$1" in
    --web-host) (($# > 1)) || fail 'Missing --web-host value.'; web_host=$2; shift 2 ;;
    --time) (($# > 1)) || fail 'Missing --time value.'; run_time=$2; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Unknown option: $1" ;;
  esac
done
[[ "$web_host" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$ ]] || fail 'Specify a valid DNS name or IPv4 address with --web-host.'
[[ "$run_time" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]] || fail 'Invalid time. Use HH:mm.'
[[ $EUID -eq 0 ]] || fail 'Run this installer as root on the target Linux server.'
[[ $(uname -m) == x86_64 ]] || fail 'The bundled vendor package requires x86_64.'
[[ -f /etc/redhat-release ]] || fail 'Red Hat family Linux is required.'
systemctl list-units --no-legend >/dev/null || fail 'The systemd service manager is unavailable.'

root=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
(cd "$root" && sha256sum --strict -c SHA256SUMS.txt)

version_url=http://127.0.0.1:4747/v1/xml/dataversion
dependencies=(tar gzip iproute initscripts findutils json-c perl-interpreter perl-Getopt-Long
  perl-IPC-Open3 perl-IO-Socket-SSL perl-Digest-SHA perl-MIME-Base64 openssl)
if grep -Eq '^PLATFORM_ID="?platform:el9(")?$' /etc/os-release; then
  dependencies+=(libxcrypt-compat glibc-gconv-extra)
fi
missing=()
command -v curl >/dev/null || missing+=(curl)
for package in "${dependencies[@]}"; do
  rpm -q "$package" >/dev/null || missing+=("$package")
done
if (("${#missing[@]}")); then
  command -v dnf >/dev/null || fail 'Install the missing Red Hat packages using the configured repository.'
  dnf install -y "${missing[@]}"
fi
has_engine=no
if [[ -e /etc/eeed.conf || -d /usr/local/ekispert || -f /etc/systemd/system/eeed.service ]]; then
  version_xml=$(curl -fsS --max-time 5 "$version_url") ||
    fail 'An existing Ekispert installation does not answer on port 4747. Resolve its service status before continuing.'
  [[ "$version_xml" =~ engineVersion=\"[^\"]+\" ]] || fail 'Unexpected response from the existing Ekispert service.'
  has_engine=yes
fi
if [[ -n $(ss -H -ltn 'sport = :443') ]] &&
   ! systemctl is-active --quiet ekispert-tls-proxy.service; then
  fail 'TCP 443 is already in use by another service.'
fi

kit=/opt/ekispert-auto-upgrade
auth_file=$kit/web/admin-login
dropin=/etc/systemd/system/ekispert-tls-proxy.service.d
[[ ! -L "$kit" && ! -L "$kit/web" && ! -L "$auth_file" && ! -L "$dropin" &&
   ! -L "$dropin/90-linux-profile.conf" ]] || fail 'An existing setup path is a symbolic link.'
install -d -m 0755 "$kit" "$kit/web" "$dropin"
exec 8>"$kit/linux-setup.lock"
flock -n 8 || fail 'Another Linux setup is active.'
if [[ ! -e "$auth_file" ]]; then
  secret=$(openssl rand -hex 32)
  (umask 077; set -o noclobber; printf 'admin:%s\n' "$secret" > "$auth_file")
  unset secret
fi
[[ -f "$auth_file" ]] && grep -Eq '^admin:[a-f0-9]{64}$' "$auth_file" ||
  fail 'The existing Web administrator credentials are invalid.'
chown root:root "$auth_file"
chmod 0600 "$auth_file"
printf '[Service]\nEnvironment=EKISPERT_WEB_AUTH_FILE=%s\n' "$auth_file" > "$dropin/90-linux-profile.conf"

stage=$(mktemp -d "$kit/.linux-setup.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
cp -a -- "$root/linux/." "$stage/"
cp -a -- "$root/README.md" "$root/UPDATELOG.txt" "$root/本番導入チェックリスト.txt" "$root/docs" "$stage/"
bash "$stage/bootstrap.sh" --stage "$stage" --time "$run_time" --web \
  --web-certificate-host "$web_host" --show-web-upload --show-web-auto-install

if [[ "$has_engine" == no ]]; then
  vendor=exp-web-service-20261201_4939-linux_x86_64.tar.gz
  cp -- "$root/packages/$vendor" "$stage/$vendor"
  bash "$kit/ekispert-update.sh" --package "$stage/$vendor" 8>&-
else
  systemctl enable eeed.service
  printf 'Existing Ekispert data retained.\n'
fi

for unit in eeed.service ekispert-auto-update.timer ekispert-tls-proxy.service; do
  systemctl is-enabled --quiet "$unit"
done
systemctl is-active --quiet ekispert-auto-update.timer
systemctl is-active --quiet ekispert-tls-proxy.service
version_xml=$(curl -fsS --max-time 5 "$version_url")
[[ "$version_xml" =~ engineVersion=\"([^\"]+)\" ]] || fail 'Ekispert data version could not be verified.'
engine_version=${BASH_REMATCH[1]}
auth_status=$(curl --silent --show-error --max-time 10 --cacert "$kit/web/certs/ca.crt" \
  --connect-to "$web_host:443:127.0.0.1:443" --output /dev/null --write-out '%{http_code}' "https://$web_host/")
[[ "$auth_status" == 401 ]] || fail 'HTTPS administrator login could not be verified.'

printf 'Installation completed. Ekispert data: %s\n' "$engine_version"
printf 'Web management: https://%s/\n' "$web_host"
printf 'Username and password file (root only): %s\n' "$auth_file"
