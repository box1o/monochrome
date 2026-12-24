#!/usr/bin/env bash
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/../.init.sh"

settings=/etc/monochrome/backup.json
root=$(exec::query jq -er .root "$settings")
services=$(exec::query jq -er .services "$settings")
drive=$(exec::query jq -er .drive "$settings")
recipient=$(fs::read /etc/monochrome/recipient)
work=$(exec::capture mktemp -d)
trap 'fs::remove_tree "$work"' EXIT
exec::query jq .folders "$settings" | fs::write "$work/folders.json"
bash "$MONO_HELPER_DIR/backup/backup.sh" scheduled --root "$root" --services "$services" \
    --drive "$drive" --recipient "$recipient" --folders-file "$work/folders.json"
