# shellcheck shell=bash
# omarchy-sl7-faceunlock: the lock-screen plugins. Two are supported, one at a
# time: qbitnaut.sl7-lock (ours, shipped in lib/sl7-lock, further down) and
# Howdy Lock.
#
# nate.howdy-lock (https://github.com/nate8199/omarchy-plugin-howdy-face, MIT,
# (c) nate8199 and David Heinemeier Hansson) is a replacement of omarchy.lock
# with an "Unlock with face" button. Upstream calls howdy-git's compare.py as
# the user; howdy-next has no such file and keeps its models root-only. Our
# overlay patch (lock-patch/howdy-lock-pam.patch) swaps that one call for a
# PamContext on the dedicated PAM service omarchy-lock-face. The button, the
# on-demand camera and the attempt cap are nate8199's and stay as they were.

LOCK_ID=nate.howdy-lock
LOCK_URL=${SL7_LOCK_URL:-https://github.com/nate8199/omarchy-plugin-howdy-face.git}
LOCK_PIN=e5e5402
# sha256 of each patched file at LOCK_PIN, used to warn about drift.
LOCK_PRISTINE_SHA256=1144e7a896f971001276997595f24c0d471ddbf196aee09c83f4f5809b620326
LOCK_PRISTINE_LOCKVIEW_SHA256=d60d682b6972a179774096fba8ba3d9f3340ff8f1e9e48978ed32db556c5f69f

# sha256 of Omarchy's own stock lock plugin files (omarchy.lock) at the v4.6.0 tag
# (stable omarchy 4.6.0-1). They are reported as drift of the stock lock the overlay
# is compared against. Informational only: nothing is edited because of it.
# tests/omarchy-compat.sh checks the clone's dependencies against an Omarchy checkout
# (CI: v4.6.x blocking, dev and quattro advisory).
LOCK_STOCK_VERSION=4.6.0
LOCK_STOCK_SERVICE_SHA256=62ee28db8469fe7e57d0b2f950077c483778416402a2ff0d2c06c3c8bf06fe3c
LOCK_STOCK_LOCKVIEW_SHA256=24b0833d34db9e6b21dc83460c31ddd011f7ac7ae2ddf8257d03e641bfb929bd

# The plugin files the overlay edits, with their pristine hashes ("file|sha256").
LOCK_FILES=(
  "Service.qml|$LOCK_PRISTINE_SHA256"
  "LockView.qml|$LOCK_PRISTINE_LOCKVIEW_SHA256"
)

# The overlay is an ordered list of patches, applied top to bottom, each one
# with the file it edits and the marker it leaves there ("patch|file|marker").
# A later patch is written against the file as the earlier ones leave it:
#   howdy-lock-pam.patch           face unlock through PAM service omarchy-lock-face
#   howdy-lock-state-sync.patch    stale `locked` after unlock (quickshell 0.3.2,
#                                  omacom/omarchy#14588)
#   howdy-lock-upstream-4.0.6.patch  Service.qml follows Omarchy 4.0.6 lock-state
#                                  logic (currentlyLocked(), stranded-lock
#                                  helper) and Commons.Color (Qt 6.12)
#   howdy-lock-view-4.0.6.patch    LockView.qml: Commons.Color, plain-text
#                                  status, key auto-repeat guard
#   howdy-lock-wake-4.6.patch      Service.qml: `lock wake` IPC, which Omarchy
#                                  4.6's omarchy-system-lid-open calls
#                                  (omacom/omarchy#21163)
LOCK_PATCHES=(
  'howdy-lock-pam.patch|Service.qml|sl7-faceunlock: PAM patch'
  'howdy-lock-state-sync.patch|Service.qml|sl7-faceunlock: lock-state sync'
  'howdy-lock-upstream-4.0.6.patch|Service.qml|sl7-faceunlock: upstream 4.0.6 sync'
  'howdy-lock-view-4.0.6.patch|LockView.qml|sl7-faceunlock: lock-view sync'
  'howdy-lock-wake-4.6.patch|Service.qml|sl7-faceunlock: lid wake'
)

# Field accessors for a LOCK_PATCHES / LOCK_FILES entry.
lock_entry_patch() { printf '%s' "${1%%|*}"; }
lock_entry_file() { local r=${1#*|}; printf '%s' "${r%%|*}"; }
lock_entry_mark() { local r=${1#*|}; printf '%s' "${r#*|}"; }

lock_plugin_dir() {
  printf '%s/%s' "${SL7_PLUGIN_DIR:-$HOME/.config/omarchy/plugins}" "$LOCK_ID"
}

lock_installed() {
  [[ -f $(lock_plugin_dir)/Service.qml ]]
}

# Is the patch entry $1 present in the file it edits?
lock_patch_applied() {
  local f
  f=$(lock_plugin_dir)/$(lock_entry_file "$1")
  lock_installed && [[ -f $f ]] && grep -qF -- "$(lock_entry_mark "$1")" "$f"
}

# Every patch of the overlay is in.
lock_patched() {
  local entry
  for entry in "${LOCK_PATCHES[@]}"; do
    lock_patch_applied "$entry" || return 1
  done
}

# One line per patch: applied or missing.
lock_patch_lines() {
  local entry
  for entry in "${LOCK_PATCHES[@]}"; do
    if lock_patch_applied "$entry"; then
      say "patch $(lock_entry_patch "$entry"): applied"
    else
      say "patch $(lock_entry_patch "$entry"): missing"
    fi
  done
}

lock_status() {
  say "installed=$(lock_installed && echo yes || echo no) patched=$(lock_patched && echo yes || echo no) state=$(lock_enabled_state)"
  lock_patch_lines
  say "stock-lock=$(lock_stock_state)"
  say "patchset=$(lock_patchset_version) applied-patchset=$(lock_recorded_patchset)"
  say "sl7-lock=$(sl7lock_state) sl7-lock-current=$(sl7lock_current && echo yes || echo no)"
}

# Compare Omarchy's stock lock files with the LOCK_STOCK_VERSION hashes:
# "matches omarchy X", "differs from omarchy X (stock lock changed; recheck the overlay)",
# or "absent" when there is no stock lock plugin.
lock_stock_state() {
  local dir=${OMARCHY_PATH:-/usr/share/omarchy}/shell/plugins/lock svc lv
  [[ -f $dir/Service.qml && -f $dir/LockView.qml ]] || { printf 'absent'; return; }
  svc=$(sha256sum "$dir/Service.qml" | cut -d' ' -f1)
  lv=$(sha256sum "$dir/LockView.qml" | cut -d' ' -f1)
  if [[ $svc == "$LOCK_STOCK_SERVICE_SHA256" && $lv == "$LOCK_STOCK_LOCKVIEW_SHA256" ]]; then
    printf 'matches omarchy %s' "$LOCK_STOCK_VERSION"
  else
    printf 'differs from omarchy %s (stock lock changed; recheck the overlay)' "$LOCK_STOCK_VERSION"
  fi
}

# Changes whenever any patch file changes, so an upgrade that edits a patch is
# noticed without anyone remembering to bump a number.
lock_patchset_version() {
  local entry
  for entry in "${LOCK_PATCHES[@]}"; do
    cat -- "$SL7_LIB/lock-patch/$(lock_entry_patch "$entry")" 2>/dev/null
  done | sha256sum | cut -c1-16
}

lock_patchset_file() {
  printf '%s/omarchy-sl7-faceunlock/lock-patchset' "${XDG_STATE_HOME:-$HOME/.local/state}"
}

lock_recorded_patchset() {
  local f
  f=$(lock_patchset_file)
  if [[ -f $f ]]; then cat -- "$f"; else printf 'none'; fi
}

lock_record_patchset() {
  local f
  [[ $DRY_RUN == 1 ]] && return 0
  f=$(lock_patchset_file)
  mkdir -p -- "${f%/*}" && lock_patchset_version >"$f" 2>/dev/null || true
}

# enabled | disabled | unknown, for the plugin id $1.
lock_plugin_state() {
  local json
  command -v omarchy-plugin-list >/dev/null 2>&1 || { printf 'unknown'; return; }
  json=$(omarchy-plugin-list --json 2>/dev/null) || { printf 'unknown'; return; }
  if jq -e --arg id "$1" 'any(.[]; .id == $id and .enabled)' >/dev/null 2>&1 <<<"$json"; then
    printf 'enabled'
  else
    printf 'disabled'
  fi
}

# enabled | disabled | absent | unknown
lock_enabled_state() {
  lock_installed || { printf 'absent'; return; }
  lock_plugin_state "$LOCK_ID"
}

lock_disable_plugin() {
  command -v omarchy-plugin-disable >/dev/null 2>&1 || return 0
  omarchy-plugin-disable "$LOCK_ID" >/dev/null 2>&1 || true
}

# Apply the overlay: every patch, in order, the ones already in skipped.
# Idempotent. The patches are tried on a scratch copy of every patched file
# first and the results are swapped in atomically, so no file is ever half
# patched. On failure the stock lock is left in charge (the plugin stays or is
# made disabled) and the return code is non-zero.
lock_apply_patch() {
  local dir work entry fentry file mark patch sum target pristine marked
  local -a touched=()
  dir=$(lock_plugin_dir)
  for fentry in "${LOCK_FILES[@]}"; do
    file=$(lock_entry_patch "$fentry")
    [[ -f $dir/$file ]] || { err "$LOCK_ID is not installed (no $file)"; return 1; }
  done
  for entry in "${LOCK_PATCHES[@]}"; do
    patch=$(lock_entry_patch "$entry")
    [[ -f $SL7_LIB/lock-patch/$patch ]] || { err "patch file missing: $SL7_LIB/lock-patch/$patch"; return 1; }
  done
  if lock_patched; then
    ok "lock overlay already applied (${#LOCK_PATCHES[@]} patches)"
    lock_record_patchset
    return 0
  fi
  # A file none of whose patches is in yet is still upstream's: check its hash
  # and keep a pristine backup of it.
  work=$(mktemp -d) || { err "cannot create a scratch directory"; return 1; }
  for fentry in "${LOCK_FILES[@]}"; do
    file=$(lock_entry_patch "$fentry")
    pristine=${fentry#*|}
    marked=0
    for entry in "${LOCK_PATCHES[@]}"; do
      [[ $(lock_entry_file "$entry") == "$file" ]] && lock_patch_applied "$entry" && marked=1
    done
    if ((marked == 0)); then
      touched+=("$file")
      sum=$(sha256sum "$dir/$file" | cut -d' ' -f1)
      [[ $sum == "$pristine" ]] ||
        warn "$file differs from the version the patches were written for (upstream changed?); trying anyway"
    fi
    cp -p "$dir/$file" "$work/$file"
  done

  for entry in "${LOCK_PATCHES[@]}"; do
    patch=$(lock_entry_patch "$entry")
    target=$(lock_entry_file "$entry")
    mark=$(lock_entry_mark "$entry")
    if grep -qF -- "$mark" "$work/$target"; then
      note "$patch already applied"
      continue
    fi
    if ! patch -p1 --dry-run -s -d "$work" -i "$SL7_LIB/lock-patch/$patch" >/dev/null 2>&1 ||
      ! patch -p1 -s -d "$work" -i "$SL7_LIB/lock-patch/$patch" >/dev/null 2>&1 ||
      ! grep -qF -- "$mark" "$work/$target"; then
      rm -rf -- "$work"
      err "the overlay patch $patch does not apply to this version of $LOCK_ID"
      warn "leaving the stock Omarchy lock screen in place"
      lock_disable_plugin
      return 1
    fi
    note "$patch applies"
  done
  if [[ $DRY_RUN == 1 ]]; then
    rm -rf -- "$work"
    note "[dry-run] would patch $dir"
    return 0
  fi
  mkdir -p -- "$work/orig"
  for file in "${touched[@]}"; do
    [[ -e $dir/$file.sl7-orig ]] || cp -p "$dir/$file" "$dir/$file.sl7-orig"
  done
  for fentry in "${LOCK_FILES[@]}"; do
    file=$(lock_entry_patch "$fentry")
    cp -p "$dir/$file" "$work/orig/$file"
  done
  for fentry in "${LOCK_FILES[@]}"; do
    file=$(lock_entry_patch "$fentry")
    if ! cp -p "$work/$file" "$dir/$file.sl7-new" || ! mv -f "$dir/$file.sl7-new" "$dir/$file"; then
      lock_swap_failed "$dir" "$work"
      return 1
    fi
  done
  if ! lock_patched; then
    lock_swap_failed "$dir" "$work"
    return 1
  fi
  rm -rf -- "$work"
  lock_record_patchset
  ok "lock overlay applied (${#LOCK_PATCHES[@]} patches; face unlock goes through PAM service omarchy-lock-face)"
}

# Put every patched file back as it was before the swap.
lock_swap_failed() {
  local dir=$1 work=$2 fentry file
  for fentry in "${LOCK_FILES[@]}"; do
    file=$(lock_entry_patch "$fentry")
    cp -p "$work/orig/$file" "$dir/$file"
    rm -f -- "$dir/$file.sl7-new"
  done
  rm -rf -- "$work"
  err "patching failed; previous files restored"
  lock_disable_plugin
}

# Back to upstream's files, ready to re-patch.
lock_restore_original() {
  local dir fentry file
  dir=$(lock_plugin_dir)
  for fentry in "${LOCK_FILES[@]}"; do
    file=$(lock_entry_patch "$fentry")
    if [[ -e $dir/$file.sl7-orig ]]; then
      cp -p "$dir/$file.sl7-orig" "$dir/$file"
    elif git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
      git -C "$dir" checkout -- "$file"
    fi
  done
}

lock_install() {
  local dir head
  dir=$(lock_plugin_dir)
  command -v omarchy >/dev/null 2>&1 || { err "the omarchy command is not available"; return 1; }
  if ! lock_installed; then
    [[ $DRY_RUN == 1 ]] && {
      note "[dry-run] omarchy plugin add $LOCK_URL --yes"
      return 0
    }
    omarchy plugin add "$LOCK_URL" --yes || { err "omarchy plugin add failed"; return 1; }
  fi
  lock_installed || { err "plugin did not land in $dir"; return 1; }
  # Two lock plugins must never be enabled at once.
  if [[ $(sl7lock_state) == enabled ]]; then
    sl7lock_stock || return 1
  fi

  # Pin the audited commit; the overlay is written against it.
  if git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
    head=$(git -C "$dir" rev-parse HEAD)
    if [[ $head != "$LOCK_PIN"* ]]; then
      lock_restore_original
      git -C "$dir" -c advice.detachedHead=false checkout -q "$LOCK_PIN" 2>/dev/null ||
        warn "could not check out pinned commit $LOCK_PIN; patch may not apply"
    fi
  fi

  # Patch before enabling, so the stock lock is never replaced by an unpatched
  # fork that still wants howdy-git's compare.py.
  lock_apply_patch || return 1
  omarchy plugin enable "$LOCK_ID" || { err "omarchy plugin enable failed"; return 1; }
  ok "$LOCK_ID enabled"
  note "Do not run the plugin's own setup.sh: it installs howdy-git and python-dlib."
}

# After an Omarchy or plugin upgrade: restore upstream's file and re-apply.
lock_reapply() {
  lock_installed || { err "$LOCK_ID is not installed"; return 1; }
  lock_restore_original
  lock_apply_patch
}

# Update the plugin from upstream, then re-apply the overlay.
lock_update() {
  lock_installed || { err "$LOCK_ID is not installed"; return 1; }
  lock_restore_original
  omarchy plugin update "$LOCK_ID" || { err "omarchy plugin update failed"; return 1; }
  lock_apply_patch
}

lock_remove() {
  lock_installed || { say "$LOCK_ID is not installed"; return 0; }
  omarchy plugin remove "$LOCK_ID" || { err "omarchy plugin remove failed"; return 1; }
  ok "$LOCK_ID removed; the stock Omarchy lock screen is back"
}

# Is a session lock in force right now? Reads the live fields of
# `omarchy-shell lock status` (not the cached "locked", which the plugin now
# derives the way upstream 4.0.6 does). 0 = locked or cannot tell, 1 = certainly not locked.
# When the shell is not running there is no lock of ours to disturb.
lock_session_locked() {
  local json
  command -v omarchy-shell >/dev/null 2>&1 || return 1
  json=$(omarchy-shell lock status 2>/dev/null) || return 1
  jq -e '.requested or .sessionLocked or .secure' >/dev/null 2>&1 <<<"$json"
  case $? in
  0) return 0 ;;
  1) return 1 ;;
  *) return 0 ;; # unparsable answer from a running shell: stay out
  esac
}

# Is the session locked, as far as the compositor and the session manager can tell?
# 0 = locked or cannot tell (leave it alone), 1 = certainly not locked.
# omarchy-hyprland-session-locked exits 0 locked, 1 unlocked, 2 undetermined; 0 and 2 both
# mean leave alone. logind LockedHint is only a secondary signal (the shell may not set it).
lock_hint_locked() {
  local rc hint
  if command -v omarchy-hyprland-session-locked >/dev/null 2>&1; then
    omarchy-hyprland-session-locked >/dev/null 2>&1
    rc=$?
    [[ $rc == 1 ]] || return 0
  fi
  command -v loginctl >/dev/null 2>&1 || return 1
  hint=$(loginctl show-session "${XDG_SESSION_ID:-auto}" -p LockedHint --value 2>/dev/null) || return 0
  [[ $hint == no ]] && return 1
  [[ $hint == yes ]] && return 0
  # no readable hint: the compositor said unlocked, trust it
  command -v omarchy-hyprland-session-locked >/dev/null 2>&1 && return 1
  return 0
}

# One probe of the lock plugin IPC. 0 = the plugin is certainly gone: the shell answered
# "Target not found." or "Function not found.". Anything else (answered, timed out, shell
# not ready, not running) is inconclusive and returns 1.
lock_ipc_dead() {
  local err
  err=$(OMARCHY_SHELL_IPC_TIMEOUT=5s timeout 7 omarchy-shell lock status 2>&1 >/dev/null) && return 1
  grep -qE '^(Target not found|Function not found)\.$' <<<"$err"
}

# Wait until the shell answers a ping: every SL7_LOCK_SHELL_POLL s (3) up to
# SL7_LOCK_SHELL_MAX s (90). 0 = it answers.
lock_wait_shell() {
  local poll=${SL7_LOCK_SHELL_POLL:-3} max=${SL7_LOCK_SHELL_MAX:-90} t=0
  until timeout 3 omarchy-shell shell ping >/dev/null 2>&1; do
    (( t >= max )) && return 1
    sleep "$poll"
    t=$((t + poll))
  done
}

# Health check of the enabled lock plugin. The login hook can run before the shell is up, so
# it first waits for the shell (ping) and for the plugin scan to finish (lock_enabled_state is
# not "unknown"). Then the plugin's IPC (lock status) must be dead (the shell says Target or
# Function not found) on three probes, SL7_LOCK_HEALTH_WAIT (10) s apart; any other outcome
# is inconclusive and leaves everything alone. Then disable it (the stock lock screen
# returns) and notify. Never acts while locked or possibly locked. Every early return logs
# why. Returns 1 only when it disabled the plugin.
lock_health_check() {
  local wait=${SL7_LOCK_HEALTH_WAIT:-10} poll=${SL7_LOCK_SHELL_POLL:-3} max=${SL7_LOCK_SHELL_MAX:-90}
  local state i t=0 body
  command -v omarchy-shell >/dev/null 2>&1 || { note "health check: omarchy-shell not found; skipping"; return 0; }
  lock_wait_shell || { note "health check: the shell did not answer within ${max}s; skipping"; return 0; }
  state=$(lock_enabled_state)
  while [[ $state == unknown ]]; do
    if (( t >= max )); then
      note "health check: plugin list not readable within ${max}s; skipping"
      return 0
    fi
    sleep "$poll"
    t=$((t + poll))
    state=$(lock_enabled_state)
  done
  [[ $state == enabled ]] || { note "health check: $LOCK_ID is $state; nothing to check"; return 0; }
  for i in 1 2 3; do
    lock_ipc_dead || { note "health check: lock IPC is not confirmed dead (probe $i); leaving it alone"; return 0; }
    (( i < 3 )) && sleep "$wait"
  done
  if lock_hint_locked; then
    note "health check: lock plugin IPC is dead, but the session is (or may be) locked; leaving it alone"
    return 0
  fi
  warn "$LOCK_ID IPC is gone while the shell is up; disabling it so the stock lock screen returns"
  lock_disable_plugin
  omarchy-shell -q shell rescanPlugins >/dev/null 2>&1 || true
  if [[ $(lock_enabled_state) == disabled ]]; then
    body='Its lock plugin did not answer; the stock Omarchy lock screen is back. Run: omarchy-sl7-faceunlock lock status'
    note "health check: $LOCK_ID disabled"
  else
    body='Its lock plugin did not answer and could not be disabled. Run: omarchy-sl7-faceunlock lock status / omarchy plugin disable nate.howdy-lock'
    warn "health check: could not disable $LOCK_ID"
  fi
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -u critical -a 'Face Unlock' 'Face Unlock lock screen problem' "$body" >/dev/null 2>&1 || true
  fi
  return 1
}

# Login-time hook (omarchy-sl7-faceunlock-lock.service): when the shipped patch
# set differs from the one last applied, re-apply it. Never edits while the
# screen is locked and never touches Omarchy's own files.
lock_auto_reapply() {
  local cur
  export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}
  PATH=$PATH:$OMARCHY_PATH/bin
  sl7lock_auto || return 0
  # Howdy Lock is left alone while the SL7 lock is in charge.
  [[ $(sl7lock_state) == enabled ]] && return 0
  lock_installed || return 0
  lock_health_check || return 0
  cur=$(lock_patchset_version)
  if [[ $(lock_recorded_patchset) == "$cur" ]] && lock_patched; then
    return 0
  fi
  if lock_session_locked; then
    note "screen is locked (or the shell is not answering); the overlay is re-applied at the next login"
    return 0
  fi
  lock_reapply || return 1
  omarchy-shell -q shell rescanPlugins >/dev/null 2>&1 || true
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -a 'Face Unlock' 'Lock screen overlay updated' 'Run omarchy-restart-shell (while unlocked) to load it.' >/dev/null 2>&1 || true
  fi
}

# --- SL7 Lock Screen (qbitnaut.sl7-lock) ---------------------------------------
#
# A clone of omarchy.lock (Omarchy v4.6.1) shipped in $SL7_LIB/sl7-lock and
# copied into the user's plugin directory. Files there only change through
# sl7lock_install, which loads them in a restarted shell and puts the stock lock
# back if they do not answer.

SL7_LOCK_ID=qbitnaut.sl7-lock

sl7lock_src() {
  printf '%s/sl7-lock' "$SL7_LIB"
}

sl7lock_dir() {
  printf '%s/%s' "${SL7_PLUGIN_DIR:-$HOME/.config/omarchy/plugins}" "$SL7_LOCK_ID"
}

sl7lock_installed() {
  [[ -f $(sl7lock_dir)/Service.qml ]]
}

# Are the installed files the shipped ones?
sl7lock_current() {
  sl7lock_installed && diff -rq -- "$(sl7lock_src)" "$(sl7lock_dir)" >/dev/null 2>&1
}

# enabled | disabled | absent | unknown
sl7lock_state() {
  sl7lock_installed || { printf 'absent'; return; }
  lock_plugin_state "$SL7_LOCK_ID"
}

# Is our plugin the one answering `lock status`, with password PAM ready?
sl7lock_answers() {
  omarchy-shell lock status 2>/dev/null | jq -e '.sl7Lock == true and .passwordPam == true' >/dev/null 2>&1
}

# Poll "$@" every SL7_LOCK_SHELL_POLL s (1) up to SL7_LOCK_SHELL_MAX s (30).
sl7lock_wait_for() {
  local poll=${SL7_LOCK_SHELL_POLL:-1} max=${SL7_LOCK_SHELL_MAX:-30} t=0
  until "$@"; do
    (( t >= max )) && return 1
    sleep "$poll"
    t=$((t + (poll > 0 ? poll : 1)))
  done
}

sl7lock_listed() {
  omarchy-plugin-list --json 2>/dev/null | jq -e --arg id "$SL7_LOCK_ID" 'any(.[]; .id == $id)' >/dev/null 2>&1
}

# Copy the shipped files over the installed ones. The scratch directory starts
# with a dot so the plugin scan skips it.
# The installed copy is moved aside, not deleted, until the new one is in place.
sl7lock_copy() {
  local src dir new old
  src=$(sl7lock_src)
  dir=$(sl7lock_dir)
  new=${dir%/*}/.sl7-lock.new
  old=${dir%/*}/.sl7-lock.old
  rm -rf -- "$new" "$old"
  if mkdir -p -- "$new" && cp -- "$src"/* "$new/" && { [[ ! -e $dir ]] || mv -- "$dir" "$old"; }; then
    if mv -- "$new" "$dir"; then
      rm -rf -- "$old"
      return 0
    fi
    [[ ! -e $old ]] || mv -- "$old" "$dir"
  fi
  rm -rf -- "$new"
  err "could not copy the lock plugin to $dir"
  return 1
}

sl7lock_shell_json() {
  printf '%s/.config/omarchy/shell.json' "$HOME"
}

# Does shell.json still expect our plugin? True even when its files are gone.
sl7lock_referenced() {
  local f
  f=$(sl7lock_shell_json)
  [[ -f $f ]] && jq -e --arg id "$SL7_LOCK_ID" \
    'any(.plugins[]?; .id == $id) or ((.cloneSourceRestores // []) | index($id) != null)' "$f" >/dev/null 2>&1
}

# Last resort, with a shell that does not answer: hand the lock back in
# shell.json. A copy of the file is kept beside it.
sl7lock_edit_shell_json() {
  local f out
  f=$(sl7lock_shell_json)
  [[ -f $f ]] || return 1
  out=$(jq --arg a "$SL7_LOCK_ID" --arg b "$LOCK_ID" '
      if .plugins then .plugins |= map(select(.id != $a and .id != $b)) else . end
      | if .disabledPlugins then .disabledPlugins |= map(select(. != "omarchy.lock")) else . end
      | if .cloneSourceRestores then .cloneSourceRestores |= map(select(. != $a and . != $b)) else . end
    ' "$f") || return 1
  cp -p -- "$f" "$f.sl7-bak" && printf '%s\n' "$out" >"$f"
}

# Back to Omarchy's own lock screen, from either plugin. Works while locked, as
# a rescue from a TTY: enabling omarchy.lock swaps the clone out in one step, and
# the stock lock then takes over the lock the compositor still holds.
sl7lock_stock() {
  local restored=0
  export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}
  if [[ $DRY_RUN == 1 ]]; then
    note "[dry-run] would disable $SL7_LOCK_ID and $LOCK_ID and enable omarchy.lock"
    return 0
  fi
  if lock_session_locked; then
    warn "the screen is locked: the stock lock screen takes it over; unlock with your password"
  fi
  # Enable first: there is never a moment with no lock plugin enabled. The
  # disables only clear what a second clone would leave behind.
  if command -v omarchy-plugin-enable >/dev/null 2>&1 &&
    omarchy-plugin-enable omarchy.lock >/dev/null 2>&1; then
    restored=1
    omarchy-plugin-disable "$SL7_LOCK_ID" >/dev/null 2>&1 || true
    lock_installed && lock_disable_plugin
  fi
  if ((!restored)); then
    sl7lock_edit_shell_json || {
      err "could not restore the stock lock. Remove omarchy.lock from disabledPlugins in ~/.config/omarchy/shell.json, then run omarchy-restart-shell"
      return 1
    }
    warn "the shell did not take the change; edited ~/.config/omarchy/shell.json instead"
    if command -v omarchy-restart-shell >/dev/null 2>&1; then
      omarchy-restart-shell >/dev/null 2>&1 || warn "run omarchy-restart-shell"
    fi
  fi
  ok "the stock Omarchy lock screen is back"
}

sl7lock_install() {
  local src c
  src=$(sl7lock_src)
  export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}
  [[ -f $src/Service.qml && -f $src/manifest.json ]] || { err "lock plugin files missing: $src"; return 1; }
  if [[ $DRY_RUN == 1 ]]; then
    note "[dry-run] would copy $src to $(sl7lock_dir), enable it and restart the shell"
    return 0
  fi
  for c in omarchy-shell omarchy-plugin-list omarchy-plugin-enable omarchy-plugin-disable omarchy-restart-shell; do
    command -v "$c" >/dev/null 2>&1 || { err "$c is not available"; return 1; }
  done
  if lock_session_locked || lock_hint_locked; then
    err "the screen is (or may be) locked; run this from an unlocked session"
    return 1
  fi
  [[ $(lock_stock_state) == matches* ]] ||
    warn "Omarchy's stock lock differs from the version this plugin was cloned from ($LOCK_STOCK_VERSION); watch the checks below"

  if ! sl7lock_copy; then
    sl7lock_stock
    return 1
  fi
  # Howdy Lock goes first: disabling it hands omarchy.lock back, so ours then
  # records that it has to restore it.
  if [[ $(lock_enabled_state) == enabled ]]; then
    lock_disable_plugin
    [[ $(lock_enabled_state) == disabled ]] || { err "could not disable $LOCK_ID"; sl7lock_stock; return 1; }
  fi
  omarchy-shell -q shell rescanPlugins >/dev/null 2>&1 || true
  if ! sl7lock_wait_for sl7lock_listed || ! omarchy-plugin-enable "$SL7_LOCK_ID" >/dev/null; then
    err "could not enable $SL7_LOCK_ID"
    sl7lock_stock
    return 1
  fi
  # A cold load is what the next login does, so that is what gets verified.
  omarchy-restart-shell >/dev/null 2>&1 || true
  if ! sl7lock_wait_for sl7lock_answers; then
    err "$SL7_LOCK_ID did not load; restoring the stock lock screen"
    sl7lock_stock
    omarchy-restart-shell >/dev/null 2>&1 || true
    return 1
  fi
  ok "$SL7_LOCK_ID enabled and answering"
  note "Look at it before you lock:  omarchy-shell lock preview   (click to close)"
  note "Way back:  omarchy-sl7-faceunlock lock stock"
}

sl7lock_remove() {
  if [[ $(sl7lock_state) != disabled && $(sl7lock_state) != absent ]]; then
    sl7lock_stock || return 1
  fi
  [[ $DRY_RUN == 1 ]] && { note "[dry-run] would remove $(sl7lock_dir)"; return 0; }
  rm -rf -- "$(sl7lock_dir)"
  command -v omarchy-shell >/dev/null 2>&1 && omarchy-shell -q shell rescanPlugins >/dev/null 2>&1
  ok "$SL7_LOCK_ID removed"
}

# Same rules as lock_health_check: act only when the lock IPC is confirmed dead
# three times and the session is not locked. A plugin that failed to load has
# left the stock lock disabled, so that is what gets restored. Returns 1 only
# when it acted.
sl7lock_health_check() {
  local wait=${SL7_LOCK_HEALTH_WAIT:-10} i
  command -v omarchy-shell >/dev/null 2>&1 || return 0
  lock_wait_shell || { note "health check: the shell did not answer; skipping"; return 0; }
  # A plugin that did not load, or whose files are gone, can be out of the list
  # while omarchy.lock stays disabled; shell.json still names it then.
  [[ $(sl7lock_state) == enabled ]] || sl7lock_referenced || return 0
  for i in 1 2 3; do
    lock_ipc_dead || return 0
    (( i < 3 )) && sleep "$wait"
  done
  if lock_hint_locked; then
    note "health check: lock IPC is dead, but the session is (or may be) locked; leaving it alone"
    return 0
  fi
  warn "$SL7_LOCK_ID does not answer while the shell is up; restoring the stock lock screen"
  if sl7lock_stock; then
    i='Its lock plugin did not answer; the stock Omarchy lock screen is back. Run: omarchy-sl7-faceunlock lock status'
  else
    i='Its lock plugin did not answer and the stock one could not be restored. Run: omarchy plugin enable omarchy.lock'
  fi
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -u critical -a 'Face Unlock' 'SL7 lock screen problem' "$i" >/dev/null 2>&1 || true
  fi
  return 1
}

# Login hook for our plugin: health check, then only say that an update is
# waiting. Nothing new is loaded without the checks in sl7lock_install.
sl7lock_auto() {
  sl7lock_installed || sl7lock_referenced || return 0
  sl7lock_health_check || return 1
  if [[ $(sl7lock_state) == enabled ]] && ! sl7lock_current; then
    note "SL7 lock screen update waiting: omarchy-sl7-faceunlock lock sl7"
    command -v notify-send >/dev/null 2>&1 &&
      notify-send -a 'Face Unlock' 'SL7 lock screen update' 'Run: omarchy-sl7-faceunlock lock sl7' >/dev/null 2>&1
  fi
  return 0
}
