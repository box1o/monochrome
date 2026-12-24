#!/usr/bin/env bash
# Produce a self-contained transport file without any site configuration.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
tar -czf "$tmp/payload" lib/*.sh lib/paths/*.sh scripts/.init.sh scripts/monochrome \
    scripts/homelab/default.json scripts/homelab/{apps,domains,guests,profile,run,service}.sh
cat <<'HEADER'
#!/usr/bin/env bash
set -euo pipefail
umask 077
tmp=$(mktemp -d)
trap 'rm -r -- "$tmp"' EXIT
base64 -d > "$tmp/mono.tgz" <<'PAYLOAD'
HEADER
base64 "$tmp/payload"
echo PAYLOAD
# shellcheck disable=SC2016 # Expand tmp only when unpacking the bundle.
printf 'echo "%s  $tmp/mono.tgz" | sha256sum -c --quiet -\n' "$(sha256sum "$tmp/payload" | cut -d' ' -f1)"
cat <<'FOOTER'
tar -xzf "$tmp/mono.tgz" --no-same-owner -C "$tmp"
bash "$tmp/scripts/monochrome" homelab "$@"
FOOTER
