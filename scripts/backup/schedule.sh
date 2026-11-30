#!/usr/bin/env bash
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/../.init.sh"

((EUID == 0)) || log::fatal 'The schedule installer requires root'
user=$1
home=$2
config=$3
state=$4
[[ $(user::home "$user") == "$home" ]] || log::fatal 'User home does not match'
[[ $home == /* && $config == /* && $state == /* ]] || log::fatal 'Expected absolute private paths'
# Unit values are quoted; reject specifiers, quotes and control characters.
for value in "$home" "$config" "$state"; do
    [[ $value != *['"%\']* && $value != *$'\n'* && $value != *$'\r'* ]] || log::fatal 'Unsupported character in schedule path'
done
exec::query jq -e '.root | startswith("/")' "$config/selection.json" >/dev/null
runtime=/usr/local/lib/monochrome-backup
fs::mkdir "$runtime/lib"
fs::mkdir "$runtime/scripts/backup"
fs::mkdir "$runtime/scripts/server"
exec::run cp -a -- "$MONO_LIB_DIR/." "$runtime/lib/"
fs::copy_file "$MONO_HELPER_DIR/.init.sh" "$runtime/scripts/.init.sh"
exec::run cp -a -- "$MONO_HELPER_DIR/backup/." "$runtime/scripts/backup/"
exec::run cp -a -- "$MONO_HELPER_DIR/server/." "$runtime/scripts/server/"
exec::run chown -R root:root "$runtime"
exec::run chmod -R go-w "$runtime"
fs::mkdir /etc/monochrome
fs::chmod 700 /etc/monochrome
fs::copy_file "$config/selection.json" /etc/monochrome/backup.json
fs::chmod 600 /etc/monochrome/backup.json
recipient=$(exec::query age-keygen -y "$config/identity.txt")
[[ $recipient =~ ^age1[a-z0-9]+$ ]] || log::fatal 'Invalid recovery recipient'
printf '%s\n' "$recipient" | fs::write /etc/monochrome/recipient
uid=$(exec::query id -u "$user")
gid=$(exec::query id -g "$user")
if [[ ! -e $state/automatic.log ]]; then printf '' | fs::write "$state/automatic.log"; fi
fs::chown "$uid:$gid" "$state/automatic.log"
fs::chmod 600 "$state/automatic.log"
cat <<EOF | fs::write /etc/systemd/system/monochrome-backup.service
[Unit]
Description=Monochrome encrypted backup
Wants=network-online.target
After=network-online.target docker.service
StartLimitIntervalSec=6h
StartLimitBurst=3

[Service]
Type=oneshot
Restart=on-failure
RestartSec=30min
Environment="HOME=$home" "USER=$user" "XDG_CONFIG_HOME=${config%/monochrome}" "XDG_STATE_HOME=${state%/monochrome/backups}" "SUDO_UID=$uid" "SUDO_GID=$gid"
ExecStart=/bin/bash $runtime/scripts/backup/job.sh
UMask=0077
Nice=10
TimeoutStartSec=2h
StandardOutput=append:$state/automatic.log
StandardError=append:$state/automatic.log
EOF
cat <<'EOF' | fs::write /etc/systemd/system/monochrome-backup.timer
[Unit]
Description=Monochrome backups twice a week

[Timer]
OnCalendar=Mon,Thu *-*-* 03:00:00 Europe/Chisinau
Persistent=true
AccuracySec=1min

[Install]
WantedBy=timers.target
EOF
exec::run systemd-analyze verify /etc/systemd/system/monochrome-backup.service /etc/systemd/system/monochrome-backup.timer
exec::run systemctl daemon-reload
exec::run systemctl enable --now monochrome-backup.timer
