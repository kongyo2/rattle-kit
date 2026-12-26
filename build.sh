#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$root/pins.env"
work=${1:-$root/work}
dist=${2:-$root/dist}
kit=$work/rattle-kit

step() { echo "== $(date -u +%T) $*" >&2; }

checked() { echo "$2  $1" | sha256sum --check --quiet -; }

from_upstream() {
    git init --quiet "$work/upstream" &&
        git -C "$work/upstream" fetch --quiet --depth 1 https://github.com/anthropics/rattle.git "$RATTLE_COMMIT" &&
        git -C "$work/upstream" archive "$RATTLE_COMMIT" | tar -xf - -C "$kit" &&
        mkdir -p "$kit/rattle/build" &&
        curl -fsSL -o "$kit/rattle/build/rattle" "$COMPILER_URL"
}

from_last_release() {
    curl -fsSL https://github.com/kongyo2/rattle-kit/releases/latest/download/rattle.tar.gz | tar -xzf - -C "$work" &&
        grep -qx "RATTLE_COMMIT=$RATTLE_COMMIT" "$kit/kit/pins.env"
}

pack() {
    local archive=$dist/$1.tar.gz
    shift
    tar -C "$work" --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -cf - "$@" | gzip -n >"$archive"
    if [ "$(stat -c %s "$archive")" -ge $((2 * 1024 ** 3)) ]; then
        echo "$archive is too large for a release" >&2
        exit 1
    fi
}

bazel() { "$kit/deps/bazel" --bazelrc="$work/bazelrc" --output_user_root="$work/bazel" "$@"; }

mkdir -p "$kit" "$dist"

step "source and compiler"
from_upstream || from_last_release
rm -rf "$work/upstream" "$kit/kit"
checked "$kit/rattle/build/rattle" "$COMPILER_SHA256"
chmod 755 "$kit/rattle/build/rattle"
mkdir "$kit/kit" "$kit/deps"
cp -r "$root/LICENSE" "$root/NOTICE" "$root/pins.env" "$root/third_party" "$kit/kit/"
pack rattle --exclude=rattle-kit/deps rattle-kit

step "dependencies"
curl -fsSL -o "$kit/deps/bazel" "$BAZEL_URL"
checked "$kit/deps/bazel" "$BAZEL_SHA256"
chmod 755 "$kit/deps/bazel"
cat >"$work/bazelrc" <<END
common --repository_cache=$kit/deps/repository_cache
common --repo_contents_cache=
common --symlink_prefix=/
common --curses=no
common --show_progress_rate_limit=30
END
cd "$kit/rattle"
bazel build --nobuild --keep_going //...
cp -r "$root/test" "$work/test"
(cd "$work/test" && bazel build --nobuild --override_module=rattle="$kit/rattle" //... && bazel clean --expunge)
pack deps rattle-kit/kit rattle-kit/deps

step "proofs of the logic and the standard library"
libraries=(library/*/BUILD.bazel)
libraries=("${libraries[@]%/BUILD.bazel}")
bazel build --define checked=record //bazel:checked_logic //bazel:checked_linux_logic "${libraries[@]/#///}"
bin=$(bazel info bazel-bin)
mkdir build/checked
find "$bin/bazel" "$bin/library" -path '*.record/*.tar' -exec cp --no-preserve=mode -t build/checked {} +
bazel clean --expunge
pack proofs rattle-kit/{LICENSE,NOTICE,kit} rattle-kit/rattle/{LICENSE,NOTICE,build/checked}

step "done"
ls -l "$dist" >&2
