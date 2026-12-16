bats_require_minimum_version '1.5.0'

load 'helpers/fixture'

VERIFY_SH="$BATS_TEST_DIRNAME/../scripts/verify-provenance.sh"

setup() {
  cd "$BATS_TEST_TMPDIR"
  printf 'posix\n' > install.sh
  printf 'powershell\n' > install.ps1
  mkdir bin proof
  touch proof/attestation.json
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH" GITHUB_REPOSITORY=owner/repo GITHUB_SHA=abc GITHUB_REF=refs/tags/v1.0.0
  cat > bin/gh <<'STUB'
#!/bin/sh
case "$*" in
  *"--repo owner/repo --deny-self-hosted-runners --signer-workflow owner/repo/.github/workflows/provenance.yml --signer-digest abc --source-digest abc --source-ref refs/tags/v1.0.0 "*) ;;
  *) exit 2 ;;
esac
cat "$SUBJECTS"
STUB
  chmod +x bin/gh
  export SUBJECTS="$BATS_TEST_TMPDIR/subjects"
}

sign() {
  for file in "$@"; do printf '%s  %s\n' "$(fixture_sha256 "$file")" "$file"; done > "$SUBJECTS"
}

@test "accepts both scripts signed under their own names" {
  sign install.sh install.ps1
  run bash "$VERIFY_SH"
  [ "$status" -eq 0 ]
}

@test "rejects a signed script under the other script's name" {
  sign install.sh install.ps1
  cp install.ps1 install.sh
  run bash "$VERIFY_SH"
  [ "$status" -ne 0 ]
}

@test "rejects a failed verification" {
  sign install.sh install.ps1
  printf '#!/bin/sh\nexit 1\n' > bin/gh
  run bash "$VERIFY_SH"
  [ "$status" -ne 0 ]
}
