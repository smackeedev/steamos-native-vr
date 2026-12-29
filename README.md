# SteamOS Native VR

A work-in-progress project to build and run Monado directly on SteamOS, initially targeting PSVR2 and Elite Dangerous on an AMD-powered Steam Machine.

The goal is a reproducible, maintainable VR setup that does not require SteamVR, Envision or Distrobox to be running during gameplay. Compilation takes place in an isolated SteamOS-compatible build root; the resulting runtime uses the host's graphics stack.

## Status

The manual base installation and an independently built, standalone base runtime have both launched Elite Dangerous in VR on one Steam Machine running SteamOS 3.9.8 (BUILD_ID 20261208.2). Pinned source fetching, isolated build-root preparation, Monado and xrizer compilation, staging, and the first hardware launch succeeded. The initial standalone deployment required a manual executable-permission repair. A subsequent deployment with the corrected installer passed host linkage, executable permissions, file capability verification, and an in-game hardware smoke test without manual repairs. A known-good copy of the first runtime was retained for rollback.

| Component | `upstream-xrizer` (verified) | `driverkit-edup` (development) |
| --- | --- | --- |
| Runtime | Native upstream Monado | Native DriverKit-based Monado |
| Elite bridge | xrizer (OpenVR → OpenXR) | ED-UP native OpenXR |
| PSVR2 passthrough | Not configured | WayVR + DriverKit camera; verified in Elite gameplay |
| Headset audio | DisplayPort playback, automatic detection and exit restoration verified | Headset playback verified; same optional audio helper |
| Installation | Standalone deployment and hardware launch verified on the reference Steam Machine | Native runtime, integrated launcher and in-game passthrough verified on reference Steam Machine |

`upstream-xrizer` runtime path:

```text
Elite Dangerous (Proton/DXVK)
          ↓ OpenVR
        xrizer
          ↓ OpenXR
Native Monado + PSVR2 driver
          ↓
        PSVR2
```

ED-UP is not needed in `upstream-xrizer`. The `driverkit-edup` profile uses
ED-UP's native OpenXR path (no xrizer); DriverKit's lightweight Proton VR
shim is needed for Proton's OpenXR integration. Camera passthrough was
verified with both an OpenXR sample and Elite gameplay using WayVR.

## Quick start

Use SteamOS Desktop Mode, a normal user with sudo access, an installed
Steam copy of Elite Dangerous: Odyssey with an initialized Proton prefix,
and a connected PSVR2. The reference machine is SteamOS 3.9.8, build
20261208.2. Installations and builds use the home volume, not the small
SteamOS system or /var partitions. No SteamVR, Envision, Distrobox,
passwordless sudo rules, or host compiler installation are required.
Run these commands from a freshly cloned repository.

### upstream-xrizer (recommended baseline)

```bash
./install.sh --profile upstream-xrizer --fetch
./install.sh --profile upstream-xrizer --prepare
./install.sh --profile upstream-xrizer --build-monado
./install.sh --profile upstream-xrizer --build-xrizer
./install.sh --profile upstream-xrizer --deploy
```

The entire sequence passed a clean-checkout, fresh-build-root,
fresh-deployment and in-game test on the reference Steam Machine.
The existing OS and ordinary Steam game/prefix were retained.

### driverkit-edup (development, optional passthrough)

```bash
./install.sh --profile driverkit-edup --fetch
./install.sh --profile driverkit-edup --prepare
./install.sh --profile driverkit-edup --build-monado
./install.sh --profile driverkit-edup --deploy
./install.sh --profile driverkit-edup --fetch-tools
```

On the first ED-UP install, with Elite closed and stock game DLLs, request
the official launcher to download the current signed stable patch, then
install its VR scope without starting the game:

```bash
./scripts/launch-elite.sh --profile driverkit-edup --switch-edup --fetch-edup-payload --prepare-only
```

The tool-fetch and first-run payload workflow is implemented and
mock-tested; a fresh hardware test is pending. ED-UP itself must support
the installed Elite game version.

### Configure and launch (both profiles)

Set Elite's Steam Launch Options to the output of this command once per
repository checkout, replacing previous options:

```bash
./scripts/launch-elite.sh --print-steam-options
```

Exit other VR services, turn on the PSVR2, and run one profile:

```bash
./scripts/launch-elite.sh --profile upstream-xrizer --headset-audio auto
# Or, after exiting the first profile:
./scripts/launch-elite.sh --profile driverkit-edup --passthrough
```

When switching a shared game installation between the profiles, add
`--switch-edup` to authorize ED-UP's own installer to remove or install
its VR files (settings retained). Normal launches do not update the
patch or change its installed scope without explicit authorization.

## Profile names and isolation

Profile IDs describe components, not stability. Each profile has its own
configuration, workspace, runtime and log namespace. Additional combinations
can be added without changing the names or files of already tested profiles.

| Profile | Build workspace (in this repository) | Build root parent (under /home/steamos-native-vr) | Runtime directory (under /home/steamos-native-vr/runtime) |
| --- | --- | --- | --- |
| `upstream-xrizer` | `build/base` | `build-roots` | `base` |
| `driverkit-edup` | `build/driverkit-edup` | `build-roots/driverkit-edup` | `driverkit-edup` (development) |

**Compatibility:** the existing `base` profile name remains an alias for
`upstream-xrizer`, and `experimental` is an alias for `driverkit-edup`.
The old physical `base` path, build root and existing log location remain
unchanged for upstream-xrizer because the tested binaries and staged
artifacts contain absolute paths. Do not rename those directories.
A future path migration requires a fresh compatible build, not a rename.
The default installer and launcher still select upstream-xrizer. Both profiles
use the same per-game Steam wrapper, which must be configured once (see below).
The existing runtime and known-good copy are untouched.

Both profiles share Elite's game files. The launcher verifies the ED-UP
installation state and only runs ED-UP's own installer to switch it when
explicitly authorized. There is no second 56 GB game installation.

## Inspect the plans

```bash
./install.sh --list-profiles
./install.sh --profile upstream-xrizer --dry-run
./install.sh --profile driverkit-edup --dry-run
```

No privileges or host modifications are used by these commands.

## Prepare a driverkit-edup development environment

The DriverKit profile pins [PSVR2-DriverKit v0.6](https://github.com/mkooner/PSVR2-DriverKit/releases/tag/v0.6)
to commit `8052f3ee74dfd5c44450e1ea7c8f036fe59c97a3`.
The repository includes its Monado source in `monado/`. It is not the same
source tree as the verified upstream-xrizer profile.

```bash
./install.sh --profile driverkit-edup --fetch
./install.sh --profile driverkit-edup --prepare
```

Fetching uses a pinned release tag and checks the exact commit before
accepting the checkout at `build/driverkit-edup/sources/driverkit`.
Preparation creates a separate root at
`/home/steamos-native-vr/build-roots/driverkit-edup/<SteamOS BUILD_ID>/rootfs`,
using signed Valve packages, the existing ABI checks and a dedicated package
cache. Its dependency list follows the pinned release's
[Arch Linux requirements](https://github.com/mkooner/PSVR2-DriverKit/blob/8052f3ee74dfd5c44450e1ea7c8f036fe59c97a3/install-deps.sh)
for Monado, without requesting the Rust launcher or optional hand-tracking
and recoloring stacks. Keep Ceres and the constellation-tracking dependencies
for PS Sense support. Preparation completed on the reference machine.

After fetch and preparation, compile and stage the DriverKit fork:

```bash
./install.sh --profile driverkit-edup --build-monado --jobs 6
```

As with upstream-xrizer, mounting requires sudo; CMake, Ninja and staging
run as the invoking user within the profile's own build root. The build uses
the bundled `monado/` source and the pinned release's
[build configuration](https://github.com/mkooner/PSVR2-DriverKit/blob/8052f3ee74dfd5c44450e1ea7c8f036fe59c97a3/build-driver.sh)
without optional hand tracking or camera recoloring. It keeps PSVR2 and PS
Sense, full Ceres/constellation tracking, Vulkan, Wayland direct mode and
OpenXR overlays. It uses Release mode and a standalone OpenXR-only runtime
rather than DriverKit's full SteamVR and GUI bundle. SLAM, OpenCV and ONNX
Runtime are deliberately disabled as in DriverKit's no-hand-tracking build.

Staging lands in `build/driverkit-edup/by-os/<SteamOS BUILD_ID>/monado/stage/`,
with the final path `/home/steamos-native-vr/runtime/driverkit-edup` nested
inside. The build log is saved alongside the stage as `build.log`. The
installer verifies the required CMake switches, executable and runtime
manifest; no host runtime is deployed or selected. The first reference build reached the
Monado service's final link, which exposed a static-library ordering bug
(`undefined reference to u_sink_queue_create`). The pinned DriverKit
[source already documents this exact issue](https://github.com/mkooner/PSVR2-DriverKit/blob/8052f3ee74dfd5c44450e1ea7c8f036fe59c97a3/monado/src/xrt/auxiliary/tracking/CMakeLists.txt)
and its GNU-toolchain Windows workaround. The standalone Linux build needs
the same linker option (`-Wl,-u,u_sink_queue_create`), scoped only to
DriverKit executables. The source remains pristine; no dependencies or
features are added, and the upstream-xrizer flags remain unchanged. A
failed build can be retried with the same build command; Ninja will reuse
completed objects and the prior pending stage is retained for diagnosis.
A subsequent build with this fix successfully staged the DriverKit runtime on
the reference machine.

Deploy only the DriverKit native runtime:

```bash
./install.sh --profile driverkit-edup --deploy
```

This is a separate privileged operation. It uses the DriverKit-specific
build root, installs to `/home/steamos-native-vr/runtime/driverkit-edup`,
checks the root-owned directory, RPATH, manifest, host dependencies and
executable mode, and sets `cap_sys_nice=ep` only on the protected DriverKit
service. It includes the reference Ceres/SuiteSparse supplemental libraries
from that profile's matching build root and validates host linkage.
It does not copy xrizer, install or enable systemd units, change the default
OpenXR runtime, or install ED-UP. The unit files unexpectedly produced by
the fork's staging command are excluded. As with upstream-xrizer, deployment
refuses an existing target and retains a failed candidate for diagnosis.
DriverKit deployment, OpenXR cubes and manual Elite launch were validated on the reference machine. The integrated launcher and in-game passthrough have also been tested. DriverKit rollback remains outstanding; switching the shared game in both directions has passed a hardware test.

Do not run DriverKit's full upstream installation scripts on the host:
we are preparing our isolated native runtime, not installing its SteamVR
integration or GUI. These stages do not modify Elite, the active OpenXR
runtime, the existing upstream-xrizer installation or its rollback copy.
### Launch DriverKit + ED-UP

After deployment, follow the quick-start instructions for fetching
the [official ED-UP launcher](https://github.com/characterecho-sean/ed-unofficial-patch/releases)
and WayVR. The reference manual test used ED-UP v0.25.2 with Linux
launcher 0.24.0. The latter is pinned and SHA-256 verified by
`--fetch-tools`. The official launcher's explicit `--update` command
downloads and verifies the signed stable patch into its Proton-prefix
cache; it does not install game DLLs by itself. Normal profile launches
do not request updates. Do not install xrizer into this profile.

The launcher uses the Proton shim built as part of the pinned DriverKit build:
`build/driverkit-edup/by-os/<SteamOS BUILD_ID>/monado/compile/proton-vr-setup/bin/linux64/vrclient.so`.
Keep that build directory, or use `--proton-shim-dir` to specify an existing
compatible shim directory. No rebuild or deployment is required if the runtime
and shim are already installed/built.

If the game has ED-UP VR installed:

```bash
./scripts/launch-elite.sh --profile driverkit-edup
```

The default is 89.91 Hz, 130% Monado scale, compute compositor and info-level
logs. ED-UP's own resolution override can supersede the recommended size.
On the reference machine, 2000-pixel eye width was roughly 30 FPS in a
hangar; 2600 was roughly 22.5 FPS with AA off. Native stereo on-foot works,
but was slow. This is a development profile, not the recommended performance
baseline. The launcher does not change your ED-UP settings, turn AA on/off,
or request upgrades. Use ED-UP's official tools to update it when desired.

### Optional PSVR2 passthrough

DriverKit's [passthrough documentation](https://github.com/mkooner/PSVR2-DriverKit/blob/8052f3ee74dfd5c44450e1ea7c8f036fe59c97a3/docs/psvr2-passthrough.md)
requires an overlay client such as WayVR for the Linux headset function button.
`--fetch-tools` downloads the desktop x86_64 AppImage from the
[WayVR v26.12.0 release](https://github.com/wayvr-org/wayvr/releases/tag/v26.12.0)
and verifies it at:

`build/driverkit-edup/tools/WayVR-v26.12.0-x86_64.AppImage`

The reference release SHA-256 is
`e169d81cca498b7c6e3561e8466dbb6879529a323f99376629326e30f7cc98a8`.
The helper verifies this digest before making it executable.
Alternatively specify the existing executable using `--wayvr-appimage PATH`.

```bash
./scripts/launch-elite.sh --profile driverkit-edup --passthrough
```

The flag sets `PSVR2_PASSTHROUGH=1` before launching Monado, then launches
WayVR with the profile's OpenXR manifest, `--openxr --headless --no-autostart`
and a separate config directory. Headless mode avoids desktop capture and
its screen-sharing permission dialog. The launcher creates a profile-local
`wayvr/conf.d/99-native-vr.yaml` with `tutorial_graduated: true` if absent,
so the first-run tutorial is skipped without showing WayVR's working set
of overlays. Existing configuration is preserved. Press the headset function
button while wearing it to toggle passthrough; this was verified during
Elite gameplay on the reference machine.
Without the flag, passthrough is off and WayVR is not started. Both services
started by the launcher are stopped on exit. No system-wide WayVR
installation or SteamVR is required.

## Prepare an upstream-xrizer installation

From your normal desktop user:

```bash
./install.sh --profile upstream-xrizer --fetch
./install.sh --profile upstream-xrizer --prepare
```

The first command clones the exact pinned Monado and xrizer revisions into
`build/base/sources/` in this repository. It does not need sudo, and refuses
to overwrite a checkout with local changes or a different revision.

The second requests sudo to create an isolated, root-owned build root at
`/home/steamos-native-vr/build-roots/<SteamOS BUILD_ID>/rootfs`.
It downloads signed packages from Valve's repositories for the installed
SteamOS version, using a separate keyring and package database. It checks
the installed glibc and gcc-libs versions against the host before marking
the build root ready. All package installation and upgrades take place
in the new root, not on the host. The build root uses the home volume because SteamOS may allocate only a few hundred MiB to /var. The preparation script checks for at least 10 GiB of free space before a fresh bootstrap. The new directory is root-owned and must not be under a user-writable parent.
A failed or mismatched build root is retained for inspection rather than
deleted or silently reused. The existing `/var/lib/monado-native` runtime
is not changed.

After the fetch and preparation stages succeed:

```bash
./install.sh --profile upstream-xrizer --build-monado --jobs 6
```

This uses sudo only for mounting the prepared root and workspace. CMake
configuration, compilation and staging run with the invoking user's numeric
UID/GID inside that root. The result is staged in
`build/base/by-os/<SteamOS BUILD_ID>/monado/stage/` with the intended
runtime path nested beneath it. The build log is saved alongside it.
No runtime is deployed, and no scheduler capabilities are granted.
A failed build and a previously completed stage are preserved rather than
silently overwritten. Do not use this stage to build untrusted source code:
a chroot is an environment for compatibility, not a security sandbox.

Next, build the pinned xrizer revision independently:

```bash
./install.sh --profile upstream-xrizer --build-xrizer --jobs 6
```

This adds the Valve-repository Rust and Clang packages only to the existing
isolated build root, using its already-synchronized package databases.
Cargo runs as the normal user, honoring the checked-in lockfile both for
xbuild and for the actual xrizer compilation. The build enables
`static-openxr` as in [upstream CI](https://github.com/Supreeeme/xrizer/blob/d01051e67d75a6a302ef4dbb12c15477c330fa60/.github/workflows/ci.yml).
That is a deliberate build choice; the precise feature set used for the
original Envision-built xrizer was not recorded.

The install-ready bridge directory is staged under
`build/base/by-os/<SteamOS BUILD_ID>/xrizer/stage/`.
It contains the actual Linux vrclient library rather than a symlink pointing
into the build root, a version file, and the generated runtime manifest.
The manifest is not installed globally.

Once both build stages succeed, deploy the protected upstream-xrizer runtime:

```bash
./install.sh --profile upstream-xrizer --deploy
```

This installs into `/home/steamos-native-vr/runtime/base`, including the
staged xrizer bridge at `runtime/base/xrizer` and the supplemental libraries
identified in the manual reference build. The privileged deployment refuses
an existing target, unsafe directory ownership, escaping symlinks and
missing dependencies. It validates the service's RPATH, manifest and
host linkage before granting `cap_sys_nice=ep` to the protected executable.
A failed candidate is retained for diagnosis without intentionally retaining
the file capability. No default SteamOS runtime or host packages are changed.

After deployment, configure the profile-aware wrapper once for Elite Dangerous:

```bash
./scripts/launch-elite.sh --print-steam-options
```

Save your previous launch options before replacing the entire Steam launch
options line with the printed line. It is the same for both profiles.
The launcher writes a temporary per-session record; the wrapper uses it to
set the runtime manifest, bridge, and Proton environment only for Elite.
The DriverKit profile additionally sets `DXVK_NO_VR=1`, so DXVK does not
attempt its extra OpenVR provider. Using Steam directly with the wrapper,
without first starting a profile, fails closed; restore your previous Steam
launch options for ordinary flat launches.

Turn on the PSVR2 and exit any other Elite, SteamVR or Monado process.
Launch the verified upstream profile:

```bash
./scripts/launch-elite.sh --profile upstream-xrizer
```

### Switching the shared Elite game between profiles

Normally the launcher only verifies the current game files. Use
`--switch-edup` to authorize switching using the launcher fetched by
`--fetch-tools`. Supply `--edup-launcher PATH` (or export
`EDUP_LAUNCHER`) to authorize switching with another launcher instead.

```bash
./scripts/launch-elite.sh --profile upstream-xrizer --switch-edup
./scripts/launch-elite.sh --profile driverkit-edup --switch-edup --passthrough
```

To explicitly adopt a newer signed stable ED-UP payload, first switch
to the stock game, then run the DriverKit first-install command with
`--fetch-edup-payload` again. A fresh game must have been run once
normally through Steam to initialize the Proton prefix before ED-UP's
official launcher can operate.

Run these commands sequentially, not concurrently. The launcher invokes
ED-UP's dry run, then its ordinary install or uninstall operation only if
needed. It verifies installation scope, the expected files and that the
original OpenVR DLL survives the transition byte-for-byte. It does not
purge or modify your ED-UP configuration or duplicate the game. ED-UP VR
remains installed after exiting DriverKit; switching back to upstream-xrizer
uninstalls it using the installer. An unexpected/partial install or a flat
or both scope is refused, leaving the files for inspection. Steam must not
be updating Elite during a switch. Use `--game-dir PATH` for another Steam
library. Add `--prepare-only` to switch or check game state without starting
Monado and Elite. Only provide a trusted official ED-UP launcher.

**Reference hardware test (2026-12-29):** the complete round trip
`driverkit-edup → upstream-xrizer → driverkit-edup` succeeded on SteamOS
3.9.8 (build 20261208.2), using ED-UP v0.25.2 and its Linux launcher 0.24.0.
Both transitions verified the original OpenVR DLL checksum, and ED-UP
retained its settings (including the 2600-pixel resolution override).
Elite launched successfully after both transitions; headset audio worked
in both profiles. DriverKit passthrough worked in gameplay after the
reinstall without WayVR setup or desktop overlays. No second game
installation, manual Steam option change, or Monado rebuild was necessary.

The checksum is calculated from the DLL being preserved immediately
before each transition, not a fixed version-specific checksum. It verifies
a reversible file operation, not the authenticity or currency of the
backup relative to a future Steam game update. Close the game and avoid
switching while Steam is updating it; review the installer state after
game updates.

The corrected installer has passed deployment and an in-game hardware smoke test on the reference Steam Machine. Keep a known-good runtime available for rollback until upgrade and rollback procedures have been validated.

### Standalone deployment policy

The existing root-owned upstream-xrizer path is
`/home/steamos-native-vr/runtime/base`. The separate DriverKit deployment path is
`/home/steamos-native-vr/runtime/driverkit-edup`.
The final deployment must verify the filesystem honors file capabilities
and that the prefix and all library search paths are root-owned and protected
from unprivileged writes. Refuse deployment if these requirements are not met.
Do not write into SteamOS system package locations, globally switch OpenXR
runtimes, modify the host package database, or disable read-only protection.
Any required host integration (including device permissions) must be
explicitly documented and separately approved. The old manual installation
is independent of this project and is not automatically removed.
Do not run the entire installer as root. The driverkit-edup
installer supports `--dry-run`, `--fetch`, `--fetch-tools`, `--prepare`, `--build-monado` and `--deploy`. Its game launcher is separate.

## Test the launcher with an existing native installation

The original manual reference runtime at `/var/lib/monado-native` is independent of the deployed upstream-xrizer runtime at `/home/steamos-native-vr/runtime/base`.

Set up the same Steam wrapper above. To launch using the original manual
installation and an explicitly selected xrizer build instead of the project's
default deployment:

```bash
./scripts/launch-elite.sh --profile upstream-xrizer \
  --prefix /var/lib/monado-native \
  --xrizer-dir /absolute/path/to/xrizer/target/release
```

If the compositor initializes with REALTIME Vulkan queue priority, the launcher starts Elite. It stops its own Monado instance after the game exits or on interruption. Logs are written to `${XDG_STATE_HOME:-$HOME/.local/state}/steamos-native-vr/monado.log`. The launcher does not modify the installed runtime, change Steam launch options automatically, or change sudo configuration.

The reference profile requests display mode index 2 (89.91 Hz on this particular system) and render scale 130%. Other hardware may require a different mode. Use `--mode INDEX` and `--render-scale PERCENT` to override these settings. If you already use a different working mode or render scale, pass that value explicitly.

## PSVR2 earbud audio

On the reference Steam Machine, the PSVR2 USB audio device provides microphone
capture only. The earbud playback connection is exposed by the GPU's
DisplayPort audio device. Inspect connected audio displays with:

```bash
grep -H -E 'monitor_present|eld_valid|monitor_name|connection_type' /proc/asound/card*/eld*
pactl list cards | grep -E 'Name:|Active Profile:|output:hdmi-stereo'
```

The reference machine reports `PS VR2` on the fourth GPU audio profile
(`output:hdmi-stereo-extra3`). Manually selecting this profile while Elite
was running produced working earbud audio. Card names and profile numbering
can differ on other machines; identify the headset before selecting it.
Remove the earbuds before initially switching and verify a low, comfortable
volume in your desktop audio settings.

The optional launcher discovers the headset by its available HDMI/DisplayPort
port's exact display product name (`PS VR2`) and associated stereo profile,
after Monado initializes:

```bash
./scripts/launch-elite.sh --profile upstream-xrizer --headset-audio auto
```

It waits briefly for the port to appear and refuses to guess if no unique
matching stereo profile is available. On the reference machine, the card
and profile can also be supplied explicitly:

```bash
./scripts/launch-elite.sh --profile upstream-xrizer --headset-audio \
  alsa_card.pci-0000_03_00.1 output:hdmi-stereo-extra3
```

The launcher switches the discovered or explicitly requested GPU audio card profile and
default sink after Monado initializes, before starting Elite. It saves the
prior profile and default sink and attempts to restore both on normal exit,
startup failure, or a handled interrupt. This can temporarily affect other
applications using the same audio card; the default launcher remains
unchanged without this flag. No sudo, extra packages, or system
configuration files are required. The convenience wrapper and automatic discovery have passed mock tests,
including missing and ambiguous headset outputs. Automatic headset playback
and restoration to TV audio were also confirmed on the reference hardware
by launching Elite and playing a browser video after it exited.
A hard kill or power loss may prevent restoration. To manually restore the
TV profile on the reference machine:

```bash
pactl set-card-profile alsa_card.pci-0000_03_00.1 output:hdmi-stereo
```

Run `bash tests/audio.sh` to test session audio logic without accessing
an actual sound device.

## Same-build runtime rollback

For upstream-xrizer, the default launcher and Steam launch options point at
`/home/steamos-native-vr/runtime/base`. A previous installation may be
retained at `/home/steamos-native-vr/runtime/base.known-good` after moving
the old protected runtime aside and deploying a replacement. Do not launch
the backup directly; its service RPATH targets the active prefix.

With Elite, Monado, and SteamVR stopped, run:

```bash
./install.sh --profile upstream-xrizer --rollback
```

The command requests sudo, checks protected ownership, file capabilities,
SteamOS build ID, recorded glibc and gcc-libs versions, and runtime structure
for both directories. It uses GNU `mv --exchange --no-copy` to atomically
exchange the directories, then checks the activated runtime's host linkage.
If post-exchange validation fails, it attempts to exchange them back.
Running the command again exchanges them back; neither copy is deleted.
The hardware launch still needs a smoke test after each exchange.

The manual atomic exchange and launch were verified on the reference Steam
Machine. The installer wrapper passed mocked transaction tests and hardware testing
on the reference Steam Machine, including exchanging both directions. Use `bash tests/rollback.sh` for the non-root checks.

This is a same-SteamOS-build recovery mechanism, not an OS downgrade or
an automated upgrade system. When SteamOS updates, prepare a new compatible
build root and rebuild the runtime; older builds might not be ABI-compatible.
The existing `--deploy` still refuses to overwrite an active installation.

## Known issues under investigation

- During the first standalone gameplay test, returning to the ship after walking on foot in Odyssey caused severe VR lag. The cause has not been established. [xrizer issue #389](https://github.com/Supreeeme/xrizer/issues/389) describes a potentially related OpenXR session-state problem on ship/on-foot transitions (different reported symptoms); this is not a confirmed diagnosis.

### DriverKit / ED-UP reference observations

These are in-game overlay snapshots in a hangar, not controlled benchmarks.
The active rendering paths and eye-resolution settings differ. They
describe the tested profiles as configured, not a universal speed ratio.

| Observation | upstream-xrizer | driverkit-edup |
| --- | --- | --- |
| Hangar snapshot | 42.2 FPS, GPU 100% | 22.4 FPS, GPU 72% |
| Stationary positional tracking | No shifting observed in this test | Slight shifting observed, also seen in OpenXR cubes |
| Headset playback | Working | Working |
| Passthrough in gameplay | Not configured | Working |
| On-foot stereoscopic 3D | No (flat projection) | Working, performance limited |

The positional shift recurring with DriverKit and being visible outside
Elite suggests a DriverKit-runtime/tracking-path issue, but does not
establish a specific driver defect. The low application frame rate with
ED-UP despite GPU headroom is also unresolved. A separate future
`driverkit-xrizer` combination could help isolate which changes affect
tracking and performance while testing passthrough. It is not currently
implemented. Keep the two working profiles unchanged during future
experiments.

## Roadmap

- [x] Preserve known-good revisions and configuration.
- [x] Smoke-test the repository launcher on physical hardware.
- [x] Implement pinned source fetching and isolated build-root preparation.
- [x] Smoke-test source fetching and root preparation on SteamOS.
- [x] Implement Monado compilation and staging.
- [x] Validate the Monado build stage on SteamOS.
- [x] Implement independent xrizer compilation and staging.
- [x] Validate the xrizer build stage on SteamOS.
- [x] Implement protected standalone base deployment.
- [x] Launch Elite in VR with the independently built standalone runtime on SteamOS (initial deployment required a manual executable-permission repair).
- [x] Retest deployment, host linkage and hardware launch with the corrected installer.
- [x] Validate a manual same-build atomic runtime exchange and hardware launch.
- [x] Hardware-test the guarded installer rollback command.
- [x] Verify upstream-xrizer from a fresh checkout, isolated build root and new deployment on an existing SteamOS installation.
- [ ] Validate a fresh rebuild and upgrade across a SteamOS update.
- [x] Verify PSVR2 earbud audio and document manual DisplayPort profile selection.
- [x] Hardware-test opt-in launcher audio switching and restoration.
- [x] Define named, independently scoped profile configurations.
- [x] Pin DriverKit v0.6 and implement isolated source fetching and build-root preparation.
- [x] Hardware-test DriverKit preparation.
- [x] Implement isolated DriverKit Monado compilation and staging.
- [x] Validate DriverKit Monado compilation and staging on SteamOS.
- [x] Implement isolated DriverKit deployment without xrizer.
- [x] Validate DriverKit deployment and native runtime testing.
- [x] Manual ED-UP native OpenXR gameplay and WayVR passthrough with OpenXR cubes.
- [x] Implement shared Steam wrapper, ED-UP state switching and opt-in passthrough.
- [x] Hardware-test integrated DriverKit/ED-UP gameplay and unobtrusive WayVR passthrough.
- [x] Hardware-test ED-UP installation switching back to upstream-xrizer and back to DriverKit, including settings retention and gameplay.
- [x] Implement explicit pinned tool fetching and signed payload download (mock tested).
- [ ] Verify DriverKit tools and runtime from a fresh checkout/build environment.
- [ ] Document performance, supported SteamOS versions, and known issues for community testing.

See [the reference configuration](docs/reference-build.md) for the original build findings and safety constraints. Run `bash tests/smoke.sh`, `bash tests/launcher.sh`, `bash tests/preparation.sh` and `bash tests/deployment.sh` for the non-hardware checks.

The project scripts are MIT-licensed. Upstream components retain their respective licenses. This is an independent project, not affiliated with Valve, Sony, Frontier or the upstream projects.
