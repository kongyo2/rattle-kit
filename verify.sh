#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
dist=$(realpath "${1:-$root/dist}")
work=$(mktemp -d)
kit=$work/rattle-kit

bazel() { "$kit/deps/bazel" --output_user_root="$work/bazel" "$@"; }

build() {
    bazel build --curses=no --show_progress_rate_limit=30 --repository_cache="$kit/deps/repository_cache" \
        --override_module=rattle="$kit/rattle" //:program
}

finish() {
    if [ -x "$kit/deps/bazel" ]; then
        bazel shutdown || true
    fi
    chmod -R u+w "$work"
    rm -rf "$work"
}
trap finish EXIT

if curl -s -m 10 -o /dev/null https://github.com; then
    echo "run this without a network" >&2
    exit 1
fi

for name in rattle deps proofs; do
    tar -xzf "$dist/$name.tar.gz" -C "$work"
done
cp -r "$root/test" "$work/test"
cd "$work/test"

build
[ "$(bazel-bin/program)" = "4000000005 42" ]

sed -i 's|low + (high - low) / 2|(low + high) / 2|' src/main.rt
if build 2>&1 | tee "$work/wrong.log"; then
    echo "a program that can overflow was accepted" >&2
    exit 1
fi
grep -q "goal overflow" "$work/wrong.log"

cd "$kit/rattle"
bazel build --nobuild --curses=no --symlink_prefix=/ --repository_cache="$kit/deps/repository_cache" //library/... //examples/...
echo "The archives work without a network, and a wrong program is rejected."
