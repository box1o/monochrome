#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=/dev/null
source "${BASH_SOURCE[0]%/*}/../.init.sh" || exit $?

script::init
args::option --name prefix --default "$HOME/.local/lib/mono-quickshell"
args::option --name cache --default "$HOME/.cache/mono/quickshell"
args::option --name jobs --default 2
script::parse "$@"
if args::has help; then
    script::usage '[--prefix DIRECTORY] [--cache DIRECTORY] [--jobs COUNT]'
    exit 0
fi
script::require_count 0 0
proc::require git cmake ninja c++ pkg-config

prefix=$(path::absolute "$(args::get prefix)")
cache=$(path::absolute "$(args::get cache)")
jobs=$(args::get jobs)
validate::positive_integer jobs "$jobs"
patch_file=$(path::absolute "${BASH_SOURCE[0]%/*}/quickshell.patch")
fs::require_file patch "$patch_file"
revision="4f508be500dea6e5732cc3d50382a0048b17e7b1-web1-$(exec::query pkg-config --modversion Qt6Core)"
if fs::is_executable "$prefix/bin/quickshell" && fs::is_file "$prefix/revision" && \
    [[ $(fs::read "$prefix/revision") == "$revision" ]]; then
    fs::symlink "$prefix/bin/quickshell" "$HOME/.local/bin/qs"
    log::info 'QuickShell WebEngine fix is already installed'
    exit 0
fi
build_revision=$revision
fs::mkdir "$cache"

# Each checkout is pinned; dependency headers stay outside the system installation.
repositories=(
    'quickshell-mirror/quickshell v0.3.2 4f508be500dea6e5732cc3d50382a0048b17e7b1'
    'CLIUtils/CLI11 v2.5.0 4160d259d961cd393fd8d67590a8c7d210207348'
    'KhronosGroup/Vulkan-Headers vulkan-sdk-1.4.328.1 19725e4d48082fe78e26622b15d3080ccd54112b'
)
for entry in "${repositories[@]}"; do
    read -r repository tag revision <<<"$entry"
    directory="$cache/${repository##*/}"
    if ! fs::is_dir "$directory/.git"; then
        exec::run -- git clone --depth 1 --branch "$tag" "https://github.com/$repository.git" "$directory"
    fi
    if [[ ${SHELL_LIB_DRY_RUN:-false} != true ]]; then
        [[ $(exec::query git -C "$directory" rev-parse HEAD) == "$revision" ]] || {
            log::error "Unexpected source revision: $directory"
            exit 1
        }
    fi
done

source_dir="$cache/quickshell"
if [[ ${SHELL_LIB_DRY_RUN:-false} == true ]]; then
    exec::run -- git -C "$source_dir" apply "$patch_file"
elif [[ $(fs::read "$source_dir/src/launch/launch.cpp") == *"auto qArgC = 0;"* ]]; then
    exec::run -- git -C "$source_dir" apply "$patch_file"
else
    exec::query git -C "$source_dir" apply --reverse --check "$patch_file"
fi

for dependency in CLI11 Vulkan-Headers; do
    exec::run -- cmake -S "$cache/$dependency" -B "$cache/$dependency/build" \
        -DCMAKE_INSTALL_PREFIX="$cache/deps" -DCLI11_BUILD_TESTS=OFF -DCLI11_BUILD_EXAMPLES=OFF
    exec::run -- cmake --install "$cache/$dependency/build"
done

exec::run -- cmake -S "$source_dir" -B "$cache/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DCMAKE_PREFIX_PATH="$cache/deps" -DINSTALL_QMLDIR="$prefix/qml" \
    -DCRASH_HANDLER=ON -DBUILD_TESTING=OFF
exec::run -- cmake --build "$cache/build" --parallel "$jobs"
exec::run -- cmake --install "$cache/build"
printf '%s\n' "$build_revision" | fs::atomic_write "$prefix/revision"
fs::symlink "$prefix/bin/quickshell" "$HOME/.local/bin/qs"
log::info 'Installed QuickShell with the Qt WebEngine startup fix'
