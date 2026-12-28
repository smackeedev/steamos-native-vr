#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/deploy-base-root.sh"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/stage/lib"
touch "$tmp/stage/lib/libmonado.so.25.1.0"
ln -s libmonado.so.25.1.0 "$tmp/stage/lib/libmonado.so.25"
ln -s libmonado.so.25 "$tmp/stage/lib/libmonado.so"
verify_tree "$tmp/stage"
touch "$tmp/outside"
ln -s ../../outside "$tmp/stage/lib/escape"
if (verify_tree "$tmp/stage") >/dev/null 2>&1; then
    echo "Escaping symlink accepted!" >&2; exit 1
fi
rm "$tmp/stage/lib/escape"
ln -s /etc/passwd "$tmp/stage/lib/absolute"
if (verify_tree "$tmp/stage") >/dev/null 2>&1; then
    echo "Absolute symlink accepted!" >&2; exit 1
fi
rm "$tmp/stage/lib/absolute"
mkfifo "$tmp/stage/special"
if (verify_tree "$tmp/stage") >/dev/null 2>&1; then
    echo "Special file accepted!" >&2; exit 1
fi
if "$root/install.sh" --profile experimental --deploy >/dev/null 2>&1; then
    echo "Experimental deployment accepted!" >&2; exit 1
fi
echo "Deployment tree validation passed (no sudo)."
