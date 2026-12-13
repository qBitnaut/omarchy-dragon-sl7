#!/bin/bash
# Compatibility check of the SL7 lock plugin (lib/sl7-lock) against an Omarchy
# checkout. Usage: tests/sl7-lock-compat.sh <omarchy-checkout>
#
# Mostly static: greps the checkout for what the plugin depends on; only the menu
# model, a pure JS library, is run (in node). Nothing is installed. Exit 1 when a
# dependency is missing; drift of the stock lock files it was cloned from only warns.

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CK=${1:-}
if [[ -z $CK || ! -d $CK/shell || ! -d $CK/bin ]]; then
  printf 'usage: %s <omarchy-checkout (with shell/, bin/ and default/)>\n' "$0" >&2
  exit 2
fi
CK=$(cd "$CK" && pwd)
SH=$CK/shell
SRC=$ROOT/lib/sl7-lock

pass=0
fail=0
warn=0
ok_() { pass=$((pass + 1)); printf 'PASS %s\n' "$1"; }
bad_() { fail=$((fail + 1)); printf 'FAIL %s\n' "$1"; }
warn_() { warn=$((warn + 1)); printf 'WARN %s\n' "$1"; }
check() { # name, command...
  local name=$1
  shift
  if "$@" >/dev/null 2>&1; then ok_ "$name"; else bad_ "$name"; fi
}
check_not() {
  local name=$1
  shift
  if "$@" >/dev/null 2>&1; then bad_ "$name"; else ok_ "$name"; fi
}

# shellcheck source=../lib/lock.sh
source "$ROOT/lib/lock.sh"

QML=("$SRC/Service.qml" "$SRC/LockView.qml" "$SRC/Backdrop.qml" "$SRC/UserBadge.qml" "$SRC/BatteryStatus.qml")
uses() { grep -ohE "$1" "${QML[@]}" | sort -u; }
has_prop() { grep -Eq "property +[A-Za-z]+ +$1:" "$2"; }

# --- modules ------------------------------------------------------------------------
for n in Border Color Style I18n Util; do
  check "Commons qmldir exports $n" grep -Eq "^singleton $n [0-9.]+ $n\\.qml" "$SH/Commons/qmldir"
done
check "Commons qmldir exports ShellIpc" grep -Eq '^ShellIpc [0-9.]+ ShellIpc\.qml' "$SH/Commons/qmldir"
for n in BorderSurface BackgroundMedia; do
  check "Ui qmldir exports $n" grep -Eq "^$n [0-9.]+ $n\\.qml" "$SH/Ui/qmldir"
done

# --- members ------------------------------------------------------------------------
for t in $(uses 'Color\.lock\.[A-Za-z]+' | sed 's/.*\.//'); do
  check "Color.lock.$t" has_prop "$t" "$SH/Commons/Color.qml"
done
check "Color.background" has_prop background "$SH/Commons/Color.qml"
for t in $(uses 'Style\.font\.[A-Za-z]+' | sed 's/.*\.//'); do
  check "Style.font.$t" has_prop "$t" "$SH/Commons/Style.qml"
done
for t in cornerRadius reduceMotion; do
  check "Style.$t" has_prop "$t" "$SH/Commons/Style.qml"
done
check "Style.duration()" grep -Eq 'function +duration\(' "$SH/Commons/Style.qml"
for f in t formatNumber; do
  check "I18n.$f()" grep -Eq "function +$f\\(" "$SH/Commons/I18n.qml"
done
for t in formatLocale rightToLeft; do
  check "I18n.$t" has_prop "$t" "$SH/Commons/I18n.qml"
done
for f in fileUrl isVideoPath; do
  check "Util.$f()" grep -Eq "function +$f\\(" "$SH/Commons/Util.qml"
done
check "Border.surfaceSpec signature" grep -Eq 'function +surfaceSpec\(section, *token, *fallbackColor, *fallbackWidth, *alphaKey\)' "$SH/Commons/Border.qml"
check "BorderSurface.borderSpec" has_prop borderSpec "$SH/Ui/BorderSurface.qml"
for p in $(uses 'inputField\.border[A-Za-z]+' | sed 's/.*\.//'); do
  check "BorderSurface.$p" has_prop "$p" "$SH/Ui/BorderSurface.qml"
done
for p in path version versionPrefix cached constrainDecode decodeSize; do
  check "BackgroundMedia.$p" has_prop "$p" "$SH/Ui/BackgroundMedia.qml"
done

# --- lock settings window -----------------------------------------------------------
# A process of its own: a failure here breaks the window, never the lock.
UI=$SH/Ui
for n in Toggle ButtonGroup Button PanelSlider TextField PanelKeyCatcher BorderSurface; do
  check "Ui qmldir exports $n (settings)" grep -Eq "^$n [0-9.]+ $n\\.qml" "$UI/qmldir"
done
while read -r file prop; do
  check "$file.$prop" has_prop "$prop" "$UI/$file.qml"
done <<'PROPS'
Toggle label
Toggle checked
Toggle hasCursor
ButtonGroup options
ButtonGroup value
ButtonGroup focusable
Button text
Button bordered
Button hasCursor
PanelSlider minimum
PanelSlider maximum
PanelSlider step
PanelSlider integer
PanelSlider liveValue
PanelSlider trackColor
PanelKeyCatcher blocked
PROPS
for s in moveRequested tabRequested activateRequested closeRequested; do
  check "PanelKeyCatcher.$s" grep -Eq "signal +$s\\(" "$UI/PanelKeyCatcher.qml"
done
check "PanelSlider.released" grep -Eq 'signal +released\(' "$UI/PanelSlider.qml"
for f in controlSpec none withWidth; do
  check "Border.$f()" grep -Eq "function +$f\\(" "$SH/Commons/Border.qml"
done
for f in hoverFillFor selectedFillFor; do
  check "Style.$f()" grep -Eq "function +$f\\(" "$SH/Commons/Style.qml"
done
for h in omarchy-menu-file omarchy-menu-select; do
  check "helper binary bin/$h (picture picker)" test -x "$CK/bin/$h"
done
check_not "picture picker needs no python" grep -q 'python' "$CK/bin/omarchy-menu-file" "$CK/bin/omarchy-menu-select"

# --- menu position --------------------------------------------------------------------
# Runs Omarchy's own menu model: the settings row must rank below System > Lock,
# and directly below it for "lock".
if command -v node >/dev/null; then
  rows=$(mktemp)
  # shellcheck source=../lib/menu.sh
  (source "$ROOT/lib/menu.sh" && { echo '{'; menu_rows; echo '}'; }) >"$rows"
  check "menu: search order around System > Lock" node - "$SH/plugins/menu/MenuModel.js" \
    "$CK/default/omarchy/omarchy-menu.jsonc" "$rows" <<'JS'
const fs = require('fs')
const assert = require('assert')
const [model, defaults, rows] = process.argv.slice(2).map(f => fs.readFileSync(f, 'utf8'))
const M = new Function(model.replace(/^\.pragma library$/m, '') +
  '\nreturn { parseMenuJsonc, mergeMenuSources, mergeAppRows, matchesQuery, searchScore, pathFor }')()
let menu = M.mergeMenuSources(M.parseMenuJsonc(defaults), M.parseMenuJsonc(rows))
menu = M.mergeAppRows(menu.items, menu.itemOrder, [{ id: 'apps.face', parent: 'apps', kind: 'app',
  label: 'Face Unlock', aliases: [], description: '' }])
const search = q => menu.itemOrder.map(id => menu.items[id])
  .filter(e => M.matchesQuery(e, q, true))
  .map(e => ({ id: e.id, score: M.searchScore(menu.items, e, q), path: M.pathFor(menu.items, e.id) }))
  .sort((a, b) => a.score !== b.score ? a.score - b.score : a.path.localeCompare(b.path))
  .map(r => r.id)
for (const q of ['l', 'lo', 'loc', 'lock']) {
  const found = search(q)
  const lock = found.indexOf('system.lock'), ours = found.indexOf('system.lock-settings')
  assert(lock >= 0 && ours > lock, q + ': ' + found)
  if (q === 'lock') assert.strictEqual(ours, lock + 1, q + ': ' + found)
}
const system = menu.itemOrder.filter(id => menu.items[id].parent === 'system')
assert(system.indexOf('system.lock-settings') > system.indexOf('system.lock'))
JS
  rm -f "$rows"
  check "menu: user extension is read" grep -q 'extensions/omarchy-menu.jsonc' "$SH/plugins/menu/Menu.qml"
  check "menu: search sorts by score" grep -q 'if (a.score !== b.score) return a.score - b.score' "$SH/plugins/menu/Menu.qml"
else
  warn_ "no node: menu search order not checked"
fi

# --- shell host ---------------------------------------------------------------------
check "plugin shell API has serviceFor()" grep -Eq 'function +serviceFor\(' "$SH/services/PluginShellApi.qml"
check "shell injects publishSessionLocked" grep -q 'publishSessionLocked' "$SH/shell.qml"
PR=$SH/services/PluginRegistry.qml
check "clone inherits its source's capabilities" bash -c "grep -Eq 'firstParty\\[clonedFrom\\]' '$PR' && grep -Eq '__hostCapabilities *= *source' '$PR'"
check "enabling a clone disables omarchy.lock" grep -Eq 'addDisabled\(config, *clonedFrom\)' "$PR"
check "enabling omarchy.lock restores it from a clone" grep -Eq 'restoreCloneSource\(config, *activeClone, *key\)' "$PR"

# --- helpers --------------------------------------------------------------------------
# omarchy-lock-* are PAM services and layer namespaces, not binaries.
for h in $(uses 'omarchy-[a-z][a-z0-9-]*[a-z0-9]'); do
  case $h in
    omarchy-lock-* | omarchy-sl7-*) continue ;;
  esac
  check "helper binary bin/$h" test -x "$CK/bin/$h"
done
for h in omarchy-shell omarchy-plugin-list omarchy-plugin-enable omarchy-plugin-disable omarchy-restart-shell \
  omarchy-hyprland-session-locked; do
  check "helper binary bin/$h (tooling)" test -x "$CK/bin/$h"
done
check "poster.sh of the stock lock" test -f "$SH/plugins/lock/poster.sh"

# --- stock lock ------------------------------------------------------------------------
M=$SH/plugins/lock/manifest.json
check "stock lock manifest id is omarchy.lock" jq -e '.id == "omarchy.lock"' "$M"
svc=$(sha256sum "$SH/plugins/lock/Service.qml" 2>/dev/null | cut -d' ' -f1)
lv=$(sha256sum "$SH/plugins/lock/LockView.qml" 2>/dev/null | cut -d' ' -f1)
if [[ $svc == "$LOCK_STOCK_SERVICE_SHA256" && $lv == "$LOCK_STOCK_LOCKVIEW_SHA256" ]]; then
  ok_ "stock lock files match the cloned base (omarchy 4.6.0/4.6.1)"
else
  warn_ "stock lock changed since the clone base: port the change into lib/sl7-lock"
fi

printf '\n%s passed, %s failed, %s warnings\n' "$pass" "$fail" "$warn"
((fail == 0))
