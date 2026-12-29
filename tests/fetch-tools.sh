#!/usr/bin/env bash
# Validate downloader and ZIP extraction with local fixtures, not upstream
# binaries. No actual network calls, sudo or game files.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$root/scripts/fetch-tools.sh"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export FIXTURE="$tmp/fixture"
printf 'verified download' >"$FIXTURE"
hash=$(sha256sum "$FIXTURE"); hash=${hash%% *}
mkdir "$tmp/bin"
cat >"$tmp/bin/curl" <<'MOCK'
#!/usr/bin/env bash
set -eu
while (($#)); do
    if [[ "$1" == --output ]]; then cp "$FIXTURE" "$2"; exit; fi
    shift
done
exit 1
MOCK
chmod +x "$tmp/bin/curl"
PATH="$tmp/bin:$PATH"
download_verified https://example.test/fixture "$hash" "$tmp/file"
check_hash "$tmp/file" "$hash"
download_verified https://example.test/fixture "$hash" "$tmp/file"
if download_verified https://example.test/fixture "$(printf '%064d' 0)" "$tmp/wrong"; then
    echo 'Checksum mismatch accepted' >&2; exit 1
fi
[[ ! -e "$tmp/wrong" ]]
python3 - "$tmp" <<'PY'
from pathlib import Path
import sys
import zipfile
base = Path(sys.argv[1])
with zipfile.ZipFile(base / "launcher.zip", "w") as z:
    for name in ("ed-up-launcher.sh", "ed-up-launcher.exe", "ed-up-launcher-linux.py"):
        z.writestr("bundle/" + name, "test")
with zipfile.ZipFile(base / "unsafe.zip", "w") as z:
    z.writestr("../escape", "bad")
PY
extract_edup "$tmp/launcher.zip" "$tmp/launcher"
[[ -x "$tmp/launcher/ed-up-launcher.sh" && -f "$tmp/launcher/ed-up-launcher.exe" ]]
extract_edup "$tmp/launcher.zip" "$tmp/launcher"
if extract_edup "$tmp/unsafe.zip" "$tmp/unsafe"; then
    echo 'Unsafe archive accepted' >&2; exit 1
fi
[[ ! -e "$tmp/unsafe" && ! -e "$tmp/escape" ]]
source "$root/scripts/profile-selection.sh"
profile_select "$root" upstream-xrizer
[[ "$(managed_edup_launcher "$root")" == "$root/build/driverkit-edup/tools/ed-up-launcher-linux-0.24.0/ed-up-launcher.sh" ]]
[[ "$PROFILE_ID" == upstream-xrizer ]]
echo 'Tool fetch/extraction mock checks passed.'
