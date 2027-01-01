# SteamOS Native VR

Build and run Monado directly on SteamOS for PSVR2 and Elite Dangerous, without SteamVR, Envision or Distrobox running during standalone gameplay. A third, experimental SteamVR profile provides a native OpenVR comparison. Builds use an isolated SteamOS-compatible environment; the runtime uses the host graphics stack.

## Choose a profile

| | `upstream-xrizer` | `driverkit-edup` | `driverkit-steamvr` |
| --- | --- | --- | --- |
| Status | Recommended baseline | Working development profile | Experimental; hardware test pending |
| Runtime | Upstream Monado + XRizer | PSVR2-DriverKit Monado + ED-UP native OpenXR | SteamVR + PSVR2-DriverKit native OpenVR |
| PSVR2 earbuds | Yes | Yes | Untested |
| Passthrough | Not supported by this profile | Yes, with WayVR | SteamVR Room View (untested) |
| On-foot VR in Odyssey | Flat projection | Stereoscopic 3D | Stock Elite flat projection expected |
| Performance / tracking | Higher observed frame rate; stable tracking in reference tests | Lower observed frame rate; slight positional shifting under investigation | Not benchmarked |
| Fresh-checkout test | Passed, including new prefix | Passed | Mock tests only |
| Post-cleanup reboot test | Passed | Passed | Pending |

The two Monado profiles were built from scratch and played successfully on one AMD-powered Steam Machine running SteamOS 3.9.8 (build `20261208.2`, December 29, 2026). The clean test started with a fresh repository checkout and separate new build roots and runtimes. The existing SteamOS installation, Steam game installation and Proton prefix were retained (ED-UP switched the game DLLs normally), including prior ED-UP settings. Existing user configuration, such as WayVR settings, was not reset. This is not a factory-reset test or a claim of support for every SteamOS version or device. The upstream runtime was subsequently rebuilt into its profile-specific prefix, and automatic profile switching passed in both directions. Both profiles also launched and worked after removing the earlier experimental installations, custom sudoers rule, Ignition compatibility driver and SteamVR Linux Fixes implicit Vulkan layer, and rebooting the reference machine. No improvement to the DriverKit/ED-UP performance issue was observed after cleanup. The new-prefix upstream rollback still needs hardware verification.

## Quick start

### Before you begin

- Use SteamOS Desktop Mode with a normal user account that can use `sudo`.
- Have Elite Dangerous: Odyssey installed in Steam; run it normally once to initialize its Proton prefix.
- Connect your PSVR2, and close Elite and any other Monado service before launching a profile. Close SteamVR for standalone profiles; start SteamVR separately for driverkit-steamvr.
- Host tools such as `git`, `pacstrap`, `arch-chroot`, `setcap` and `flock` must already be present (as they were on the reference system). DriverKit tool downloads also require `curl`, `python3` and `sha256sum`.
- Allow at least 10 GiB free for each fresh build root, plus additional room for sources, compilation and downloads. Keep the clone on the home volume. No custom sudoers entry, host compiler installation or disabling SteamOS read-only protection is required.

Obtain a checkout and run all commands from its root:

```bash
git clone https://github.com/smackeedev/steamos-native-vr.git
cd steamos-native-vr
```

For a private repository, use your authorized GitHub clone URL (SSH if configured). Run **one** profile's steps first; install the second later if desired. Each step must complete successfully before the next.

### upstream-xrizer

Recommended if you primarily fly ships and want the better-performing reference configuration.

**1. Fetch, build and deploy**

```bash
./install.sh --profile upstream-xrizer --fetch
./install.sh --profile upstream-xrizer --prepare
./install.sh --profile upstream-xrizer --build-monado
./install.sh --profile upstream-xrizer --build-xrizer
./install.sh --profile upstream-xrizer --deploy
```

**2. Configure Steam launch options**

Run the command below. Copy its output into Elite Dangerous → Properties → General → Launch Options, replacing the existing options (save them first). Do this once per repository checkout; the output is identical for all profiles.

```bash
./scripts/launch-elite.sh --print-steam-options
```

**3. Launch Elite**

```bash
./scripts/launch-elite.sh --profile upstream-xrizer --headset-audio auto
```

The launcher automatically removes ED-UP VR if it is installed. If ED-UP VR is present and its launcher has not been downloaded, run `./install.sh --profile driverkit-edup --fetch-tools` first. A stock upstream-only install needs no ED-UP tools. If headset audio is not desired, omit `--headset-audio auto`.

### driverkit-edup

Choose this for passthrough and native stereoscopic on-foot VR. It works on the reference setup, but performance and small tracking shifts are unresolved.

**1. Fetch, build and deploy**

```bash
./install.sh --profile driverkit-edup --fetch-tools
./install.sh --profile driverkit-edup --fetch
./install.sh --profile driverkit-edup --prepare
./install.sh --profile driverkit-edup --build-monado
./install.sh --profile driverkit-edup --deploy
```

The first command downloads and checksum-verifies the pinned ED-UP Linux launcher (0.24.0) and WayVR (26.12.0). No existing Downloads folder or manually installed launcher is necessary. The actual ED-UP patch is fetched separately.

**2. Install ED-UP's VR patch**

With Elite closed and its stock game DLLs present:

```bash
./scripts/launch-elite.sh --profile driverkit-edup \
  --fetch-edup-payload --prepare-only
```

The official launcher downloads the current signed stable patch and installs its VR scope. This does not launch Elite. ED-UP must support your installed game version. If ED-UP VR is already installed, skip this first-install step to keep the existing patch, or see the [update instructions](docs/installation-details.md#switching-the-shared-elite-game-between-profiles).

**3. Configure Steam launch options**

If not already configured from this checkout, copy the output of this command into Steam's Elite launch options, saving the existing options first:

```bash
./scripts/launch-elite.sh --print-steam-options
```

**4. Launch Elite**

```bash
./scripts/launch-elite.sh --profile driverkit-edup \
  --passthrough --headset-audio auto
```

Press the headset function button to toggle passthrough. Omit `--passthrough` if you do not need it, or omit `--headset-audio auto` to keep your current audio routing. WayVR runs headlessly with a profile-local configuration and no desktop-sharing prompts in the reference test.

### driverkit-steamvr (experimental)

Native SteamVR + DriverKit, stock Elite OpenVR. Uses an externally registered DriverKit driver and SteamVR installation; no standalone build is required. Hardware verification is pending. See the [SteamVR setup and benchmark guide](docs/steamvr.md).

```bash
./install.sh --profile driverkit-steamvr --dry-run
# After starting SteamVR and verifying the headset works:
./scripts/launch-elite.sh --profile driverkit-steamvr
```

### Switching profiles

All profiles share one Elite installation but use independent runtime paths. Close SteamVR before returning to a standalone profile. Exit Elite before switching, and leave the same Steam launch options in place. These commands assume both runtimes are deployed and ED-UP’s launcher has been fetched.

```bash
# Switch to upstream Monado + XRizer (uninstalls ED-UP VR if needed).
./scripts/launch-elite.sh --profile upstream-xrizer \
  --headset-audio auto

# After exiting Elite, switch to DriverKit + ED-UP.
./scripts/launch-elite.sh --profile driverkit-edup \
  --passthrough --headset-audio auto
```

Selecting a profile automatically configures Elite's game DLLs: upstream-xrizer and driverkit-steamvr restore stock OpenVR, and driverkit-edup installs ED-UP VR when needed. All use ED-UP's own installer downloaded by `--fetch-tools`. If the game already matches the profile, the installer is not run. Settings survive switching; unexpected or partial installations are refused. Ordinary launches never request a new ED-UP patch. To configure the game without starting VR, add `--prepare-only`.

## What the installer changes

- **Profile build workspaces:** `build/upstream-xrizer/` and `build/driverkit-edup/` in the checkout.
- **Root-owned build roots:** `/home/steamos-native-vr/build-roots/<profile>/<SteamOS BUILD_ID>/rootfs`.
- **Root-owned native runtimes:** `/home/steamos-native-vr/runtime/upstream-xrizer` and `/home/steamos-native-vr/runtime/driverkit-edup`.
- **User session:** a temporary Steam wrapper record, logs under `${XDG_STATE_HOME:-$HOME/.local/state}/steamos-native-vr/<profile>/`, and optional audio routing/WayVR config; the launcher stops its own services when Elite exits and attempts to restore audio.
- **Shared game files:** selecting a profile authorizes ED-UP's own installer to change the game DLLs if required. No second 56 GB game copy is needed.

Compilation runs as your user inside a separate root. Privileged stages create that root, mount the build workspace, and deploy protected files with `cap_sys_nice=ep` on Monado alone. The host package database, default OpenXR runtime, system sudoers and SteamOS read-only protection are not changed. Steam's per-game launch options are configured manually as shown above.

**Existing users:** if your upstream runtime was built before the directory migration, rerun its five installation steps to build it at the new prefix. Do not rename old build artifacts or runtimes: their paths are embedded. The installer leaves old files untouched; retain them until the replacement passes testing. DriverKit paths have not changed.

## More information

- [Detailed installation and build stages](docs/installation-details.md)
- [PSVR2 audio troubleshooting](docs/installation-details.md#psvr2-earbud-audio)
- [Passthrough and WayVR](docs/installation-details.md#optional-psvr2-passthrough)
- [Rollback and SteamOS updates](docs/installation-details.md#same-build-runtime-rollback) (same-build rollback currently upstream-xrizer only)
- [Developer guide and automated tests](docs/development.md)
- [Reference build findings](docs/reference-build.md)
- [Roadmap](docs/installation-details.md#roadmap)

View available commands without changing anything:

```bash
./install.sh --list-profiles
./install.sh --profile upstream-xrizer --dry-run
./install.sh --profile driverkit-edup --dry-run
./install.sh --profile driverkit-steamvr --dry-run
./scripts/launch-elite.sh --help
```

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
| Passthrough in gameplay | Not supported by this profile | Working |
| On-foot stereoscopic 3D | No (flat projection) | Working, performance limited |

The positional shift recurring with DriverKit and being visible outside
Elite suggests a DriverKit-runtime/tracking-path issue, but does not
establish a specific driver defect. The low application frame rate with
ED-UP despite GPU headroom is also unresolved. A separate future
`driverkit-xrizer` combination could help isolate which changes affect
tracking and performance while testing passthrough. It is not currently
implemented. Keep the two working profiles unchanged during future
experiments.


The project scripts are MIT-licensed. Upstream components retain their respective licenses. This is an independent project, not affiliated with Valve, Sony, Frontier or the upstream projects.
