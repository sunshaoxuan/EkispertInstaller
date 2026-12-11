#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPDATER="$ROOT_DIR/linux/ekispert-update.sh"
TEST_ROOT="$ROOT_DIR/.test-eeed-native-service"
KIT_DIR="$TEST_ROOT/kit"
INSTALL_DIR="$TEST_ROOT/install/ekispert"
ETC_DIR="$TEST_ROOT/etc"
SYSTEMD_DIR="$TEST_ROOT/systemd"
STUB_DIR="$TEST_ROOT/stubs"
PACKAGE="$KIT_DIR/inbox/exp-web-service-20260802_4841-linux_x86_64.tar.gz"

cleanup() { rm -rf "$TEST_ROOT"; }
trap cleanup EXIT
cleanup
mkdir -p "$KIT_DIR/inbox" "$TEST_ROOT/package/exp-web-service" "$ETC_DIR/init.d" "$SYSTEMD_DIR" "$STUB_DIR"

cat > "$TEST_ROOT/package/exp-web-service/install.sh" <<'EOF'
#!/usr/bin/env bash
set -Eeuo pipefail
INSTALL_PATH=''
while [ "$#" -gt 0 ]; do
  case "$1" in --install_path) INSTALL_PATH="$2"; shift 2 ;; *) shift ;; esac
done
mkdir -p "$INSTALL_PATH" "$EKISPERT_ETC_DIR/init.d"
printf 'installed\n' > "$INSTALL_PATH/eeed"
printf '<Server port="4747" />\n' > "$EKISPERT_ETC_DIR/eeed.conf"
cat > "$EKISPERT_ETC_DIR/init.d/eeed" <<'INIT'
#!/usr/bin/env bash
exit 0
INIT
chmod +x "$EKISPERT_ETC_DIR/init.d/eeed"
printf 'ekispert install successfully !!\n'
EOF
chmod +x "$TEST_ROOT/package/exp-web-service/install.sh"
tar -C "$TEST_ROOT/package" -czf "$PACKAGE" exp-web-service

cat > "$STUB_DIR/id" <<'EOF'
#!/usr/bin/env bash
[ "${1:-}" = '-u' ] && { printf '0\n'; exit 0; }
exit 0
EOF
cat > "$STUB_DIR/systemctl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> '$TEST_ROOT/systemctl.log'
if [[ "\$*" == 'start eeed.service' ]]; then
  grep -o 'port="[0-9]*"' '$ETC_DIR/eeed.conf' >> '$TEST_ROOT/started-ports'
fi
exit 0
EOF
cat > "$STUB_DIR/chkconfig" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$STUB_DIR/flock" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$STUB_DIR/pgrep" <<'EOF'
#!/usr/bin/env bash
printf '1234\n'
EOF
cat > "$STUB_DIR/curl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *search/course/extreme*) printf '<ResultSet engineVersion="202608_02a"><Course><Point><Name>東京</Name></Point><Point><Name>新宿</Name></Point></Course></ResultSet>\n' ;;
  *) printf '<Result engineVersion="202608_02a"/>\n' ;;
esac
EOF
cat > "$STUB_DIR/sleep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$STUB_DIR"/*

PATH="$STUB_DIR:$PATH" EKISPERT_ETC_DIR="$ETC_DIR" EKISPERT_SYSTEMD_DIR="$SYSTEMD_DIR" \
  bash "$UPDATER" --kit-dir "$KIT_DIR" --install-path "$INSTALL_DIR" --package "$PACKAGE"

UNIT="$SYSTEMD_DIR/eeed.service"
test -f "$UNIT"
grep -q '^Type=forking$' "$UNIT"
grep -q "^ExecStart=$ETC_DIR/init.d/eeed start$" "$UNIT"
grep -q "^ExecStop=$ETC_DIR/init.d/eeed stop$" "$UNIT"
grep -qx 'enable eeed.service' "$TEST_ROOT/systemctl.log"
grep -qx 'start eeed.service' "$TEST_ROOT/systemctl.log"
find "$KIT_DIR/history" -type f -name '*.tsv' -exec grep -q $'\tsuccess\t' {} \;
find "$KIT_DIR/archive" -type f -name 'exp-web-service-20260802_4841-linux_x86_64.tar.gz' -print -quit | grep -q .
find "$KIT_DIR/archive" -type f -name 'course-tokyo-shinjuku-after.xml' -exec grep -q '<Name>新宿</Name>' {} \;
grep -q '経路探索確認完了: 東京→新宿, 経路数=1, engineVersion=202608_02a' "$KIT_DIR/logs/$(date +%Y-%m).log"

archived_package=$(find "$KIT_DIR/archive" -type f -name 'exp-web-service-20260802_4841-linux_x86_64.tar.gz' -print -quit)
cp -- "$archived_package" "$PACKAGE"
printf '<Server port="80" />\n' > "$ETC_DIR/eeed.conf"
PATH="$STUB_DIR:$PATH" EKISPERT_ETC_DIR="$ETC_DIR" EKISPERT_SYSTEMD_DIR="$SYSTEMD_DIR" \
  bash "$UPDATER" --kit-dir "$KIT_DIR" --install-path "$INSTALL_DIR" --scheduled
grep -qx '<Server port="80" />' "$ETC_DIR/eeed.conf"
test "$(cat "$TEST_ROOT/started-ports")" = $'port="4747"\nport="80"'

printf 'eeed default start and scheduled custom port preservation: PASS\n'
