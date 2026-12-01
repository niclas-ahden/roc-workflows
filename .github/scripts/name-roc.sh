#!/usr/bin/env bash
# Point a release's "Compatible with:" line at a Roc release, a Roc nightly,
# or both.
#
#   .github/scripts/name-roc.sh <release-tag> <roc-release> <nightly-tag>
#   .github/scripts/name-roc.sh 0.5.4 0.1.0 nightly-2026-11-30-67e986d
#   .github/scripts/name-roc.sh 0.5.4 "" nightly-2026-11-30-67e986d
#
# Needs GH_TOKEN and GITHUB_REPOSITORY in the environment. Writes `changed`
# (true or false) to GITHUB_OUTPUT when there is one.
#
# Two workflows call this. The release flow's `claim` job runs it for the Roc
# versions that passed the advisory board's speed legs, from the checkout and
# from the drafted bundle. test-nightly-roc.yml runs it every morning, moving
# the line forward as newer Roc versions keep passing.
#
# Only ever name a Roc version that has actually passed the suite. The line is
# a claim we are making to people who will install what it names. An empty
# argument keeps what the line names today, so a red leg never takes back
# what an earlier green one claimed.
#
# The whole line is machine owned: it is replaced outright, or inserted under
# the "## Roc compiler version" heading when the notes carry no line yet, as
# with a release that was published before any Roc version had gone green.
# Anchoring on the line rather than on the first Roc link anywhere in the
# body keeps a hand written section such as "Known issues" intact: a nightly
# named there is a statement about the past and must survive.
set -euo pipefail

usage="usage: name-roc.sh <release-tag> <roc-release> <nightly-tag>"
release=${1:?$usage}
roc_release=${2-}
nightly=${3-}
[ -n "$roc_release" ] || [ -n "$nightly" ] || {
  echo "error: name a Roc release, a nightly or both. $usage" >&2
  exit 1
}

changed() {
  [ -z "${GITHUB_OUTPUT:-}" ] || echo "changed=$1" >> "$GITHUB_OUTPUT"
}

notes=$(mktemp)
trap 'rm -f "$notes" "$notes.bak" "$notes.orig"' EXIT
gh release view "$release" --json body -q .body --repo "$GITHUB_REPOSITORY" > "$notes"
cp "$notes" "$notes.orig"

# shellcheck disable=SC2016  # the backticks are markdown, not a subshell
current_nightly=$(sed -n '/^Compatible with: /s|.*\[`roc \(nightly-[^`]*\)`\].*|\1|p' "$notes" | head -1)
current_release=$(sed -n '/^Compatible with: /s|.*\[Roc \([^]]*\)\](https://github.com/roc-lang/roc/.*|\1|p' "$notes" | head -1)
roc_release=${roc_release:-$current_release}
nightly=${nightly:-$current_nightly}

release_link="[Roc $roc_release](https://github.com/roc-lang/roc/releases/tag/$roc_release)"
nightly_link="[\`roc $nightly\`](https://github.com/roc-lang/nightlies/releases/tag/$nightly)"
if [ -n "$roc_release" ] && [ -n "$nightly" ]; then
  line="Compatible with: $release_link and $nightly_link."
elif [ -n "$roc_release" ]; then
  line="Compatible with: $release_link."
else
  line="Compatible with: $nightly_link."
fi

if grep -q '^Compatible with: ' "$notes"; then
  sed -i.bak "s|^Compatible with: .*|$line|" "$notes"
elif grep -q '^## Roc compiler version' "$notes"; then
  sed -i.bak "/^## Roc compiler version/a\\
\\
$line" "$notes"
else
  # Releases from before the notes carried a compiler section have nothing to
  # update. That is not a reason to redden a green run, so say so and stop.
  echo "::warning::$release notes carry no '## Roc compiler version' section, leaving them alone"
  changed false
  exit 0
fi

# Older notes, from before Roc had releases, say only nightlies are tested
# and open with a sentence the notes no longer carry.
if [ -n "$roc_release" ]; then
  sed -i.bak 's|against the latest Roc nightly and update the compatibility line above every day\.|against the latest Roc release and the latest Roc nightly, and update the compatibility line above every day.|' "$notes"
fi
sed -i.bak "s|^Roc is currently a moving target and which version you're using matters a lot\. ||" "$notes"

if cmp -s "$notes" "$notes.orig"; then
  echo "$release notes already say: $line"
  changed false
  exit 0
fi

gh release edit "$release" --notes-file "$notes" --repo "$GITHUB_REPOSITORY"
echo "$release now says: $line"
changed true
