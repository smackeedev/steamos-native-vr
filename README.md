# SteamOS Native VR

A work-in-progress project to build and run Monado directly on SteamOS, initially targeting PSVR2 and Elite Dangerous on an AMD-powered Steam Machine.

The goal is a reproducible, maintainable VR setup that does not require SteamVR, Envision or Distrobox to be running during gameplay. Compilation takes place in an isolated SteamOS-compatible build root; the resulting runtime uses the host's graphics stack.

## Status

The manual base installation has been demonstrated on one Steam Machine. The repository launcher has also been smoke-tested successfully on that Steam Machine using the existing native Monado installation. The automated installer is **not yet implemented**; its dry run only prints the intended configuration.

| Component | Base | Experimental (planned) |
| --- | --- | --- |
| Runtime | Native upstream Monado | Native DriverKit-based Monado |
| Elite bridge | xrizer (OpenVR → OpenXR) | ED-UP native OpenXR |
| PSVR2 passthrough | Not configured | Investigate DriverKit support |
| Headset audio | Not configured | Reuse validated base audio setup |
| Installation | Manual reference build verified | Not yet verified |

Base runtime path:

```text
Elite Dangerous (Proton/DXVK)
          ↓ OpenVR
        xrizer
          ↓ OpenXR
Native Monado + PSVR2 driver
          ↓
        PSVR2
```

ED-UP is not needed in the base setup. The experimental goal is to use its native OpenXR route without xrizer; passthrough support still needs to be established.

## Inspect the plans

```bash
./install.sh --profile base --dry-run
./install.sh --profile experimental --dry-run
```

No privileges or host modifications are used by these commands.

## Test the launcher with an existing native installation

Terminology: the reference runtime is already installed at `/var/lib/monado-native`; a future automated install will use `/var/lib/steamos-native-vr/base` to avoid overwriting it.

In Steam, configure Elite Dangerous to use the installed Monado OpenXR manifest and xrizer bridge. For an existing reference installation, use this command to generate a line for Steam's launch options, substituting the actual xrizer directory:

```bash
./scripts/launch-elite.sh --print-steam-options \
  --prefix /var/lib/monado-native \
  --xrizer-dir /absolute/path/to/xrizer/target/release
```

Paste the printed line into Elite Dangerous's Steam launch options. If the working options already match, leave them alone. Turn on the PSVR2, exit Elite and SteamVR, stop any other Monado instance, and run from the desktop session:

```bash
./scripts/launch-elite.sh --prefix /var/lib/monado-native
```

If the compositor initializes with REALTIME Vulkan queue priority, the launcher starts Elite. It stops its own Monado instance after the game exits or on interruption. Logs are written to `${XDG_STATE_HOME:-$HOME/.local/state}/steamos-native-vr/monado.log`. The launcher does not modify the installed runtime, change Steam launch options automatically, or change sudo configuration.

The reference profile requests display mode index 2 (89.91 Hz on this particular system) and render scale 130%. Other hardware may require a different mode. Use `--mode INDEX` and `--render-scale PERCENT` to override these settings. If you already use a different working mode or render scale, pass that value explicitly.

## Roadmap

- [x] Preserve known-good revisions and configuration.
- [x] Smoke-test the repository launcher on physical hardware.
- [ ] Automate the isolated build root, Monado build, and xrizer build.
- [ ] Validate a fresh side-by-side base install and safe upgrade/rollback.
- [ ] Enable PSVR2 earbud audio and document the validated steps.
- [ ] Implement an isolated experimental DriverKit profile.
- [ ] Test passthrough and ED-UP without xrizer.
- [ ] Document performance, supported SteamOS versions, and known issues for community testing.

See [the reference configuration](docs/reference-build.md) for the original build findings and safety constraints. Run `bash tests/smoke.sh` for the non-hardware CLI checks.

The project scripts are MIT-licensed. Upstream components retain their respective licenses. This is an independent project, not affiliated with Valve, Sony, Frontier or the upstream projects.
