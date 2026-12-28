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
# Regression: cp without mode preservation produces 0644 even for an
# executable source. The copy helper must explicitly restore execute bits,
# but must not copy special bits, group/other writes or file capabilities.
mkdir -p "$tmp/copy-source/bin" "$tmp/copy-dest"
touch "$tmp/copy-source/bin/service" "$tmp/copy-source/data"
chmod 4755 "$tmp/copy-source/bin/service"
chmod 0644 "$tmp/copy-source/data"
copy_runtime_tree "$tmp/copy-source" "$tmp/copy-dest"
[[ "$(stat -c %a "$tmp/copy-dest/bin/service")" == 755 ]] ||
    { echo "Copied service lost executable permission" >&2; exit 1; }
[[ "$(stat -c %a "$tmp/copy-dest/data")" == 644 ]] ||
    { echo "Copied data got unexpected permission" >&2; exit 1; }
if "$root/install.sh" --profile driverkit-edup --deploy >/dev/null 2>&1; then
    echo "Planned DriverKit deployment accepted!" >&2; exit 1
fi
echo "Deployment tree validation passed (no sudo)."
