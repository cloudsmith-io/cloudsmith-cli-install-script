bats_require_minimum_version '1.5.0'

load 'helpers/fixture'

INSTALL_SH="$BATS_TEST_DIRNAME/../install.sh"

# --target is always passed explicitly so detect_target() is never exercised here.
TEST_TARGET="linux-x86_64-gnu"

setup() {
  export CLOUDSMITH_CLI_ALLOW_INSECURE_URLS=true

  FIXTURE_DIR="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$FIXTURE_DIR"
  start_fixture_server "$FIXTURE_DIR"

  INSTALL_ROOT="$BATS_TEST_TMPDIR/install-root"
  mkdir -p "$INSTALL_ROOT"
}

teardown() {
  stop_fixture_server
}

make_path_without_curl() {
  local bin="$BATS_TEST_TMPDIR/path-without-curl"
  mkdir -p "$bin"

  local cmd path
  for cmd in sh mkdir mktemp rm rmdir awk tr tar gzip gunzip cat chmod mv dirname grep cp sha256sum shasum openssl sleep; do
    path="$(command -v "$cmd" 2>/dev/null || true)"
    if [ -n "$path" ] && [ ! -e "$bin/$cmd" ]; then
      ln -s "$path" "$bin/$cmd"
    fi
  done

  printf '%s\n' "$bin"
}

make_path_without_tar() {
  local bin="$BATS_TEST_TMPDIR/path-without-tar"
  mkdir -p "$bin"

  local cmd path
  for cmd in sh mkdir mktemp rm rmdir awk tr gzip gunzip cat chmod mv dirname grep cp sha256sum shasum openssl sleep curl wget; do
    path="$(command -v "$cmd" 2>/dev/null || true)"
    if [ -n "$path" ] && [ ! -e "$bin/$cmd" ]; then
      ln -s "$path" "$bin/$cmd"
    fi
  done

  printf '%s\n' "$bin"
}

make_path_without_checksum_tool() {
  local bin="$BATS_TEST_TMPDIR/path-without-checksum-tool"
  mkdir -p "$bin"

  local cmd path
  for cmd in sh mkdir mktemp rm rmdir awk tr tar gzip gunzip cat chmod mv dirname grep cp sleep curl wget; do
    path="$(command -v "$cmd" 2>/dev/null || true)"
    if [ -n "$path" ] && [ ! -e "$bin/$cmd" ]; then
      ln -s "$path" "$bin/$cmd"
    fi
  done

  printf '%s\n' "$bin"
}

write_busybox_wget_stub() {
  local bin="$1"
  cat > "$bin/wget" <<'EOF'
#!/usr/bin/env sh
printf '%s\n' "$*" >> "$WGET_LOG"

if [ "${1-}" = "--help" ]; then
  printf '%s\n' "BusyBox wget"
  exit 0
fi

output=
url=
while [ "$#" -gt 0 ]; do
  case "$1" in
    -O) output="$2"; shift 2 ;;
    -T) shift 2 ;;
    -U) shift 2 ;;
    -q) shift ;;
    --https-only) printf '%s\n' "unexpected --https-only" >&2; exit 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done

[ -n "$output" ] || exit 3
[ -n "$url" ] || exit 3
cp "$WGET_FIXTURE_DIR/${url##*/}" "$output"
EOF
  chmod +x "$bin/wget"
}

@test "happy path: exact version installs and prints exactly four key=value lines" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]

  local bin_dir="$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith"
  local expected
  expected="version=1.19.0
target=$TEST_TARGET
bin_dir=$bin_dir
executable=$bin_dir/cloudsmith"
  [ "$output" = "$expected" ]

  [ -x "$bin_dir/cloudsmith" ]
  [ -f "$bin_dir/.cloudsmith-installation" ]

  run "$bin_dir/cloudsmith" --version
  [ "$status" -eq 0 ]
  [[ "$output" == *"CLI Package Version: 1.19.0"* ]]
}

@test "curl identifies installer requests with a custom user agent" {
  command -v curl >/dev/null 2>&1 || skip "curl is required for this test"
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]
  run grep -c '^User-Agent: cloudsmith-cli-install-script (' "$FIXTURE_SERVER_LOG"
  [ "$status" -eq 0 ]
  [ "$output" -eq 2 ]
}

@test "--help prints usage with HOME and XDG_DATA_HOME unset" {
  run --separate-stderr env -u HOME -u XDG_DATA_HOME "$INSTALL_SH" --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: install.sh"* ]]
  [[ "$output" == *"--version VERSION"* ]]
}

@test "explicit --install-root works with HOME and XDG_DATA_HOME unset" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  run --separate-stderr env -u HOME -u XDG_DATA_HOME "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]
  [ -x "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "happy path: --version latest resolves and installs the manifest's version" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  run --separate-stderr "$INSTALL_SH" \
    --version latest \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]
  local bin_dir="$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith"
  local expected
  expected="version=1.19.0
target=$TEST_TARGET
bin_dir=$bin_dir
executable=$bin_dir/cloudsmith"
  [ "$output" = "$expected" ]
  [ -x "$bin_dir/cloudsmith" ]
}

@test "major channel: --version 1 installs the 1.x release in the manifest" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  run --separate-stderr "$INSTALL_SH" \
    --version 1 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "version=1.19.0" ]
}

@test "major channel: a manifest outside the requested major version fails" {
  build_fixture "$FIXTURE_DIR" "10.0.0" "$TEST_TARGET"

  run --separate-stderr "$INSTALL_SH" \
    --version 1 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"manifest resolved '10.0.0', expected a 1.x release"* ]]
}

@test "major channel: --version 1 requests the manifest of the 1.x channel" {
  local stub_bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$stub_bin"
  cat > "$stub_bin/curl" <<'STUB'
#!/usr/bin/env bash
for arg; do :; done
printf '%s\n' "$arg" > "$BATS_TEST_TMPDIR/requested-url"
exit 22
STUB
  chmod +x "$stub_bin/curl"

  run --separate-stderr env PATH="$stub_bin:$PATH" BATS_TEST_TMPDIR="$BATS_TEST_TMPDIR" "$INSTALL_SH" \
    --version 1 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT"

  [ "$status" -ne 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/requested-url")" = "https://dl.cloudsmith.io/public/cloudsmith/cli/raw/names/cloudsmith-cli-v1-manifest-$TEST_TARGET/versions/latest/manifest.txt" ]
}

@test "--output-file writes the four result lines to a file and stdout stays empty" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local out_file="$BATS_TEST_TMPDIR/result.txt"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt" \
    --output-file "$out_file"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -f "$out_file" ]

  local bin_dir="$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith"
  local expected
  expected="version=1.19.0
target=$TEST_TARGET
bin_dir=$bin_dir
executable=$bin_dir/cloudsmith"
  [ "$(cat "$out_file")" = "$expected" ]
}

@test "install root containing spaces works end-to-end" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local spaced_root="$BATS_TEST_TMPDIR/install root with spaces"
  mkdir -p "$spaced_root"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$spaced_root" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]
  [ -x "$spaced_root/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "reuse: second run with an unchanged manifest does not re-download the archive" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"
  [ "$status" -eq 0 ]

  # Corrupt the archive without touching the manifest's sha256, so a re-download would fail checksum.
  local archive_path
  archive_path="$(fixture_archive_path "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET")"
  echo "corrupted" > "$archive_path"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]
  [[ "$stderr" == *"reusing"* ]]
}

@test "--force reinstalls even when a valid installation already exists" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"
  [ "$status" -eq 0 ]

  run --separate-stderr "$INSTALL_SH" \
    --force \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]
  [[ "$stderr" != *"reusing"* ]]
  [[ "$stderr" == *"installed Cloudsmith CLI"* ]]
}

@test "checksum mismatch fails and installs nothing" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  # Well-formed (64 hex chars) but wrong, to hit the mismatch path rather than the format check.
  set_manifest_field "$FIXTURE_DIR/manifest.txt" sha256 \
    "$(printf '0%.0s' $(seq 1 64))"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"checksum mismatch"* ]]
  [ ! -e "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "unsupported manifest schema fails" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  set_manifest_field "$FIXTURE_DIR/manifest.txt" schema 2

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"unsupported manifest schema"* ]]
}

@test "target mismatch between manifest and requested target fails" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  set_manifest_field "$FIXTURE_DIR/manifest.txt" target "other-target"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"does not match"* ]]
}

@test "requested version mismatch with manifest's resolved version fails" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.0.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"manifest resolved"* ]]
}

@test "requested version '..' is rejected before any network access" {
  run --separate-stderr "$INSTALL_SH" \
    --version '..' \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"invalid version"* ]]
}

@test "invalid sha256 in manifest (non-hex) fails" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  set_manifest_field "$FIXTURE_DIR/manifest.txt" sha256 "not-a-real-sha-value"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"invalid SHA-256"* ]]
}

@test "invalid sha256 in manifest (short hex) fails" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  set_manifest_field "$FIXTURE_DIR/manifest.txt" sha256 "abc123"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"64 hexadecimal characters"* ]]
}

@test "manifest version '..' is rejected before install paths are composed" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  set_manifest_field "$FIXTURE_DIR/manifest.txt" version '..'

  run --separate-stderr "$INSTALL_SH" \
    --version latest \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"manifest contains an invalid version"* ]]
  [ ! -e "$INSTALL_ROOT/../$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "archive entry outside cloudsmith/ is rejected" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local archive_path
  archive_path="$(fixture_archive_path "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET")"
  build_evil_archive outside "$archive_path" "1.19.0"
  sync_manifest_sha "$FIXTURE_DIR/manifest.txt" "$archive_path"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"unexpected archive entry"* ]]
  [ ! -e "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "archive entry with path traversal is rejected" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local archive_path
  archive_path="$(fixture_archive_path "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET")"
  build_evil_archive traversal "$archive_path" "1.19.0"
  sync_manifest_sha "$FIXTURE_DIR/manifest.txt" "$archive_path"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"unsafe archive entry"* ]]
  [ ! -e "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "archive symlink executable is rejected" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local archive_path
  archive_path="$(fixture_archive_path "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET")"
  build_evil_archive symlink "$archive_path" "1.19.0"
  sync_manifest_sha "$FIXTURE_DIR/manifest.txt" "$archive_path"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"unsafe link entry"* ]]
  [ ! -e "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "archive with a safe relative symlink installs" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local archive_path
  archive_path="$(fixture_archive_path "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET")"
  build_evil_archive safe-symlink "$archive_path" "1.19.0"
  sync_manifest_sha "$FIXTURE_DIR/manifest.txt" "$archive_path"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]
  [ -e "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "archive hardlink executable is rejected" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local archive_path
  archive_path="$(fixture_archive_path "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET")"
  build_evil_archive hardlink "$archive_path" "1.19.0"
  sync_manifest_sha "$FIXTURE_DIR/manifest.txt" "$archive_path"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"unsupported link entry"* ]]
  [ ! -e "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "corrupt (truncated) archive with a matching checksum fails safely" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local archive_path
  archive_path="$(fixture_archive_path "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET")"
  truncate_archive "$archive_path"
  sync_manifest_sha "$FIXTURE_DIR/manifest.txt" "$archive_path"

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [ ! -e "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "staged executable failing --version validation aborts install" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET" fail

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"failed validation"* ]]
  [ ! -e "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "staged executable reporting the wrong version aborts install" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET" wrong-version

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"did not report CLI version 1.19.0"* ]]
  [ ! -e "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
}

@test "missing tar fails before the release archive is downloaded" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local restricted_path archive_name
  restricted_path="$(make_path_without_tar)"
  archive_name="$(fixture_archive_name "1.19.0" "$TEST_TARGET")"

  run --separate-stderr env PATH="$restricted_path" \
    CLOUDSMITH_CLI_ALLOW_INSECURE_URLS=true \
    "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"tar is required"* ]]
  [[ "$(cat "$FIXTURE_SERVER_LOG")" == *"GET /manifest.txt"* ]]
  [[ "$(cat "$FIXTURE_SERVER_LOG")" != *"GET /$archive_name"* ]]
}

@test "missing checksum tools fail before the release archive is downloaded" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local restricted_path archive_name
  restricted_path="$(make_path_without_checksum_tool)"
  archive_name="$(fixture_archive_name "1.19.0" "$TEST_TARGET")"

  run --separate-stderr env PATH="$restricted_path" \
    CLOUDSMITH_CLI_ALLOW_INSECURE_URLS=true \
    "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"sha256sum, shasum, or openssl is required"* ]]
  [[ "$(cat "$FIXTURE_SERVER_LOG")" == *"GET /manifest.txt"* ]]
  [[ "$(cat "$FIXTURE_SERVER_LOG")" != *"GET /$archive_name"* ]]
}

@test "BusyBox-style wget is rejected in secure mode because it cannot enforce HTTPS redirects" {
  local no_curl_path="$BATS_TEST_TMPDIR/no-curl-secure"
  no_curl_path="$(make_path_without_curl)"
  write_busybox_wget_stub "$no_curl_path"
  unset CLOUDSMITH_CLI_ALLOW_INSECURE_URLS

  export WGET_FIXTURE_DIR="$FIXTURE_DIR"
  export WGET_LOG="$BATS_TEST_TMPDIR/wget-secure.log"
  : > "$WGET_LOG"

  run --separate-stderr env PATH="$no_curl_path" \
    WGET_FIXTURE_DIR="$WGET_FIXTURE_DIR" \
    WGET_LOG="$WGET_LOG" \
    "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "https://example.invalid/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"secure downloads require curl or GNU wget with --https-only"* ]]
  [[ "$(cat "$WGET_LOG")" == *"--help"* ]]
}

@test "BusyBox-style wget is allowed when insecure URLs are explicitly enabled" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  local no_curl_path="$BATS_TEST_TMPDIR/no-curl-insecure"
  no_curl_path="$(make_path_without_curl)"
  write_busybox_wget_stub "$no_curl_path"

  export WGET_FIXTURE_DIR="$FIXTURE_DIR"
  export WGET_LOG="$BATS_TEST_TMPDIR/wget-insecure.log"
  : > "$WGET_LOG"

  run --separate-stderr env PATH="$no_curl_path" \
    CLOUDSMITH_CLI_ALLOW_INSECURE_URLS=true \
    WGET_FIXTURE_DIR="$WGET_FIXTURE_DIR" \
    WGET_LOG="$WGET_LOG" \
    "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 0 ]
  [ -x "$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith" ]
  [[ "$(cat "$WGET_LOG")" != *"--https-only"* ]]
  run grep -c -- '-U cloudsmith-cli-install-script' "$WGET_LOG"
  [ "$status" -eq 0 ]
  [ "$output" -eq 2 ]
}

@test "http:// manifest URL without CLOUDSMITH_CLI_ALLOW_INSECURE_URLS fails" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  unset CLOUDSMITH_CLI_ALLOW_INSECURE_URLS

  run --separate-stderr "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"must use HTTPS"* ]]
}

@test "--target . is rejected" {
  run --separate-stderr "$INSTALL_SH" \
    --target '.' \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"invalid target"* ]]
}

@test "--target .. is rejected" {
  run --separate-stderr "$INSTALL_SH" \
    --target '..' \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"invalid target"* ]]
}

@test "unknown option fails with a descriptive error" {
  run --separate-stderr "$INSTALL_SH" --bogus-option

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"unknown option"* ]]
}

@test "invalid --version value is rejected before any network access" {
  run --separate-stderr "$INSTALL_SH" \
    --version '1.0;rm' \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -ne 0 ]
  [[ "$stderr" == *"invalid version"* ]]
}

@test "--help prints usage on stdout and exits 0" {
  run --separate-stderr "$INSTALL_SH" --help

  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: install.sh"* ]]
  [[ "$output" == *"--version VERSION"* ]]
}

@test "stale lock directory is respected and released once it is removed" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local final_parent="$INSTALL_ROOT/1.19.0/$TEST_TARGET"
  mkdir -p "$final_parent/.install.lock"

  local out_file="$BATS_TEST_TMPDIR/bg.out"
  local err_file="$BATS_TEST_TMPDIR/bg.err"

  "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt" \
    >"$out_file" 2>"$err_file" &
  local bg_pid=$!

  sleep 2
  rmdir "$final_parent/.install.lock"

  wait "$bg_pid"
  local bg_status=$?

  [ "$bg_status" -eq 0 ]
  [ -x "$final_parent/cloudsmith/cloudsmith" ]
}

@test "a waiter that dies does not remove another installer's lock" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local final_parent="$INSTALL_ROOT/1.19.0/$TEST_TARGET"
  mkdir -p "$final_parent/.install.lock"

  "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt" \
    >"$BATS_TEST_TMPDIR/bg.out" 2>"$BATS_TEST_TMPDIR/bg.err" &
  local bg_pid=$!

  sleep 2
  kill -TERM "$bg_pid"

  local bg_status=0
  wait "$bg_pid" || bg_status=$?

  [ "$bg_status" -ne 0 ]
  [ -d "$final_parent/.install.lock" ]
}

@test "a signal during lock acquisition exits without leaving a stale lock" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local final_parent="$INSTALL_ROOT/1.19.0/$TEST_TARGET"
  local shim_dir="$BATS_TEST_TMPDIR/signal-mkdir"
  local signal_marker="$BATS_TEST_TMPDIR/mkdir-sent-signal"
  mkdir -p "$shim_dir"

  cat > "$shim_dir/mkdir" <<'EOF'
#!/usr/bin/env bash
"$REAL_MKDIR" "$@"
status=$?
last_arg=
for arg do last_arg="$arg"; done
if [ "$status" -eq 0 ]; then
  case "$last_arg" in
    */.install.lock)
      : > "$MKDIR_SIGNAL_MARKER"
      kill -TERM "$CLOUDSMITH_CLI_LOCK_OWNER_PID"
      ;;
  esac
fi
exit "$status"
EOF
  chmod +x "$shim_dir/mkdir"

  run --separate-stderr env \
    PATH="$shim_dir:$PATH" \
    REAL_MKDIR="$(command -v mkdir)" \
    MKDIR_SIGNAL_MARKER="$signal_marker" \
    "$INSTALL_SH" \
    --version 1.19.0 \
    --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt"

  [ "$status" -eq 143 ]
  [ -f "$signal_marker" ]
  [ ! -e "$final_parent/.install.lock" ]
  [ ! -e "$final_parent/cloudsmith/cloudsmith" ]
}

@test "concurrent installs of the same version both succeed" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"

  local out1="$BATS_TEST_TMPDIR/out1.txt" out2="$BATS_TEST_TMPDIR/out2.txt"
  local err1="$BATS_TEST_TMPDIR/err1.txt" err2="$BATS_TEST_TMPDIR/err2.txt"

  "$INSTALL_SH" \
    --version 1.19.0 --target "$TEST_TARGET" --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt" >"$out1" 2>"$err1" &
  local pid1=$!

  "$INSTALL_SH" \
    --version 1.19.0 --target "$TEST_TARGET" --install-root "$INSTALL_ROOT" \
    --manifest-url "$FIXTURE_URL/manifest.txt" >"$out2" 2>"$err2" &
  local pid2=$!

  wait "$pid1"; local status1=$?
  wait "$pid2"; local status2=$?

  [ "$status1" -eq 0 ]
  [ "$status2" -eq 0 ]

  local bin="$INSTALL_ROOT/1.19.0/$TEST_TARGET/cloudsmith/cloudsmith"
  [ -x "$bin" ]
  run "$bin" --version
  [ "$status" -eq 0 ]
  [[ "$output" == *"CLI Package Version: 1.19.0"* ]]
}

@test "strict provenance verifies the requested platform and never trusts a cached install" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  export PATH="$bin:$PATH"
  export CLOUDSMITH_CLI_PROVENANCE_BUNDLE="$BATS_TEST_TMPDIR/bundle"
  export SUBJECT_FILE="$BATS_TEST_TMPDIR/subjects"
  touch "$CLOUDSMITH_CLI_PROVENANCE_BUNDLE"
  local archive
  archive="$(fixture_archive_path "$FIXTURE_DIR" 1.19.0 "$TEST_TARGET")"
  printf '%s  %s\n' "$(fixture_sha256 "$archive")" "${archive##*/}" > "$SUBJECT_FILE"
  cat > "$bin/gh" <<'STUB'
#!/bin/sh
set -eu
case "$*" in
  "attestation verify "*"--hostname github.com --repo cloudsmith-io/cloudsmith-cli --source-ref refs/tags/v1.19.0 --deny-self-hosted-runners --cert-identity https://github.com/cloudsmith-io/cloudsmith-cli/.github/workflows/provenance.yml@refs/tags/v1.19.0 "*) ;;
  *) exit 2 ;;
esac
[ "${CLICOLOR_FORCE:-}" = 0 ] || exit 3
cat "$SUBJECT_FILE"
STUB
  chmod +x "$bin/gh"
  local args=(--version 1.19.0 --target "$TEST_TARGET" --install-root "$INSTALL_ROOT" --manifest-url "$FIXTURE_URL/manifest.txt")
  export CLICOLOR_FORCE=1
  run --separate-stderr "$INSTALL_SH" --verify-provenance "${args[@]}"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 4 ]
  [[ "$stderr" == *"archive provenance verified"* ]]

  export CLOUDSMITH_CLI_VERIFY_PROVENANCE=true
  printf '%s  other-platform.tar.gz\n' "$(fixture_sha256 "$archive")" > "$SUBJECT_FILE"
  run --separate-stderr "$INSTALL_SH" "${args[@]}"
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"provenance does not match"* ]]

  printf '#!/bin/sh\nexit 1\n' > "$bin/gh"
  run --separate-stderr "$INSTALL_SH" "${args[@]}"
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"provenance verification failed"* ]]
}

@test "strict provenance requires GitHub CLI before any download" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local no_gh_path
  no_gh_path="$(make_path_without_curl)"
  ln -s "$(command -v curl)" "$no_gh_path/curl"
  run --separate-stderr env PATH="$no_gh_path" "$INSTALL_SH" --verify-provenance --version 1.19.0 \
    --target "$TEST_TARGET" --install-root "$INSTALL_ROOT" --manifest-url "$FIXTURE_URL/manifest.txt"
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"provenance verification requires GitHub CLI (gh)"* ]]
  [[ "$(cat "$FIXTURE_SERVER_LOG")" != *"GET /manifest.txt"* ]]
}

@test "strict provenance reports a provenance bundle that cannot be downloaded" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  export PATH="$bin:$PATH"
  export CLOUDSMITH_CLI_PROVENANCE_BUNDLE="$FIXTURE_URL/missing-attestation.json"
  printf '#!/bin/sh\nexit 0\n' > "$bin/gh"
  chmod +x "$bin/gh"
  run --separate-stderr "$INSTALL_SH" --verify-provenance --version 1.19.0 --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" --manifest-url "$FIXTURE_URL/manifest.txt"
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"could not download the provenance bundle for CLI v1.19.0"* ]]
}

@test "strict provenance requires curl for secure bundle URLs on wget-only hosts" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local archive_name no_curl_path
  archive_name="$(fixture_archive_name "1.19.0" "$TEST_TARGET")"
  set_manifest_field "$FIXTURE_DIR/manifest.txt" url "https://example.invalid/$archive_name"
  no_curl_path="$(make_path_without_curl)"
  cat > "$no_curl_path/wget" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$WGET_LOG"
if [ "${1-}" = "--help" ]; then
  echo --https-only
  exit 0
fi
while [ "$#" -gt 0 ]; do
  case "$1" in
    -O) output="$2"; shift 2 ;;
    -T|-U) shift 2 ;;
    -q|--https-only) shift ;;
    *) url="$1"; shift ;;
  esac
done
cp "$WGET_FIXTURE_DIR/${url##*/}" "$output"
STUB
  printf '#!/bin/sh\ncat "$SUBJECT_FILE"\n' > "$no_curl_path/gh"
  chmod +x "$no_curl_path/wget" "$no_curl_path/gh"
  export WGET_FIXTURE_DIR="$FIXTURE_DIR"
  export WGET_LOG="$BATS_TEST_TMPDIR/wget-bundle.log"
  export SUBJECT_FILE="$BATS_TEST_TMPDIR/subjects"
  printf '%s  %s\n' "$(fixture_sha256 "$FIXTURE_DIR/$archive_name")" "$archive_name" > "$SUBJECT_FILE"
  export CLOUDSMITH_CLI_PROVENANCE_BUNDLE="http://example.invalid/attestation.json"
  unset CLOUDSMITH_CLI_ALLOW_INSECURE_URLS

  run --separate-stderr env PATH="$no_curl_path" "$INSTALL_SH" \
    --verify-provenance --version 1.19.0 --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" --manifest-url "https://example.invalid/manifest.txt"
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"provenance bundle URL must use HTTPS"* ]]
  [[ "$(cat "$WGET_LOG")" != *"attestation.json"* ]]

  export CLOUDSMITH_CLI_PROVENANCE_BUNDLE="https://example.invalid/attestation.json"
  : > "$WGET_LOG"
  run --separate-stderr env PATH="$no_curl_path" "$INSTALL_SH" \
    --verify-provenance --version 1.19.0 --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" --manifest-url "https://example.invalid/manifest.txt"
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"secure provenance bundle downloads require curl"* ]]
  [[ "$(cat "$WGET_LOG")" != *"attestation.json"* ]]

  touch "$FIXTURE_DIR/attestation.json"
  export CLOUDSMITH_CLI_PROVENANCE_BUNDLE="$FIXTURE_DIR/attestation.json"
  run --separate-stderr env PATH="$no_curl_path" "$INSTALL_SH" \
    --verify-provenance --version 1.19.0 --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" --manifest-url "https://example.invalid/manifest.txt"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"archive provenance verified"* ]]

  export CLOUDSMITH_CLI_ALLOW_INSECURE_URLS=true
  export CLOUDSMITH_CLI_PROVENANCE_BUNDLE="http://example.invalid/attestation.json"
  : > "$WGET_LOG"
  run --separate-stderr env PATH="$no_curl_path" "$INSTALL_SH" \
    --verify-provenance --version 1.19.0 --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" --manifest-url "https://example.invalid/manifest.txt"
  [ "$status" -eq 0 ]
  [[ "$(cat "$WGET_LOG")" == *"http://example.invalid/attestation.json"* ]]
}

@test "strict provenance restricts curl bundle redirects to HTTPS" {
  build_fixture "$FIXTURE_DIR" "1.19.0" "$TEST_TARGET"
  local archive_name bin="$BATS_TEST_TMPDIR/bin"
  archive_name="$(fixture_archive_name "1.19.0" "$TEST_TARGET")"
  set_manifest_field "$FIXTURE_DIR/manifest.txt" url "https://example.invalid/$archive_name"
  touch "$FIXTURE_DIR/attestation.json"
  mkdir -p "$bin"
  export PATH="$bin:$PATH"
  export CURL_FIXTURE_DIR="$FIXTURE_DIR"
  export CURL_LOG="$BATS_TEST_TMPDIR/curl-bundle.log"
  export SUBJECT_FILE="$BATS_TEST_TMPDIR/subjects"
  printf '%s  %s\n' "$(fixture_sha256 "$FIXTURE_DIR/$archive_name")" "$archive_name" > "$SUBJECT_FILE"
  cat > "$bin/curl" <<'STUB'
#!/bin/sh
printf '%s\n' "$*" >> "$CURL_LOG"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --output) output="$2"; shift 2 ;;
    --proto|--proto-redir|--user-agent|--retry|--retry-delay|--connect-timeout|--max-time) shift 2 ;;
    --*) shift ;;
    *) url="$1"; shift ;;
  esac
done
cp "$CURL_FIXTURE_DIR/${url##*/}" "$output"
STUB
  printf '#!/bin/sh\ncat "$SUBJECT_FILE"\n' > "$bin/gh"
  chmod +x "$bin/curl" "$bin/gh"
  export CLOUDSMITH_CLI_PROVENANCE_BUNDLE="https://example.invalid/attestation.json"
  unset CLOUDSMITH_CLI_ALLOW_INSECURE_URLS

  run --separate-stderr "$INSTALL_SH" --verify-provenance --version 1.19.0 --target "$TEST_TARGET" \
    --install-root "$INSTALL_ROOT" --manifest-url "https://example.invalid/manifest.txt"
  [ "$status" -eq 0 ]
  run grep 'attestation.json' "$CURL_LOG"
  [ "$status" -eq 0 ]
  [[ "$output" == *"--proto =https --proto-redir =https"* ]]
}

@test "strict provenance accepts the Windows zip archive name" {
  command -v zipinfo >/dev/null 2>&1 || skip "Info-ZIP unzip is required"
  build_fixture "$FIXTURE_DIR" "1.19.0" windows-x86_64
  local staging="$BATS_TEST_TMPDIR/zip-staging" archive="$FIXTURE_DIR/cloudsmith-1.19.0-windows-x86_64.zip"
  mkdir -p "$staging"
  tar -xzf "$(fixture_archive_path "$FIXTURE_DIR" 1.19.0 windows-x86_64)" -C "$staging"
  mv "$staging/cloudsmith/cloudsmith" "$staging/cloudsmith/cloudsmith.exe"
  ( cd "$staging" && python3 -m zipfile -c "$archive" cloudsmith )
  set_manifest_field "$FIXTURE_DIR/manifest.txt" archive "${archive##*/}"
  set_manifest_field "$FIXTURE_DIR/manifest.txt" url "$FIXTURE_URL/${archive##*/}"
  sync_manifest_sha "$FIXTURE_DIR/manifest.txt" "$archive"
  local bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  export PATH="$bin:$PATH"
  export CLOUDSMITH_CLI_PROVENANCE_BUNDLE="$BATS_TEST_TMPDIR/bundle"
  touch "$CLOUDSMITH_CLI_PROVENANCE_BUNDLE"
  printf '#!/bin/sh\nprintf "%%s  %%s\\n" %s %s\n' "$(fixture_sha256 "$archive")" "${archive##*/}" > "$bin/gh"
  chmod +x "$bin/gh"
  run --separate-stderr "$INSTALL_SH" --verify-provenance --version 1.19.0 --target windows-x86_64 \
    --install-root "$INSTALL_ROOT" --manifest-url "$FIXTURE_URL/manifest.txt"
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"archive provenance verified"* ]]
}
