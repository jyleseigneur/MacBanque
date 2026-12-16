#!/bin/bash
# Launches MacBanque on a copy of the RealBank sample account and saves PNG snapshots of its windows.
# Usage: scripts/snapshots.sh <output-dir> [dialog]   (dialog: editor, edit-split, configure, scheduled,
#        search, balance, settings, pointing, forecast, select-cards)
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?output directory}"
sheet="${2:-}"
app="${BM_APP:-/tmp/bm-dd/Build/Products/Debug/MacBanque.app}"
work="$(mktemp -d)"
cp "Tests/Fixtures/Compte Exemple.rbk" "$work/Compte Exemple.rbk"
rm -rf "$out"
pkill -x MacBanque 2>/dev/null || true
sleep 1
# Through LaunchServices, like a double click in the Finder (a direct exec would not open the file).
open -a "$app" --env BM_SNAPSHOT_DIR="$out" --env BM_OPEN_SHEET="$sheet" "$work/Compte Exemple.rbk"
sleep "${BM_WAIT:-9}"
pkill -x MacBanque 2>/dev/null || true
ls "$out"
