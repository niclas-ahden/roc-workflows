#!/usr/bin/env bash
# Install a Roc nightly or release and put it on the PATH of later steps.
#
#   install-roc.sh nightly-2026-08-23-fb208ba
#   install-roc.sh 0.1.0
#
# Needs GH_TOKEN, and the RUNNER_* and GITHUB_PATH variables of a job. Writes
# the tag to GITHUB_OUTPUT as `tag`, so a step that gives itself an id can
# name that compiler afterwards.
set -euo pipefail

ROC_TAG=${1:?usage: install-roc.sh <nightly-or-release-tag>}
[ -z "${GITHUB_OUTPUT:-}" ] || echo "tag=$ROC_TAG" >> "$GITHUB_OUTPUT"

# Nightlies and releases ship the same assets from different repositories.
case "$ROC_TAG" in
  nightly-*) repo=roc-lang/nightlies ;;
  *)         repo=roc-lang/roc ;;
esac

# One asset per system. Windows is the only system whose Roc ships as a zip
# rather than a tarball.
case "$RUNNER_OS-$RUNNER_ARCH" in
  Linux-X64)   asset=linux_x86_64        ; archive=tar.gz ;;
  Linux-ARM64) asset=linux_arm64         ; archive=tar.gz ;;
  macOS-ARM64) asset=macos_apple_silicon ; archive=tar.gz ;;
  macOS-X64)   asset=macos_x86_64        ; archive=tar.gz ;;
  Windows-X64) asset=windows_x86_64      ; archive=zip    ;;
  *)
    echo "error: no roc asset for $RUNNER_OS-$RUNNER_ARCH" >&2
    exit 1
    ;;
esac

url=$(gh release view "$ROC_TAG" --repo "$repo" --json assets \
        -q ".assets[] | select(.name | test(\"$asset\")) | .url")
[ -n "$url" ] || { echo "error: no $asset asset on $repo $ROC_TAG" >&2; exit 1; }

# RUNNER_TEMP is a backslash path on Windows, which neither this bash nor
# tar's -C reads as one. Forward slashes work in both, and in the PATH entry
# later steps inherit. A no-op everywhere else.
dest="${RUNNER_TEMP//\\//}/roc"
mkdir -p "$dest"

curl -sSL -o "roc_download.$archive" "$url"

# Both archives hold a single top-level directory. Do not reach for tar on
# the zip: a Windows runner's bash can resolve `tar` to MSYS's GNU tar, which
# cannot read a zip at all.
if [ "$archive" = zip ]; then
  powershell -NoProfile -NonInteractive -Command \
    "Expand-Archive -LiteralPath 'roc_download.zip' -DestinationPath 'roc_unzipped' -Force"
  mv roc_unzipped/*/* "$dest"/
  rm -rf roc_unzipped
else
  tar -xzf "roc_download.$archive" --strip-components=1 -C "$dest"
fi
rm "roc_download.$archive"

[ -f "$dest/roc" ] || [ -f "$dest/roc.exe" ] || {
  echo "error: no roc binary landed in $dest" >&2
  ls -la "$dest" >&2
  exit 1
}

echo "$dest" >> "$GITHUB_PATH"
"$dest"/roc --version
