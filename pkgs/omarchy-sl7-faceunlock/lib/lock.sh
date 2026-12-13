# shellcheck shell=bash
# omarchy-sl7-faceunlock: the lock screen. qbitnaut.sl7-lock (shipped in
# lib/sl7-lock) is the only one the package installs; this file also holds the
# way back to Omarchy's stock lock and the login hook.
#
# Releases up to pkgrel 14 also patched nate8199's Howdy Lock
# (nate.howdy-lock). That is no longer maintained: the login hook hands a
# machine that still uses it back to the stock lock (lock_legacy_retire). The
# user's copy of that plugin is never deleted.

SL7_LOCK_ID=qbitnaut.sl7-lock
LEGACY_LOCK_ID=nate.howdy-lock

# sha256 of Omarchy's own stock lock plugin files (omarchy.lock) at the v4.6.0 tag
# (stable omarchy 4.6.0-1), to report that the stock lock has changed since.
# Informational only: nothing is edited because of it. tests/sl7-lock-compat.sh
# checks our clone's dependencies against an Omarchy checkout.
LOCK_STOCK_VERSION=4.6.0
LOCK_STOCK_SERVICE_SHA256=62ee28db8469fe7e57d0b2f950077c483778416402a2ff0d2c06c3c8bf06fe3c
LOCK_STOCK_LOCKVIEW_SHA256=24b0833d34db9e6b21dc83460c31ddd011f7ac7ae2ddf8257d03e641bfb929bd

lock_status() {
  say "sl7-lock=$(sl7lock_state) sl7-lock-current=$(sl7lock_current && echo yes || echo no)"
  say "legacy-lock=$(lock_legacy_state)"
  say "stock-lock=$(lock_stock_state)"
}

# Compare Omarchy's stock lock files with the LOCK_STOCK_VERSION hashes:
# "matches omarchy X", "differs from omarchy X (stock lock changed; recheck the SL7 lock)",
# or "absent" when there is no stock lock plugin.
lock_stock_state() {
  local dir=${OMARCHY_PATH:-/usr/share/omarchy}/shell/plugins/lock svc lv
  [[ -f $dir/Service.qml && -f $dir/LockView.qml ]] || { printf 'absent'; return; }
  svc=$(sha256sum "$dir/Service.qml" | cut -d' ' -f1)
  lv=$(sha256sum "$dir/LockView.qml" | cut -d' ' -f1)
  if [[ $svc == "$LOCK_STOCK_SERVICE_SHA256" && $lv == "$LOCK_STOCK_LOCKVIEW_SHA256" ]]; then
    printf 'matches omarchy %s' "$LOCK_STOCK_VERSION"
  else
    printf 'differs from omarchy %s (stock lock changed; recheck the SL7 lock)' "$LOCK_STOCK_VERSION"
  fi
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

# Is a session lock in force right now? Reads the live fields of
# `omarchy-shell lock status` (not the derived "locked"). 0 = locked or cannot tell, 1 = certainly not locked.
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

# --- the old Howdy Lock (nate.howdy-lock) ---------------------------------------

lock_legacy_dir() {
  printf '%s/%s' "${SL7_PLUGIN_DIR:-$HOME/.config/omarchy/plugins}" "$LEGACY_LOCK_ID"
}

# enabled | disabled | absent | unknown
lock_legacy_state() {
  [[ -d $(lock_legacy_dir) ]] || { printf 'absent'; return; }
  lock_plugin_state "$LEGACY_LOCK_ID"
}

lock_unreferenced() {
  ! lock_referenced "$1"
}

# Is some lock plugin answering, with password PAM ready?
lock_answers() {
  omarchy-shell lock status 2>/dev/null | jq -e '.passwordPam == true' >/dev/null 2>&1
}

lock_notify() { # urgency, body
  command -v notify-send >/dev/null 2>&1 || return 0
  notify-send -u "$1" -a 'Face Unlock' 'Lock screen changed' "$2" >/dev/null 2>&1 || true
}

# A machine upgraded from the Howdy Lock releases: nothing patches or watches
# that plugin any more, so hand the lock back to Omarchy. Acts only when it is
# enabled (shell.json names it, even with its files gone) and only when the
# session is certainly unlocked; otherwise it is left as it is and the next
# login tries again. Its directory stays. Returns 1 when the hand-back failed.
lock_legacy_retire() {
  local dir
  dir=$(lock_legacy_dir)
  [[ -d $dir ]] || lock_referenced "$LEGACY_LOCK_ID" || return 0
  command -v omarchy-shell >/dev/null 2>&1 || return 0
  lock_wait_shell || { note "$LEGACY_LOCK_ID: the shell did not answer; trying again at the next login"; return 0; }
  if ! lock_referenced "$LEGACY_LOCK_ID"; then
    [[ $(lock_legacy_state) == enabled ]] || return 0
  elif [[ $(lock_legacy_state) != enabled ]] &&
    { [[ $(sl7lock_state) == enabled ]] || lock_referenced "$SL7_LOCK_ID"; }; then
    # A leftover entry only, if our lock is in charge. The shell may still be
    # loading it, so give it time to answer.
    ! sl7lock_wait_for sl7lock_answers || return 0
  fi
  if lock_session_locked || lock_hint_locked; then
    note "$LEGACY_LOCK_ID: the session is (or may be) locked; trying again at the next login"
    return 0
  fi
  if [[ $DRY_RUN == 1 ]]; then
    note "[dry-run] would hand the lock from $LEGACY_LOCK_ID back to omarchy.lock"
    return 0
  fi
  if ! sl7lock_stock; then
    lock_notify critical 'Howdy Lock is no longer supported and the stock lock screen could not be restored. Run: omarchy plugin enable omarchy.lock'
    return 1
  fi
  # shell.json still naming it (files gone or unreadable) is cleared by hand.
  sl7lock_wait_for lock_unreferenced "$LEGACY_LOCK_ID" || sl7lock_edit_shell_json || true
  # A cold load is what the next login does, so that is what gets verified.
  command -v omarchy-restart-shell >/dev/null 2>&1 && { omarchy-restart-shell >/dev/null 2>&1 || true; }
  if ! sl7lock_wait_for lock_answers; then
    err "the stock lock screen does not answer"
    lock_notify critical 'Howdy Lock was switched off but the stock lock screen does not answer yet. Run: omarchy-restart-shell, then omarchy-shell lock status'
    return 1
  fi
  local body='Howdy Lock is no longer supported, so this is the Omarchy lock screen again. For face unlock: omarchy-sl7-faceunlock lock sl7'
  [[ -d $dir ]] && body+=". The old plugin was not deleted; to delete it: omarchy plugin remove $LEGACY_LOCK_ID"
  note "$body"
  lock_notify normal "$body"
}

# Login hook (omarchy-sl7-faceunlock-lock.service): retire Howdy Lock, then the
# health check of our plugin. Never touches Omarchy's own files.
lock_auto() {
  local rc=0
  export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}
  PATH=$PATH:$OMARCHY_PATH/bin
  lock_legacy_retire || rc=1
  sl7lock_auto || true
  return $rc
}

# --- SL7 Lock Screen (qbitnaut.sl7-lock) ----------------------------------------
#
# A clone of omarchy.lock (Omarchy v4.6.1) shipped in $SL7_LIB/sl7-lock and
# copied into the user's plugin directory. Files there only change through
# sl7lock_install, which loads them in a restarted shell and puts the stock lock
# back if they do not answer.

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

# Does shell.json still expect plugin $1? True even when its files are gone.
lock_referenced() {
  local f
  f=$(sl7lock_shell_json)
  [[ -f $f ]] && jq -e --arg id "$1" \
    'any(.plugins[]?; .id == $id) or ((.cloneSourceRestores // []) | index($id) != null)' "$f" >/dev/null 2>&1
}

# Last resort, with a shell that does not answer: hand the lock back in
# shell.json. A copy of the file is kept beside it.
sl7lock_edit_shell_json() {
  local f out
  f=$(sl7lock_shell_json)
  [[ -f $f ]] || return 1
  out=$(jq --arg a "$SL7_LOCK_ID" --arg b "$LEGACY_LOCK_ID" '
      if .plugins then .plugins |= map(select(.id != $a and .id != $b)) else . end
      | if .disabledPlugins then .disabledPlugins |= map(select(. != "omarchy.lock")) else . end
      | if .cloneSourceRestores then .cloneSourceRestores |= map(select(. != $a and . != $b)) else . end
    ' "$f") || return 1
  cp -p -- "$f" "$f.sl7-bak" && printf '%s\n' "$out" >"$f"
}

# A Lock Screen Settings window is a second quickshell, and while one runs no
# lock screen can retake a stranded lock (see omarchy-sl7-lock-settings). It
# closes itself on a lock; the rescue paths close it too, in case it is hung.
lock_close_settings() {
  local pat='^quickshell -n -p .*/omarchy-sl7-lock-settings$' i
  pkill -u "$UID" -f -- "$pat" 2>/dev/null || return 0
  for i in 1 2 3 4 5; do
    pgrep -u "$UID" -f -- "$pat" >/dev/null 2>&1 || return 0
    sleep 0.2
  done
  pkill -KILL -u "$UID" -f -- "$pat" 2>/dev/null || true
}

# Back to Omarchy's own lock screen, from either plugin. Works while locked, as
# a rescue from a TTY: enabling omarchy.lock swaps the clone out in one step, and
# the stock lock then takes over the lock the compositor still holds.
sl7lock_stock() {
  local restored=0
  export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}
  if [[ $DRY_RUN == 1 ]]; then
    note "[dry-run] would disable $SL7_LOCK_ID and $LEGACY_LOCK_ID and enable omarchy.lock"
    return 0
  fi
  lock_close_settings
  if lock_session_locked; then
    warn "the screen is locked: the stock lock screen takes it over; unlock with your password"
  fi
  # Enable first: there is never a moment with no lock plugin enabled. The
  # disables only clear what a second clone would leave behind.
  if command -v omarchy-plugin-enable >/dev/null 2>&1 &&
    omarchy-plugin-enable omarchy.lock >/dev/null 2>&1; then
    restored=1
    omarchy-plugin-disable "$SL7_LOCK_ID" >/dev/null 2>&1 || true
    [[ ! -d $(lock_legacy_dir) ]] || omarchy-plugin-disable "$LEGACY_LOCK_ID" >/dev/null 2>&1 || true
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
  # An old Howdy Lock goes first: disabling it hands omarchy.lock back, so ours
  # then records that it has to restore it.
  if [[ $(lock_legacy_state) == enabled ]]; then
    omarchy-plugin-disable "$LEGACY_LOCK_ID" >/dev/null 2>&1 || true
    [[ $(lock_legacy_state) == disabled ]] || { err "could not disable $LEGACY_LOCK_ID"; sl7lock_stock; return 1; }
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

# The login hook can run before the shell is up, so it waits for it first. Act
# only when the lock IPC is confirmed dead three times, SL7_LOCK_HEALTH_WAIT (10)
# s apart, and the session is not locked. A plugin that failed to load has left
# the stock lock disabled, so that is what gets restored. Returns 1 only when it
# acted.
sl7lock_health_check() {
  local wait=${SL7_LOCK_HEALTH_WAIT:-10} i
  command -v omarchy-shell >/dev/null 2>&1 || return 0
  lock_wait_shell || { note "health check: the shell did not answer; skipping"; return 0; }
  # A plugin that did not load, or whose files are gone, can be out of the list
  # while omarchy.lock stays disabled; shell.json still names it then.
  [[ $(sl7lock_state) == enabled ]] || lock_referenced "$SL7_LOCK_ID" || return 0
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

# At login: health check, then only say that an update is
# waiting. Nothing new is loaded without the checks in sl7lock_install.
sl7lock_auto() {
  sl7lock_installed || lock_referenced "$SL7_LOCK_ID" || return 0
  sl7lock_health_check || return 1
  if [[ $(sl7lock_state) == enabled ]] && ! sl7lock_current; then
    note "SL7 lock screen update waiting: omarchy-sl7-faceunlock lock sl7"
    command -v notify-send >/dev/null 2>&1 &&
      notify-send -a 'Face Unlock' 'SL7 lock screen update' 'Run: omarchy-sl7-faceunlock lock sl7' >/dev/null 2>&1
  fi
  return 0
}
