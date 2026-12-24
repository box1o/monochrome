#!/usr/bin/env bash
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/../.init.sh"
source "$MONO_HELPER_DIR/server/common.sh"

if [[ ${1:-} == setup ]]; then
    shift
    exec bash "$MONO_HELPER_DIR/backup/backup.sh" setup "$@"
fi

script::init
args::option --name host --default ""
args::option --name root --default /srv/monochrome
args::option --name services --default home,vault
args::option --name output --default ""
args::option --name file --default ""
args::option --name target --default ""
args::option --name domain --default ""
args::option --name folders-file --default ""
args::option --name recipient --default ""
args::option --name identity --default ""
args::flag --name apply
args::flag --name start
args::flag --name dependencies
script::parse "$@"

if args::has help; then
    cat <<'HELP'
Usage: monochrome server install|backup|restore|status|check [options]

  --host SSH-ALIAS       Run on a remote server, deploying only the runtime.
  --root PATH            Service directory (default: /srv/monochrome).
  --services home,vault  Select home, vault, or both (default: both).
  --dependencies        Install Docker, Compose, age, jq and curl (Arch/Debian).
  --domain HTTPS-URL    Public-facing vault URL; no trailing slash.
  --output PATH          New encrypted .tar.gz.age backup file (or enter it interactively).
  --folders-file PATH    JSON array of extra folder paths (normally supplied by the menu).
  --file PATH            Encrypted backup to restore or check.
  --target PATH          Empty directory for a restore preview; no services start.
  --apply                Replace selected services after typed confirmation.
  --start                Start services after applying a restore.
  --dry-run              Show intended actions without writes or password prompts.

Use --root with the parent directory of existing tailhome and vaultwarden folders.
A new install keeps Vaultwarden registration closed. Restore existing vault data
for recovery; new-account invitations must be configured separately.
Backup files must stay outside Git checkouts and service directories.
Copy the encrypted file off the server and keep its passphrase separately.
HELP
    exit 0
fi
script::require_count 1 1
SERVER_COMMAND=${SCRIPT_ARGS[0]}
case "$SERVER_COMMAND" in install | backup | restore | status | check) ;; *) log::fatal --code 2 'Unknown server command' ;; esac

SERVER_ROOT=$(args::get root)
[[ $SERVER_ROOT == /* && $SERVER_ROOT != / ]] || log::fatal 'Use an absolute service directory other than /'
SERVER_ROOT=$(path::absolute "$SERVER_ROOT")
server::select "$(args::get services)"
args::has start && ! args::has apply && log::fatal '--start requires --apply'
if args::has apply; then
    [[ $SERVER_COMMAND == restore ]] || log::fatal '--apply is only valid with restore'
fi
if args::has dependencies; then
    [[ $SERVER_COMMAND == install ]] || log::fatal '--dependencies is only valid with install'
fi

if [[ -n $(args::get host) ]]; then
    source "$MONO_HELPER_DIR/server/remote.sh"
    server::remote "$@"
    exit
fi

if [[ ${SHELL_LIB_DRY_RUN:-false} == true ]]; then
    log::info "DRY-RUN $SERVER_COMMAND: ${SERVER_SERVICES[*]} under $SERVER_ROOT"
    case "$SERVER_COMMAND" in
        install) log::info 'Prepare dependencies if requested, create missing Compose files, start services' ;;
        backup) log::info 'Stop running services; archive privately; restart; encrypt to a single file with age' ;;
        restore) log::info 'Decrypt and verify in an empty directory; apply only with --apply and confirmation' ;;
        check) log::info 'Decrypt and validate the backup file' ;;
        status) log::info 'Inspect container state and health endpoints' ;;
    esac
    exit
fi

if ((EUID != 0)); then
    exec::run sudo -- env MONO_LIB_DIR="$MONO_LIB_DIR" MONO_HELPER_DIR="$MONO_HELPER_DIR" \
        EXEC_LOG_FILE="${EXEC_LOG_FILE:-}" bash "$MONO_HELPER_DIR/server/server.sh" "$@"
    exit
fi
umask 077
server::outside_git "$SERVER_ROOT"
proc::require flock realpath tar
# Shared lock avoids overlapping commands across different service selections.
lock::acquire /run/lock/monochrome-server.lock || log::fatal "Another server operation is running; try again after it finishes"
trap server::cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

case "$SERVER_COMMAND" in
    install)
        source "$MONO_HELPER_DIR/server/install.sh"
        server::install
        ;;
    status) server::status ;;
    *)
        source "$MONO_HELPER_DIR/server/archive.sh"
        case "$SERVER_COMMAND" in
            backup)
                source "$MONO_HELPER_DIR/server/backup.sh"
                server::backup
                ;;
            restore)
                source "$MONO_HELPER_DIR/server/restore.sh"
                server::restore
                ;;
            check) server::verify ;;
        esac
        ;;
esac
