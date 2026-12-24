#!/usr/bin/env bash
# Run from an authenticated checkout. Use bundle.sh for a standalone copy.
set -euo pipefail
umask 077

if [[ -z ${BASH_SOURCE[0]:-} ]]; then
    echo 'Run bash homelab.sh from the private checkout or copy the standalone bundle.' >&2
    exit 2
fi
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
exec bash "$root/scripts/monochrome" homelab "$@"
