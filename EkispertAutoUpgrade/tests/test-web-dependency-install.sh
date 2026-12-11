#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/linux/install-web-service.sh"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "$TEST_ROOT"' EXIT

KIT_DIR="$TEST_ROOT/kit"
SYSTEMD_DIR="$TEST_ROOT/systemd"
STUB_DIR="$TEST_ROOT/stubs"
DEPENDENCY_STATE="$TEST_ROOT/dependencies-ready"
DNF_CALLS="$TEST_ROOT/dnf-calls"
mkdir -p "$KIT_DIR"/{logs,web/certs} "$SYSTEMD_DIR" "$STUB_DIR"
printf '2\n' > "$KIT_DIR/web/certs/version"
for file in server.crt server.key ca.crt ca.key; do printf 'test\n' > "$KIT_DIR/web/certs/$file"; done
cp "$ROOT_DIR/linux/web/ekispert-tls-proxy.service" "$KIT_DIR/web/ekispert-tls-proxy.service"

cat > "$STUB_DIR/id" <<'EOF'
#!/usr/bin/env bash
[ "${1:-}" = '-u' ] && { printf '0\n'; exit 0; }
exec /usr/bin/id "$@"
EOF
cat > "$STUB_DIR/perl" <<'EOF'
#!/usr/bin/env bash
[ -f "$DEPENDENCY_STATE" ]
EOF
cat > "$STUB_DIR/dnf" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DNF_CALLS"
touch "$DEPENDENCY_STATE"
EOF
cat > "$STUB_DIR/systemctl" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  is-active) exit 1 ;;
  *) exit 0 ;;
esac
EOF
cat > "$STUB_DIR/ss" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$STUB_DIR"/*

PATH="$STUB_DIR:$PATH" DEPENDENCY_STATE="$DEPENDENCY_STATE" DNF_CALLS="$DNF_CALLS" \
  EKISPERT_KIT_DIR="$KIT_DIR" EKISPERT_SYSTEMD_DIR="$SYSTEMD_DIR" \
  bash "$SCRIPT" --certificate-host 127.0.0.1

grep -q '^install -y perl perl-IO-Socket-SSL openssl iproute$' "$DNF_CALLS"
test -f "$DEPENDENCY_STATE"
test -f "$SYSTEMD_DIR/ekispert-tls-proxy.service"

printf 'Web 依存パッケージ自動導入: PASS\n'
