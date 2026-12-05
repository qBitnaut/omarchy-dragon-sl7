#!/bin/bash
# shellcheck disable=SC2034
# Fixture tests for omarchy-surface-sl7-firmware and the doctor's firmware
# block against microsoft-surface-laptop-7-firmware's layout: "+pkg" files are
# skipped when the packaged .xz holds the same bytes, --retire-duplicates moves
# only our identical copies, the zap shader stays ours. Fake files and a test
# manifest in temp dirs; nothing on the host is read or written.
set -u

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
fw=$here/../omarchy-surface-sl7-firmware
doctor=$here/../sl7-doctor
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

command -v xz >/dev/null || { echo "FAIL: xz is needed for these tests" >&2; exit 1; }

failures=0
result() { # <name> <got> <want>
  if [[ $2 == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1: got '$2', want '$3'" >&2
    failures=$((failures + 1))
  fi
}
sum() { sha256sum "$1" | cut -d' ' -f1; }

# Source files as an MSI would hold them, and the manifest over them.
src=$tmp/src/qcom/x1e80100/microsoft
mkdir -p "$src/Romulus"
echo "sl7 zap" >"$src/qcdxkmsuc8380.mbn"
echo "adsp" >"$src/Romulus/qcadsp8380.mbn"
echo "adspr" >"$src/Romulus/adspr.jsn"
echo "iris" >"$src/Romulus/qcvss8380.mbn"
cat >"$tmp/manifest" <<EOF
req $(sum "$src/qcdxkmsuc8380.mbn") qcdxkmsuc8380.mbn qcdx8380
req+pkg $(sum "$src/Romulus/qcadsp8380.mbn") Romulus/qcadsp8380.mbn proextadsp8380
opt $(sum "$src/Romulus/qcvss8380.mbn") Romulus/qcvss8380.mbn qcdx8380
opt+pkg $(sum "$src/Romulus/adspr.jsn") Romulus/adspr.jsn proextadsp8380
EOF

# A firmware tree: firmware/updates/... is ours, firmware/... is the package's.
fresh_tree() { # <name>: empty firmware tree with the package's .xz files
  local root=$tmp/$1
  rm -rf "$root"
  mkdir -p "$root/fw/qcom/x1e80100/microsoft/Romulus" "$root/fw/updates/qcom/x1e80100/microsoft"
  xz -C crc32 -c "$src/Romulus/qcadsp8380.mbn" >"$root/fw/qcom/x1e80100/microsoft/Romulus/qcadsp8380.mbn.xz"
  xz -C crc32 -c "$src/Romulus/adspr.jsn" >"$root/fw/qcom/x1e80100/microsoft/Romulus/adspr.jsn.xz"
  echo "sp11 zap" | xz -C crc32 >"$root/fw/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn.xz"
  echo "newer iris" | xz -C crc32 >"$root/fw/qcom/x1e80100/microsoft/Romulus/qcvss8380.mbn.xz"
}
run_fw() { # <tree> <args...>
  local root=$tmp/$1
  shift
  OMARCHY_SL7_FW_MANIFEST=$tmp/manifest \
    OMARCHY_SL7_FW_ROOT=$root/fw/updates/qcom/x1e80100/microsoft \
    OMARCHY_SL7_FW_PKG_ROOT=$root/fw/qcom/x1e80100/microsoft \
    OMARCHY_SL7_FW_RETIRED=$root/retired \
    OMARCHY_SL7_CAMERA_DIR=$root/camera \
    bash "$fw" "$@"
}
listing() { # <tree>: files under updates/ and retired/, relative
  (cd "$tmp/$1" && find fw/updates retired -type f 2>/dev/null | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')
}

# --from: the "+pkg" files the package already ships are skipped.
fresh_tree a
run_fw a --from "$tmp/src" --no-rebuild >/dev/null 2>&1
result "install: package ships the DSP files: only the zap shader and Iris go to updates/" "$(listing a)" \
  "fw/updates/qcom/x1e80100/microsoft/Romulus/qcvss8380.mbn fw/updates/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn"
result "status: packaged DSP files count as ok" \
  "$(run_fw a --status 2>&1 | grep -c 'ok (microsoft-surface-laptop-7-firmware)')" 2

# Without the package the installer installs everything, as before.
rm -rf "$tmp/b"
mkdir -p "$tmp/b/fw/qcom/x1e80100/microsoft" "$tmp/b/fw/updates"
run_fw b --from "$tmp/src" --no-rebuild >/dev/null 2>&1
result "install: no package: all four files go to updates/" "$(listing b | wc -w)" 4

# A packaged copy with other bytes does not count.
fresh_tree c
echo "other adsp" | xz -C crc32 >"$tmp/c/fw/qcom/x1e80100/microsoft/Romulus/qcadsp8380.mbn.xz"
run_fw c --from "$tmp/src" --no-rebuild >/dev/null 2>&1
result "install: packaged copy differs: ours is installed" \
  "$(listing c | grep -c 'updates/qcom/x1e80100/microsoft/Romulus/qcadsp8380.mbn')" 1

# --retire-duplicates on an old layout: identical copies move, others stay.
fresh_tree d
install -Dm644 "$src/qcdxkmsuc8380.mbn" "$tmp/d/fw/updates/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn"
install -Dm644 "$src/Romulus/qcvss8380.mbn" "$tmp/d/fw/updates/qcom/x1e80100/microsoft/Romulus/qcvss8380.mbn"
install -Dm644 "$src/Romulus/qcadsp8380.mbn" "$tmp/d/fw/updates/qcom/x1e80100/microsoft/Romulus/qcadsp8380.mbn"
echo "hand edited" >"$tmp/d/fw/updates/qcom/x1e80100/microsoft/Romulus/adspr.jsn"
run_fw d --retire-duplicates >/dev/null 2>&1
result "retire: identical DSP copy moves, edited copy, zap shader and Iris stay" "$(listing d)" \
  "fw/updates/qcom/x1e80100/microsoft/Romulus/adspr.jsn fw/updates/qcom/x1e80100/microsoft/Romulus/qcvss8380.mbn fw/updates/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn retired/Romulus/qcadsp8380.mbn"
run_fw d --retire-duplicates >/dev/null 2>&1
result "retire: a second run changes nothing" "$(listing d | wc -w)" 4

# Without the package nothing is retired.
rm -rf "$tmp/e"
mkdir -p "$tmp/e/fw/qcom/x1e80100/microsoft"
install -Dm644 "$src/Romulus/qcadsp8380.mbn" "$tmp/e/fw/updates/qcom/x1e80100/microsoft/Romulus/qcadsp8380.mbn"
run_fw e --retire-duplicates >/dev/null 2>&1
result "retire: no packaged copy: ours stays" "$(listing e)" \
  "fw/updates/qcom/x1e80100/microsoft/Romulus/qcadsp8380.mbn"

# ---- doctor firmware block ----
sed -n '/^# BEGIN firmware$/,/^# END firmware$/p' "$doctor" >"$tmp/doc.sh"
if [[ ! -s $tmp/doc.sh ]]; then
  echo "FAIL: firmware block not found in sl7-doctor" >&2
  exit 1
fi
# A pacman that knows one package: microsoft-surface-laptop-7-firmware at
# $FAKE_FW_PKG, or not installed when that is empty.
cat >"$tmp/fake-pacman" <<'EOF2'
#!/bin/bash
[[ $1 == -Q && $2 == microsoft-surface-laptop-7-firmware && -n ${FAKE_FW_PKG:-} ]] || exit 1
echo "microsoft-surface-laptop-7-firmware $FAKE_FW_PKG"
EOF2
chmod +x "$tmp/fake-pacman"
doc_case() { # <name> <fw root> <want> [installed package version, default 20261115-1]
  local got
  got=$(
    pass() { echo "PASS"; }
    fail() { echo "FAIL"; }
    warn() { echo "WARN"; }
    fw_root=$2
    pacman_bin=$tmp/fake-pacman
    export FAKE_FW_PKG=${4-20261115-1}
    # shellcheck disable=SC1091
    source "$tmp/doc.sh"
  )
  result "$1" "$(sed 's/^INFO .*/INFO/' <<<"$got" | tr '\n' ' ' | sed 's/ $//')" "$3"
}
fresh_tree f
xz -C crc32 -c "$src/Romulus/qcadsp8380.mbn" >"$tmp/f/fw/qcom/x1e80100/microsoft/Romulus/qccdsp8380.mbn.xz"
doc_case "doctor: package only, no SL7 zap shader: WARN, DSP PASS" "$tmp/f/fw" "WARN PASS PASS"
install -Dm644 "$src/qcdxkmsuc8380.mbn" "$tmp/f/fw/updates/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn"
doc_case "doctor: new layout (our zap shader, packaged DSP): PASS PASS PASS" "$tmp/f/fw" "PASS PASS PASS"
rm -rf "$tmp/g"
mkdir -p "$tmp/g/fw"
doc_case "doctor: nothing installed: FAIL FAIL FAIL" "$tmp/g/fw" "FAIL FAIL FAIL"

# Offline ISO install: the placeholder package, all firmware ours in updates/.
rm -rf "$tmp/h"
install -Dm644 "$src/qcdxkmsuc8380.mbn" "$tmp/h/fw/updates/qcom/x1e80100/microsoft/qcdxkmsuc8380.mbn"
install -Dm644 "$src/Romulus/qcadsp8380.mbn" "$tmp/h/fw/updates/qcom/x1e80100/microsoft/Romulus/qcadsp8380.mbn"
install -Dm644 "$src/Romulus/qcadsp8380.mbn" "$tmp/h/fw/updates/qcom/x1e80100/microsoft/Romulus/qccdsp8380.mbn"
doc_case "doctor: offline install with the placeholder: PASS PASS PASS INFO" "$tmp/h/fw" "PASS PASS PASS INFO" 0-1
doc_case "doctor: firmware package not installed: PASS PASS PASS WARN" "$tmp/h/fw" "PASS PASS PASS WARN" ""

if ((failures)); then
  echo "$failures case(s) failed" >&2
  exit 1
fi
echo "firmware installer and doctor: all cases passed"
