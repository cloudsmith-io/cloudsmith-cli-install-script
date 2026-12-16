# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Verify CLI archive provenance before extraction with `--verify-provenance`,
  `-VerifyProvenance` or `CLOUDSMITH_CLI_VERIFY_PROVENANCE=true`. Requires GitHub CLI;
  secure shell bundle downloads also require curl unless a local bundle is provided.
- Publish a GitHub build attestation for both installer scripts.

- `--version` (`-Version` in PowerShell) accepts a major version, such as
  `1`. The installer then installs the latest release of that major version,
  from the `cloudsmith-cli-v<MAJOR>-manifest-<target>` manifest.

## [0.1.2] - 2026-07-30

### Fixed

- The release workflow verifies the published Cloudsmith files at their
  actual download path (`raw/versions/<version>/<file>`), and a failed
  download is reported as a notice instead of a spurious checksum mismatch.
- Windows activation retries transient access-denied errors from antivirus/
  indexer scans instead of failing the install.

## [0.1.0] - 2026-07-30

### Added

- Release workflow job publishing the install scripts to Cloudsmith as
  `cli.sh` and `cli.ps1` (with `SHA256SUMS`), gated on configuration and
  authenticated via the CLI's GitHub Actions OIDC exchange. Served at
  `https://install.cloudsmith.com/raw/versions/latest/cli.<sh|ps1>`.
- README instructions for installing from the published Cloudsmith URLs.
- Cross-platform `install.sh` and `install.ps1` installers for the standalone
  Cloudsmith CLI.
- Automatic platform detection, including native Arm64 selection under
  Rosetta 2, and support for selecting a specific CLI version or target.
- SHA-256 verification, archive safety checks, atomic installation, and
  concurrent-install locking.
- Preflight checks for archive and checksum tools before release archive
  downloads.
- Stable machine-readable output for CI/CD consumers.
- Cross-platform test, security scanning, release, and integration-vendoring
  workflows.
