#!/usr/bin/env bash
# Copyright 2026 Cloudsmith Ltd
set -euo pipefail

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

# The local reusable signer and the source must both come from this revision.
for file in install.sh install.ps1; do
  test -s "$file"
  digest="$(sha256 "$file")"
  subjects="$(gh attestation verify "$file" --bundle proof/attestation.json \
    --repo "$GITHUB_REPOSITORY" --deny-self-hosted-runners \
    --signer-workflow "$GITHUB_REPOSITORY/.github/workflows/provenance.yml" \
    --signer-digest "$GITHUB_SHA" --source-digest "$GITHUB_SHA" --source-ref "$GITHUB_REF" \
    --format json --jq '.[].verificationResult.statement.subject[] | .digest.sha256 + "  " + .name')"
  # The bundle signs both scripts, so the digest must match this file name.
  grep -Fxq "$digest  $file" <<<"$subjects"
done
