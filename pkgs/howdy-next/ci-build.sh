#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Run INSIDE the Arch Linux ARM builder container, as root.
# Builds howdy-next-models and howdy-next with makepkg as an unprivileged user.
#
# howdy-next-models is not in the ALARM repos, so dependencies are installed
# here (everything except it) and makepkg runs with --nodeps. makepkg still
# verifies the sha256sums of every source.
#
# Environment:
#   HOWDY_SRC  read-only mount of pkgs/   (default /src)
#   HOWDY_OUT  writable output directory  (default /out)
set -euo pipefail

src="${HOWDY_SRC:-/src}"
out="${HOWDY_OUT:-/out}"

# Docker on the runner may not allow pacman's download sandbox (landlock).
grep -q '^DisableSandbox' /etc/pacman.conf \
    || sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf

pacman -Syu --noconfirm --needed base-devel git
sed -i "s|^PKGEXT=.*|PKGEXT='.pkg.tar.zst'|" /etc/makepkg.conf
id builder >/dev/null 2>&1 || useradd -m builder
mkdir -p "$out"

for p in howdy-next-models howdy-next; do
    build="/build/$p"
    mkdir -p "$build"
    cp -a "$src/$p/." "$build/"
    chown -R builder:builder "$build"

    mapfile -t deps < <(
        cd "$build"
        # shellcheck disable=SC1091
        . ./PKGBUILD
        # shellcheck disable=SC2154
        printf '%s\n' "${depends[@]}" "${makedepends[@]}" "${checkdepends[@]:-}" |
            grep -v -e '^$' -e '^howdy-next-models$' || true
    )
    if [ "${#deps[@]}" -gt 0 ]; then
        pacman -S --noconfirm --needed "${deps[@]}"
    fi

    runuser -u builder -- bash -c "cd '$build' && makepkg --nodeps --noconfirm --force"
    cp -v "$build"/*.pkg.tar.zst "$out"/
done
rm -f "$out"/*-debug-*.pkg.tar.zst

# howdy-next links OpenCV's versioned sonames, so check here, against the
# libraries it was built with: the builder's opencv meets the PKGBUILD minimum,
# and every ELF file in the built package resolves all of its libraries.
opencv_min=$(sed -n "s/^[[:space:]]*'opencv>=\([^']*\)'.*/\1/p" "$src/howdy-next/PKGBUILD")
opencv_ver=$(pacman -Q opencv | awk '{print $2}')
echo "ci-build: opencv $opencv_ver (PKGBUILD requires >= ${opencv_min:-?})"
if [ -z "$opencv_min" ] || [ "$(vercmp "$opencv_ver" "$opencv_min")" -lt 0 ]; then
    echo "ci-build: opencv $opencv_ver is older than the PKGBUILD minimum" >&2
    exit 1
fi
check=/build/howdy-next-ldd
rm -rf "$check"
mkdir -p "$check"
pkgs=("$out"/howdy-next-3*.pkg.tar.zst)
bsdtar -C "$check" -xf "${pkgs[0]}"
elfs=0
while IFS= read -r -d '' f; do
    [ "$(head -c4 "$f" | od -An -c | tr -d ' ')" = '177ELF' ] || continue
    elfs=$((elfs + 1))
    libs=$(ldd "$f")
    echo "ci-build: ${f#"$check"/}: $(grep -o 'libopencv_[a-z0-9_]*\.so\.[0-9]*' <<<"$libs" | sort -u | tr '\n' ' ')"
    if grep 'not found' <<<"$libs"; then
        echo "ci-build: ${f#"$check"/} has unresolved libraries" >&2
        exit 1
    fi
done < <(find "$check/usr" -type f -print0)
if [ "$elfs" -eq 0 ]; then
    echo "ci-build: no ELF files found in ${pkgs[0]}" >&2
    exit 1
fi
echo "ci-build: $elfs ELF files resolve all libraries"
echo "ci-build: packages in $out"
