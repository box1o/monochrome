#!/usr/bin/env bash

server::remote() (
    local host remote command stage templates
    local -a forwarded=() tunnel=()
    host=$(args::get host)
    [[ $host =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.@:-]*$ ]] || log::fatal 'Invalid SSH host'
    while (($#)); do
        case "$1" in
            --host) shift 2 ;;
            --host=*) shift ;;
            *)
                forwarded+=("$1")
                shift
                ;;
        esac
    done
    remote='.local/share/monochrome/runtime'
    if [[ ${SHELL_LIB_DRY_RUN:-false} == true ]]; then
        log::info "DRY-RUN deploy Bash runtime and server templates to $host:$remote"
        log::info "DRY-RUN run on $host: ${forwarded[*]}"
        return
    fi
    proc::require ssh tar
    templates=$(path::absolute "$MONO_HELPER_DIR/../configs/server")
    [[ -d $templates ]] || templates="$MONO_HELPER_DIR/server/templates"
    fs::require_dir 'server templates' "$templates"
    stage=$(exec::capture mktemp -d)
    trap 'fs::remove_tree "$stage"' EXIT
    fs::copy_tree "$MONO_LIB_DIR" "$stage/lib"
    fs::mkdir "$stage/scripts"
    fs::mkdir "$stage/configs"
    fs::copy_file "$MONO_HELPER_DIR/.init.sh" "$stage/scripts/.init.sh"
    fs::copy_file "${MONO_ENTRY_FILE:-$MONO_HELPER_DIR/monochrome}" "$stage/scripts/monochrome"
    fs::copy_tree "$MONO_HELPER_DIR/server" "$stage/scripts/server"
    fs::copy_tree "$MONO_HELPER_DIR/backup" "$stage/scripts/backup"
    fs::copy_tree "$templates" "$stage/configs/server"
    # Only allowlisted code enters this archive, never the checkout or service data.
    exec::query tar -C "$stage" -cf - lib scripts configs |
        exec::run ssh -- "$host" "umask 077; mkdir -p $remote && tar -xf - -C $remote && mkdir -p .local/bin && chmod u+x $remote/scripts/monochrome && ln -sfn ../share/monochrome/runtime/scripts/monochrome .local/bin/monochrome"
    if [[ ${MONO_REMOTE_ENTRY:-server/server.sh} == backup/backup.sh ]]; then tunnel=(-L 127.0.0.1:53682:127.0.0.1:53682 -o ExitOnForwardFailure=yes); fi
    printf -v command '%q ' bash "$remote/scripts/${MONO_REMOTE_ENTRY:-server/server.sh}" "${forwarded[@]}"
    exec::run ssh -tt "${tunnel[@]}" -- "$host" "$command"
)
