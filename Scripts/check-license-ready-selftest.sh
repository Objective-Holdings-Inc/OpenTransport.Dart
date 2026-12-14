#!/usr/bin/env bash
# Copyright (c) 2026 Objective Holdings Inc.
# SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
# Source-available, not open source. Use is subject to LICENSE.md in the repository root.
# Checks check-license-ready.sh in a throwaway folder: a tree with every placeholder filled in passes; a tree
# with one placeholder, one draft marker or one missing file fails. Reads the repository, writes only to the
# temporary folder, and never tags or publishes.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"
guard="$here/check-license-ready.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

copied=(LICENSE.md CLA.md CONTRIBUTING.md README.md)
for pubspec in "$repo"/packages/*/pubspec.yaml; do
  dir="packages/$(basename "$(dirname "$pubspec")")"
  copied+=("$dir/pubspec.yaml" "$dir/LICENSE" "$dir/README.md")
done

fresh_tree() {
  rm -rf "$work/tree"
  mkdir -p "$work/tree"
  for file in "${copied[@]}"; do
    mkdir -p "$work/tree/$(dirname "$file")"
    sed -e 's/PLACEHOLDER, owner to fill/filled in/g' \
        -e 's/DRAFT, not yet in force/in force/g' "$repo/$file" > "$work/tree/$file"
  done
}

expect() { # expect <0|1> <description>
  local want="$1" what="$2" got=0
  bash "$guard" "$work/tree" > "$work/out" 2>&1 || got=$?
  if [[ "$got" != "$want" ]]; then
    echo "FAIL: $what (exit $got, wanted $want)" >&2
    cat "$work/out" >&2
    exit 1
  fi
  echo "ok: $what (exit $got)"
}

fresh_tree
expect 0 "every placeholder filled in and no draft marker"

fresh_tree
echo 'Contact licensing@<DOMAIN — PLACEHOLDER, owner to fill>' >> "$work/tree/LICENSE.md"
expect 1 "one placeholder left in LICENSE.md"

fresh_tree
echo 'Version 1.0. DRAFT, not yet in force.' >> "$work/tree/CLA.md"
expect 1 "the draft marker left in CLA.md"

fresh_tree
echo '<EFFECTIVE DATE — PLACEHOLDER, owner to fill>' >> "$work/tree/packages/open_transport/pubspec.yaml"
expect 1 "one placeholder left in packages/open_transport/pubspec.yaml"

fresh_tree
rm "$work/tree/CLA.md"
expect 1 "CLA.md missing"

fresh_tree
echo '<EFFECTIVE DATE — PLACEHOLDER, owner to fill>' >> "$work/tree/README.md"
expect 1 "one placeholder left in README.md"

if [[ "$(id -u)" != 0 ]]; then
  fresh_tree
  chmod 000 "$work/tree/CLA.md"
  expect 1 "CLA.md unreadable (a grep error is not a pass)"
  chmod 600 "$work/tree/CLA.md"
fi

if bash "$guard" "$repo" > /dev/null 2>&1; then
  echo "the repository itself passes the guard (no placeholder, no draft marker)"
else
  echo "note: the repository itself still has placeholders or the draft marker, so the guard refuses a release (expected until they are filled in)"
fi
