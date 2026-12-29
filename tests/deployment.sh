#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/deploy-runtime-root.sh"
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
# Deployment chooses a runtime directory and bridge policy by exact profile.
deployment_profile_select upstream-xrizer
[[ "$runtime_name" == upstream-xrizer && "$include_xrizer" == 1 ]]
deployment_profile_select driverkit-edup
[[ "$runtime_name" == driverkit-edup && "$include_xrizer" == 0 ]]
if deployment_profile_select ../upstream-xrizer; then
    echo "Unexpected deployment profile accepted" >&2; exit 1
fi
mkdir -p "$tmp/fake-monado/bin" "$tmp/fake-monado/lib/systemd/user" \
    "$tmp/fake-xrizer/bin/linux64" "$tmp/upstream-target" "$tmp/driverkit-target"
touch "$tmp/fake-monado/bin/monado-service" "$tmp/fake-monado/lib/systemd/user/monado.service" \
    "$tmp/fake-monado/lib/systemd/user/monado.socket" "$tmp/fake-xrizer/bin/linux64/vrclient.so"
chmod 755 "$tmp/fake-monado/bin/monado-service"
copy_profile_artifacts "$tmp/fake-monado" "$tmp/fake-xrizer" "$tmp/upstream-target" 1
[[ -f "$tmp/upstream-target/xrizer/bin/linux64/vrclient.so" && -x "$tmp/upstream-target/bin/monado-service" ]]
copy_profile_artifacts "$tmp/fake-monado" "$tmp/nonexistent-xrizer" "$tmp/driverkit-target" 0
[[ -x "$tmp/driverkit-target/bin/monado-service" &&
    ! -e "$tmp/driverkit-target/xrizer" && ! -e "$tmp/driverkit-target/lib/systemd" ]]
[[ -f "$tmp/upstream-target/xrizer/bin/linux64/vrclient.so" && -f "$tmp/fake-monado/lib/systemd/user/monado.service" ]]
if (copy_profile_artifacts "$tmp/fake-monado" "$tmp/fake-xrizer" "$tmp/driverkit-target" 5) >/dev/null 2>&1; then
    echo "Invalid bridge selection accepted" >&2; exit 1
fi
echo "Deployment tree validation passed (no sudo)."
