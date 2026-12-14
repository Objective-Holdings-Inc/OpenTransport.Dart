#!/usr/bin/env bash
# Copyright (c) 2026 Objective Holdings Inc.
# SPDX-License-Identifier: LicenseRef-Objective-Holdings-SAL-1.0
# Source-available, not open source. Use is subject to LICENSE.md in the repository root.
# Prepares a release in this checkout and checks it. Publishes nothing and pushes nothing.
#
#   Scripts/package_release.sh <version>
#
# It sets <version> on every published package (Scripts/set_version.dart), commits that locally so the
# registry sees a clean tree, resolves, and runs `dart pub publish --dry-run` on each published package, the
# dependencies first. A warning is a failure. Run it in a scratch clone or worktree: it commits.
set -euo pipefail

version="${1:?usage: Scripts/package_release.sh <version>}"

if [ -n "$(git status --porcelain)" ]; then
  echo "the tree is not clean; run this in a scratch clone or worktree" >&2
  exit 1
fi

dart pub get
dart Scripts/set_version.dart set "$version"
# A release (no beta suffix) changes nothing in the tree, so the commit may be empty.
git -c user.name=release -c user.email=noreply@objective.holdings commit --quiet --allow-empty -am "release $version"
dart pub get

order="$(dart Scripts/set_version.dart order)"
while IFS= read -r dir; do
  echo "== dart pub publish --dry-run: $dir"
  (cd "$dir" && dart pub publish --dry-run)
done <<<"$order"
