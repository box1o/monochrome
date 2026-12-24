#!/usr/bin/env bash
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/../.init.sh"
source "$MONO_HELPER_DIR/server/common.sh"

script::init
args::option --name host --default ""
args::option --name root --default ""
args::option --name services --default ""
args::option --name folders-file --default ""
args::option --name output --default ""
args::option --name file --default ""
args::option --name target --default ""
args::option --name drive --default monochrome-drive
args::option --name recipient --default ""
args::option --name identity --default ""
args::flag --name all
args::flag --name local-only
script::parse "$@"
script::require_count 0 1
BACKUP_ACTION=${SCRIPT_ARGS[0]:-menu}
case "$BACKUP_ACTION" in menu | create | restore | setup | login | upload | list | folder | check | automatic | scheduled) ;; *) log::fatal --code 2 'Unknown backup action' ;; esac
if args::has help; then
    cat <<'HELP'
Usage: monochrome backup [create|restore|automatic|setup|login|upload|list|folder|check] [options]
       monochrome server setup [options]

Without an action, opens a terminal menu. Select all apps/folders or individual
entries. Google Drive uses monochrome-backups in the root of your Drive.

  --host SSH-ALIAS      Run on another machine; forwards the local OAuth port.
  --root PATH          Existing service root; otherwise detected automatically.
  --all                Back up all discovered apps and saved folders.
  --services CSV       Explicit home,vault, home, vault, or none (no selection UI).
  --folders-file PATH  JSON array of additional absolute folder paths.
  --output PATH        New encrypted backup filename (otherwise generated).
  --file PATH          Existing encrypted file to upload, restore or check.
  --target PATH        New directory for decrypted recovery data.
  --drive NAME         Name of the private rclone remote (default: monochrome-drive).
  --local-only         Create/restore locally without Google Drive.
  --dry-run            Explain actions without writes, login or prompts.

Manual backups use an age passphrase. Automatic backups use a private recovery key. Google OAuth tokens stay in a private
rclone config outside the project. Automatic backups run Monday and Thursday at 03:00 Europe/Chisinau when enabled.
Restore decrypts into a NEW directory; custom folders are never overwritten.
Setup offers to start recovered server apps only after explicit confirmation.
HELP
    exit
fi
if [[ ${SHELL_LIB_DRY_RUN:-false} != true ]]; then
    source "$MONO_HELPER_DIR/backup/logging.sh"
    backup::logging
fi
if [[ -n $(args::get host) ]]; then
    source "$MONO_HELPER_DIR/server/remote.sh"
    MONO_REMOTE_ENTRY=backup/backup.sh server::remote "$@"
    exit
fi
if [[ ${SHELL_LIB_DRY_RUN:-false} == true ]]; then
    log::info "DRY-RUN backup $BACKUP_ACTION: select apps/folders; authenticate if needed; use encrypted files only"
    exit
fi
proc::require jq age
[[ $BACKUP_ACTION == scheduled ]] || proc::require gum
umask 077
BACKUP_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/monochrome"
BACKUP_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/monochrome/backups"
BACKUP_ROOT=$(args::get root)
if [[ -z $BACKUP_ROOT ]]; then
    BACKUP_ROOT=/srv/monochrome
    [[ ! -d $HOME/tailhome && ! -d $HOME/vaultwarden ]] || BACKUP_ROOT=$HOME
fi
BACKUP_ROOT=$(path::absolute "$BACKUP_ROOT")
server::outside_git "$BACKUP_CONFIG"
server::outside_git "$BACKUP_STATE"
fs::mkdir "$BACKUP_CONFIG"
fs::mkdir "$BACKUP_STATE"
fs::chmod 700 "$BACKUP_CONFIG"
fs::chmod 700 "$BACKUP_STATE"
BACKUP_TEMP=$(exec::capture mktemp -d "$BACKUP_STATE/.work.XXXXXXXX")
trap 'result=$?; fs::remove_tree "$BACKUP_TEMP"; if ((result != 0)); then log::error "Backup operation failed. Details: $EXEC_LOG_FILE"; fi' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
source "$MONO_HELPER_DIR/backup/drive.sh"
source "$MONO_HELPER_DIR/backup/selection.sh"
source "$MONO_HELPER_DIR/backup/actions.sh"
source "$MONO_HELPER_DIR/backup/automatic.sh"
if [[ $BACKUP_ACTION == menu ]]; then
    while true; do
        state=OFF
        if systemctl is-enabled --quiet monochrome-backup.timer 2>/dev/null; then state=ON; fi
        choice=$(menu::select --prompt 'Monochrome backups' -- Backup Restore "Automatic backup: $state") || exit 0
        case "$choice" in
            Backup)
                BACKUP_ACTION=create
                break
                ;;
            Restore)
                BACKUP_ACTION=restore
                break
                ;;
            *) backup::automatic toggle ;;
        esac
    done
fi
lock::acquire "$BACKUP_STATE/operation.lock" || log::fatal 'Another backup operation is running'
case "$BACKUP_ACTION" in
    create) backup::create ;;
    automatic) backup::automatic enable ;;
    scheduled) backup::create ;;
    restore | setup) backup::restore ;;
    login) drive::login ;;
    upload)
        file=$(args::get file)
        [[ -n $file ]] || file=$(menu::input --prompt 'Encrypted backup path' --required)
        drive::upload "$file"
        ;;
    list)
        drive::ready
        drive::list
        ;;
    folder) backup::add_folder ;;
    check)
        file=$(args::get file)
        [[ -n $file ]] || file=$(menu::input --prompt 'Encrypted backup path' --required)
        identity=$(args::get identity)
        [[ -n $identity || ! -f $BACKUP_CONFIG/identity.txt ]] || identity="$BACKUP_CONFIG/identity.txt"
        backup::worker check --file "$file" --services none --identity "$identity"
        ;;
esac
