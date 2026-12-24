#!/usr/bin/env bash
# Prepare an offline restore directory without copying the live configuration.
set -euo pipefail
umask 077

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
out=${1:?Usage: bash home-assistant/build.sh NEW_DIRECTORY}
mkdir -- "$out"
out=$(cd "$out" && pwd)
cd "$root"

work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
mkdir "$work/themes"
cp themes/mono.yaml "$work/themes/"
if ! bash themes/theme.sh --root "$work" >"$work/render.log" 2>&1; then
    cat "$work/render.log" >&2
    exit 1
fi

mkdir -p "$out"/{themes,packages,dashboards/views,www,scripts}
cp "$work/generated/applications/homeassistant/mono.yaml" "$out/themes/"
cp home-assistant/configuration.example.yaml "$out/"
cp home-assistant/dashboards/{overview,kiosk}.yaml "$out/dashboards/"
cp home-assistant/dashboards/views/{overview-home,kiosk-home,lab-pc,calendar,shared-socket,overview-lab-security,kiosk-lab-security,recordings,server,planner,overview-spending,kiosk-spending}.yaml "$out/dashboards/views/"
cp home-assistant/packages/{room,bathroom-motion-light,main-motion-light,lab-light-prompt,lab-security,water-heater,planner,jarvis-calendar,spending}.yaml "$out/packages/"
cp configs/home-assistant/lab-button.yaml "$out/packages/lab_button.yaml"
cp scripts/pc-control/home-assistant.yaml "$out/packages/pc_control.yaml"
cp home-assistant/scripts/lab_camera_check.py "$out/scripts/"
cp home-assistant/www/mono-{navigation,more-info,water-heater}.js "$out/www/"
for card in applications layout metrics; do
    cp "scripts/pc-control/$card-card.js" "$out/www/mono-pc-$card.js"
done
# Package names must be Home Assistant slugs.
for path in "$out"/packages/*-*.yaml; do
    name=${path##*/}
    mv -- "$path" "$out/packages/${name//-/_}"
done
printf 'Review %s before importing. No private values are included.\n' "$out"
