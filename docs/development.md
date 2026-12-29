# Developer guide

Start with the [README](../README.md) to install or play. This page maps the scripts and explains the boundaries between stages, so contributors can find the right place to make a change.

## How the runtime fits together

```text
upstream-xrizer
  Elite (Proton/DXVK) -> OpenVR -> XRizer -> OpenXR -> upstream Monado -> PSVR2

driverkit-edup
  Elite (Proton/DXVK) -> ED-UP native OpenXR -> DriverKit Monado -> PSVR2
                                                          ^
                                              WayVR (optional overlay)
```

DriverKit's Proton VR shim provides the runtime integration needed by Proton; it does not replace ED-UP with XRizer. The Steam wrapper chooses the correct bridge and OpenXR manifest for the session, without changing the host's default runtime. Both profiles use the host Vulkan/Mesa stack.

## Script map

| Area | Scripts | Responsibility |
| --- | --- | --- |
| Installer entry point | `install.sh` | Validate the action, select the profile, dispatch one stage. |
| Profile settings | `profiles/*.conf`, `scripts/profile-selection.sh` | Source pins, workspace paths, runtime settings, and managed ED-UP launcher location. |
| Fetch | `scripts/fetch-sources.sh`, `scripts/fetch-tools.sh` | Fetch exact source revisions; download and verify pinned third-party tool archives. |
| Build-root preparation | `scripts/prepare-build-root.sh` | Create an isolated root with signed SteamOS packages and verify host ABI compatibility. |
| Monado build | `scripts/build-monado.sh`, `scripts/build-monado-root.sh`, `scripts/monado-build-config.sh` | Verify inputs, mount the workspace, compile as the invoking user, stage artifacts, select profile-specific CMake options. |
| XRizer build | `scripts/build-xrizer.sh`, `scripts/build-xrizer-root.sh` | Install the guest-only toolchain and build the pinned bridge using its lockfile. Upstream profile only. |
| Deployment | `scripts/deploy-runtime.sh`, `scripts/deploy-runtime-root.sh` | Copy validated artifacts and supplemental libraries into a root-owned prefix, verify linkage, then grant `cap_sys_nice` to the service. Both profiles use this deployment path. |
| Rollback | `scripts/rollback-runtime.sh` | Validate and atomically exchange two same-build upstream runtimes. |
| Runtime launcher | `scripts/launch-elite.sh` | Validate game/runtime state, start Monado, wait for realtime priority, optionally route audio and start WayVR, launch Elite, clean up. |
| Game environment | `scripts/steam-elite-wrapper.sh` | Read a temporary session record and set per-game environment variables before Proton starts. |
| Session helpers | `scripts/session-edup.sh`, `scripts/session-audio.sh` | Profile-driven ED-UP state changes via its own installer; opt-in audio routing and restoration. |

## Build and deployment boundaries

- `--fetch` and `--fetch-tools` run as the normal user; they do not install host packages or deploy native runtimes.
- `--prepare` creates a privileged build root using a private mount namespace, separate package database and keyring. Its `ready` marker identifies a completed bootstrap for the host build ID.
- The two build stages bind-mount the workspace as `/work` in the matching root. They drop privileges before compilation and use a pending stage. Success promotes the stage; failure preserves it and the log for diagnosis.
- `--deploy` is separate because it grants the installed service a capability. It must never apply that capability to artifacts in a user-writable workspace. The installed prefix and library search paths must remain protected. Host linkage is checked at the final absolute path.
- A chroot supplies a compatible build environment, not a security sandbox for arbitrary untrusted source. Review code before running the privileged scripts.

The profile identifier describes a component combination, not an immutable ranking. Preserve existing profiles during experiments; new components should have their own profile, source pins, workspace and runtime paths. Absolute RPATHs mean an installed runtime cannot simply be renamed and assumed to work. Every profile uses its own name for the build workspace, build-root parent, runtime and log namespace. Adding a new profile also requires reviewing the fixed allowlists used by privileged helpers, launch and deployment configuration, rather than just copying a `.conf` file.

## Launch lifecycle

1. Validate paths, profile selection and the absence of other Elite/Monado sessions. Acquire a per-user session lock.
2. Inspect ED-UP files and scope; automatically call the official installer only if the selected profile needs a different recognized state. `--prepare-only` stops here. `--fetch-edup-payload` explicitly updates the official cache before a stock-to-VR transition.
3. Start Monado with an epoll-compatible FIFO on stdin and wait for its IPC socket **and** log confirmation of REALTIME Vulkan queue priority.
4. Optionally select the PSVR2 DisplayPort sink, and start WayVR headlessly with a separate configuration for DriverKit passthrough.
5. Publish a temporary session record, launch Elite through Steam, and wait for the wrapper handshake and game process. The wrapper supplies the correct bridge, manifest and Proton environment.
6. On exit or handled interrupt, stop only services owned by this launcher, remove session files, and attempt to restore audio. A hard kill or power loss can bypass cleanup.

## Tests

Run these from the repository root as a normal user. They use fixtures or mocks rather than downloading packages, changing real audio routes or launching a game.

```bash
for suite in smoke launcher preparation deployment rollback audio monado-build fetch-tools; do
  bash "tests/$suite.sh" || exit 1
done
```

Check Bash syntax too:

```bash
for file in install.sh scripts/*.sh profiles/*.conf tests/*.sh; do
  bash -n "$file" || exit 1
done
```

Shell tests cannot verify real hardware, SteamOS ABI compatibility or third-party service behavior. For changes to build, launch or deployment logic, follow the [installation details](installation-details.md) and test the affected profile on hardware, including shutdown and profile switching when relevant. For reference test results and limitations, see the [README](../README.md#choose-a-profile).
