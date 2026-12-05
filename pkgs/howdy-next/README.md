# howdy-next

[howdy-next](https://github.com/nathawatc/howdy-next) for Arch Linux ARM (aarch64):
a C++23 reimplementation of Howdy face authentication (CLI, PAM module, compare
process, setuid auth helper). It recognises faces with OpenCV DNN (YuNet detection,
SFace recognition); the two ONNX models come from the `howdy-next-models` package.

The PKGBUILD is based on the AUR package
[howdy-next](https://aur.archlinux.org/packages/howdy-next) by nathawat (AUR git
`554051d`, 2026-09-26) and keeps its build flags, `check()`, license handling and
polkit drop-in. Differences: `arch=('aarch64')`, a dependency on `howdy-next-models`
(no model download at install time), sha256 checksums, a setuid assertion in
`package()`, and a shorter `.install` message. Upstream is GPL-3.0-or-later (the
license text comes from Arch's `licenses` package); our packaging files are MIT.

## Pins

| | |
|---|---|
| Upstream | https://github.com/nathawatc/howdy-next (moved from Codeberg, archived 2026-10-31) |
| Release | `v3.4.2` (2026-09-26), `pkgver=3.4.2` |
| Tag object / commit | `8ca91ff1dda6fe942139c1c0578317df9d43d4ad` / `eaf94ce277dac203258e32b244e0bbf398a5772e` |
| Source | `https://github.com/nathawatc/howdy-next/archive/refs/tags/v3.4.2.tar.gz` (extracts to `howdy-next-3.4.2/`) |
| Tarball sha256 | `9620a67387e8bce7d8f01c84fb0beaea90e5dcad4f14f9fe50b94c67a72f2e18` |
| Tarball b2sum (matches the AUR) | `9ea44933c9c694d8398f5ec6f701efed9c57bf0bfb8eaf4612e4355532113c50d1d7f72227f0138b10d09f5ce14adbbf7c98f4d83e7b431a1d2d2395a3f885cf` |
| `polkit-agent-helper-howdy.conf` sha256 | `2283fc4684751caa41e87023755bba5c3468475b6ed632b13a4ac6e9c748c512` |

### Updating the pins

1. Pick the new tag (`git ls-remote https://github.com/nathawatc/howdy-next 'refs/tags/v*'`).
2. Set `pkgver`, reset `pkgrel=1`, update the tag and commit in the PKGBUILD comment.
3. `curl -fsSLO https://github.com/nathawatc/howdy-next/archive/refs/tags/vX.Y.Z.tar.gz`, then
   `sha256sum` it into `sha256sums`. Compare its b2sum with the AUR PKGBUILD as a
   cross-check.
4. Diff the new `howdy/include/model_assets/opencv_model_manifest.hpp` and
   `THIRD_PARTY_NOTICES.md` against the old tag. If a model URL or sha256 changed,
   update `pkgs/howdy-next-models` first (see its README) and keep `pkgver` in step.
5. Diff the AUR PKGBUILD and `polkit-agent-helper-howdy.conf` for new flags or
   dependencies.
6. `makepkg --printsrcinfo > .SRCINFO`, push; CI builds on aarch64.

## Build and tests

`build()` runs CMake with `-DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_INSTALL_LIBDIR=lib
-DCMAKE_INSTALL_LIBEXECDIR=lib`. `check()` runs upstream's default `ctest` suite
(104 tests at v3.4.2: unit tests, install-layout and catalogue checks). It is
headless: no camera, no GUI. The privileged PAM/setuid end-to-end tests
(`HOWDY_ENABLE_PRIVILEGED_TESTS`) and the camera e2e preset are off by default
and are not run. The suite passed on an x86_64 build host; the aarch64 build only
happens in CI (`.github/workflows/howdy-next.yml`, which uses `ci-build.sh` in the
pinned `omarchy-pkg-builder` image and uploads both packages as the artifact
`howdy-next-aarch64`).

## OpenCV rebuilds

The binaries link OpenCV's versioned sonames (`libopencv_*.so.501` on OpenCV 5.1),
so a package built against one OpenCV release does not load on the next:
`/usr/lib/howdy/howdy-compare` fails and face unlock stops. Every OpenCV soname
change needs a rebuild: bump `pkgrel` (never reuse one; it must also sort above
any local rebuild such as `5.1`) and raise the `opencv>=` minimum to the version
CI builds against. pkgrel 6 is built against OpenCV 5.1.0 (pkgrel 5 linked
5.0's `.so.500`). `ci-build.sh` fails the build if the builder's opencv is older
than the PKGBUILD minimum or if any ELF file in the package has an unresolved
library, and prints the `libopencv` sonames each one links.

## Patches

- `0001-fail-configure-on-unresolvable-pkg-config-requires.patch`: upstream commit
  `9cd8d1b03e65` (PR #16, fixes
  [issue #15](https://github.com/nathawatc/howdy-next/issues/15)), minus its
  `AGENTS.md` note. CMake 4.5 made `pkg_check_modules(REQUIRED)` accept packages whose
  `Requires` cannot be resolved, which fails `native-cross-pkg-config-isolation` in
  `check()` on the ALARM builder (CMake 4.5.0). Drop it once a release includes it.
- `0002-pin-dnn-engine-by-opencv-version-and-filter-target-warning.patch`: upstream
  PR #21 (commit `4500af9a7152`, as shipped in AUR `howdy-next` 3.4.2-4), with
  trailing whitespace stripped (our CI lints for it; `patch` applies both forms
  identically). It sets `OPENCV_FORCE_DNN_ENGINE` from the OpenCV enum for the
  version built against (`ENGINE_NEW` on 5.0, `ENGINE_OPENCV` on 5.1+, where the
  value `2` would select ONNX Runtime) and installs an OpenCV log filter that drops
  only the exact "Targets are not supported by the new graph engine for now"
  warning (level, source file, function and message must all match) on OpenCV
  5.0.0 through 5.1.0. It also adds tests to `face_model_test`, which `check()`
  runs. Drop it once a release includes it.

Applied in order by `prepare()`; the order matches the AUR package (PR #16, then PR
\#21). Both apply cleanly to the pinned v3.4.2 tarball.

Dropped in pkgrel 5: our own `0001-quiet-opencv-dnn-target-warning.patch`, which
silenced the same warning by lowering the global OpenCV log level to ERROR. That
hid every OpenCV warning, not just the false positive, and did not address the
engine pin. The upstream maintainer's PR #21 replaces it with a targeted filter,
so we follow upstream rather than carry a divergent patch.

## Installed files

- `/usr/bin/howdy`: the CLI (`howdy config`, `add`, `test`, `clear`, `disable`, ...)
- `/usr/lib/security/pam_howdy.so`: the PAM module
- `/usr/lib/howdy/howdy-compare`: the compare process
- `/usr/lib/howdy/howdy-auth-helper`: the **setuid root** helper (see below)
- `/etc/howdy/config.ini`: configuration (mode 0640 root; in `backup=`, so edits
  survive upgrades as `.pacnew`)
- `/usr/lib/systemd/system/polkit-agent-helper@.service.d/10-howdy.conf`: sandbox
  relaxation for polkit's helper (below)
- `/usr/share/bash-completion/completions/howdy`, man pages `howdy(1)`,
  `howdy.ini(5)`, `pam_howdy(8)`, Thai catalogue
- `/usr/share/licenses/howdy-next/`: `THIRD_PARTY_NOTICES.md`, `YUNET-MIT.txt`,
  `SFACE-APACHE-2.0.txt`
- the (empty, shared with `howdy-next-models`) directory `/usr/share/howdy/models/`
  and, at runtime, per-user data in `/etc/howdy/models/<user>.dat` (0600, SFace
  embeddings only, no images, not encrypted at rest)

The package owns no file under `/etc/pam.d`, `/usr/lib/pam.d` or `/etc/security`.

## The setuid helper

`/usr/lib/howdy/howdy-auth-helper` is installed `root:root` mode `4755`. That is
upstream's default (`HOWDY_INSTALL_AUTH_HELPER_SETUID=ON`) and the only setuid or
setgid file in the package. Its job, per upstream, is to let PAM consumers that run
as the user (a lock screen, for example) verify a face without making the enrolled
models world-readable: the helper stages root-controlled copies under `/run/howdy`
(tmpfs) for the unprivileged caller. It is built with the same flags as the rest.

`package()` fails the build if anything other than that one file is setuid or
setgid, or if the helper has another mode. The CI workflow repeats the check on the
finished package. To drop the helper's privilege entirely you would have to rebuild
with `-DHOWDY_INSTALL_AUTH_HELPER_SETUID=OFF`, which breaks non-root PAM consumers;
we do not do that.

## polkit sandbox drop-in

polkit 127's `polkit-agent-helper@.service` runs with `PrivateDevices=yes` and a
strict device policy, so it cannot open the camera. The drop-in (from the AUR
package) sets `PrivateDevices=no` and `DeviceAllow=char-video4linux rw`. The
AUR drop-in also allows `/dev/uinput`; this package drops that, because the polkit
stack never uses `workaround=native-input` and a helper that could write input
events would be a needless capability. The rest of the sandbox (`NoNewPrivileges`,
`ProtectSystem=strict`, `MemoryDenyWriteExecute`, ...) stays. Whether
`MemoryDenyWriteExecute` is compatible with OpenCV DNN on aarch64 is untested;
check `journalctl -u 'polkit-agent-helper@*'` if `pkexec` face auth fails.

## PAM notes (not applied by this package)

Nothing here edits PAM. The face-unlock setup app does that later, with backups.
For reference (research notes, `faceunlock-research.md` section 6):

- Before touching anything, open `sudo -i` in a second terminal and keep it open.
  Omarchy's root account usually has no password, so `su` will not rescue you.
- Back up each file (`cp -a /etc/pam.d/sudo /etc/pam.d/sudo.bak`), write atomically,
  and change one stack at a time: sudo, then polkit, then the lock screen.
- `/etc/pam.d/sudo`: `auth sufficient pam_howdy.so workaround=native`, before the
  `include system-auth`.
- `/etc/pam.d/polkit-1`: copy the vendor file from `/usr/lib/pam.d/polkit-1`, prepend
  `auth sufficient pam_howdy.so` (no workaround: `native-input` would inject Enter
  through `/dev/uinput` into whatever has focus).
- Do not add it to `system-local-login`, `login`, `sddm`, `su` or `sshd`.
- A face or fingerprint `sufficient` line sits above faillock's `preauth` in
  `system-auth`, so a face match bypasses a faillock lockout. The setup app wraps
  its pam_howdy.so line in its own pam_faillock preauth/authfail/authsucc lines.
- Kill switches: `sudo howdy disable 1`, or remove the `pam_howdy.so` lines.
  Debug with `journalctl -b -t pam_howdy`.
- The lid gates built into howdy and Omarchy read `/proc/acpi/button/lid`, which the
  SL7 does not have; the setup app adds its own logind-based gate.
