#!/system/bin/sh
# byd-full-setup.sh - BYD: install AZ Drive store apps + microG, then post-install setup
# (same file as byd-post-install.sh)
# POSIX sh for Android /system/bin/sh + toybox. No awk, no arrays.
# Usage:  sh /data/local/tmp/byd-post-install.sh
# Options (environment): SKIP_AUTOSTART=1  skip step 5
#                        DRYRUN=1         print taps instead of tapping
#                        SKIP_INSTALL=1   skip phase 1 (apps already installed)

UI=/data/local/tmp/ui.xml
NODES=/data/local/tmp/ui_nodes.txt
CHK=/data/local/tmp/ui_chk.txt
LOG=/data/local/tmp/byd-post-install.log

PKG_MM=cc.omycar.magicmanager
PKG_MS=cc.omycar.magicsentry
PKG_XEQ=com.frack.xeq

U=$(am get-current-user 2>/dev/null | tr -cd '0-9')
[ -z "$U" ] && U=0

WARN=0
log() { echo "$*"; echo "$*" >> "$LOG" 2>/dev/null; }
warn() { WARN=$((WARN+1)); log "   !! $*"; }
have() { pm list packages --user "$U" 2>/dev/null | grep -q "^package:$1\$" || pm list packages 2>/dev/null | grep -q "^package:$1\$"; }
nap() { sleep "$1"; }

: > "$LOG" 2>/dev/null
log "BYD full setup (user $U)"

# ---------------------------------------------------------------- UI helpers
dump() {
  rm -f "$UI" "$NODES"
  uiautomator dump "$UI" >/dev/null 2>&1
  [ -s "$UI" ] || { nap 1; uiautomator dump "$UI" >/dev/null 2>&1; }
  [ -s "$UI" ] || return 1
  sed 's/<node/\
<node/g' "$UI" > "$NODES" 2>/dev/null
  [ -s "$NODES" ]
}

screen_wh() {
  SZ=$(wm size 2>/dev/null | sed 's/.*: *//' | tail -n1)
  SW=$(echo "$SZ" | cut -dx -f1 | tr -cd '0-9')
  SH=$(echo "$SZ" | cut -dx -f2 | tr -cd '0-9')
  [ -z "$SW" ] && SW=1920
  [ -z "$SH" ] && SH=1080
  if [ "$SW" -lt "$SH" ]; then T=$SW; SW=$SH; SH=$T; fi
}

bounds_of() { # $1 node line -> BX BY center
  B=$(echo "$1" | grep -o 'bounds="\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]"' | head -n1)
  [ -z "$B" ] && return 1
  set -- $(echo "$B" | tr -c '0-9' ' ')
  [ $# -lt 4 ] && return 1
  [ "$3" -le "$1" ] && return 1
  BX=$(( ($1 + $3) / 2 )); BY=$(( ($2 + $4) / 2 ))
  return 0
}

# find_text MODE TEXT...   MODE = exact | contains ; result in LINE
find_text() {
  MODE=$1; shift
  LINE=""
  for T in "$@"; do
    if [ "$MODE" = exact ]; then
      LINE=$(grep -F " text=\"$T\"" "$NODES" | head -n1)
      [ -z "$LINE" ] && LINE=$(grep -F " content-desc=\"$T\"" "$NODES" | head -n1)
    else
      LINE=$(grep -F "$T" "$NODES" | grep '<node' | head -n1)
    fi
    [ -n "$LINE" ] && return 0
  done
  return 1
}

find_id() { LINE=$(grep -F "resource-id=\"$1\"" "$NODES" | head -n1); [ -n "$LINE" ]; }

tap_xy() {
  if [ -n "$DRYRUN" ]; then log "   (dry) tap $1 $2"; return 0; fi
  input tap "$1" "$2" >/dev/null 2>&1
  nap 1
}
tap_found() { bounds_of "$LINE" || return 1; tap_xy "$BX" "$BY"; }

tap_text() { dump || return 1; find_text "$@" || return 1; tap_found; }

swipe_up() {
  screen_wh
  input swipe $((SW/2)) $((SH*72/100)) $((SW/2)) $((SH*30/100)) 400 >/dev/null 2>&1
  nap 1
}
swipe_down() {
  screen_wh
  input swipe $((SW/2)) $((SH*30/100)) $((SW/2)) $((SH*72/100)) 400 >/dev/null 2>&1
  nap 1
}
swipe_left() {
  screen_wh
  input swipe $((SW*80/100)) $((SH/2)) $((SW*20/100)) $((SH/2)) 300 >/dev/null 2>&1
  nap 1
}

SCROLL_MAX=8
scroll_find() { # MODE TEXT...
  dump && find_text "$@" && return 0
  I=0
  while [ $I -lt $SCROLL_MAX ]; do
    swipe_up; I=$((I+1))
    dump && find_text "$@" && return 0
  done
  I=0
  while [ $I -lt $((SCROLL_MAX + 2)) ]; do
    swipe_down; I=$((I+1))
    dump && find_text "$@" && return 0
  done
  return 1
}

# popup_pass LIST...  one dump: tap the first matching popup button (exact text, or android:id/button1 if "@button1" in list)
# returns 0 if something was tapped
popup_pass() {
  dump || return 1
  for T in "$@"; do
    if [ "$T" = "@button1" ]; then
      if find_id "android:id/button1"; then tap_found; return 0; fi
    elif [ "$T" = "@perm_allow" ]; then
      LINE=$(grep -F 'resource-id="com.android.permissioncontroller:id/permission_allow' "$NODES" | head -n1)
      [ -z "$LINE" ] && LINE=$(grep -F 'resource-id="com.android.packageinstaller:id/permission_allow' "$NODES" | head -n1)
      if [ -n "$LINE" ]; then tap_found; return 0; fi
    else
      if find_text exact "$T"; then tap_found; return 0; fi
    fi
  done
  return 1
}

# dismiss_popups ROUNDS LIST...  keep tapping popups until none is found (or ROUNDS reached)
dismiss_popups() {
  ROUNDS=$1; shift
  HIT=0; N=0
  while [ $N -lt "$ROUNDS" ]; do
    N=$((N+1))
    if popup_pass "$@"; then HIT=$((HIT+1)); nap 1; else break; fi
  done
  [ $HIT -gt 0 ] && log "   dismissed $HIT popup(s)"
  return 0
}

grant_perm() { # $1 pkg $2 perm
  pm grant --user "$U" "$1" "$2" >/dev/null 2>&1 || pm grant "$1" "$2" >/dev/null 2>&1
}

# checkable control on the same row as Y=RCLY -> CLINE
row_control() {
  RCLY=$1
  CLINE=""
  BEST=99999
  screen_wh
  grep 'checkable="true"' "$NODES" > "$CHK" 2>/dev/null
  while IFS= read -r C; do
    bounds_of "$C" || continue
    D=$((BY - RCLY)); [ $D -lt 0 ] && D=$((0 - D))
    if [ $D -lt $BEST ]; then BEST=$D; CLINE=$C; fi
  done < "$CHK"
  rm -f "$CHK"
  [ -n "$CLINE" ] || return 1
  TOL=$((SH/14)); [ $TOL -lt 40 ] && TOL=40
  [ $BEST -le $TOL ] || { CLINE=""; return 1; }
  return 0
}

is_checked() { echo "$1" | grep -q ' checked="true"'; }

# set_row WANT MODE LABEL...    idempotent: only taps when state differs
set_row() {
  WANT=$1; FMODE=$2; shift 2
  screen_wh
  scroll_find "$FMODE" "$@" || { warn "not found: $1"; return 1; }
  bounds_of "$LINE" || return 1
  LBLY=$BY
  if row_control "$LBLY"; then
    if is_checked "$CLINE"; then CUR=true; else CUR=false; fi
    if [ "$CUR" = "$WANT" ]; then log "   ok (already $WANT): $1"; return 0; fi
    bounds_of "$CLINE" || return 1
    tap_xy "$BX" "$BY"
  else
    warn "no switch state readable for: $1 (skipped to avoid flipping it)"
    return 1
  fi
  nap 1
  dump
  if find_text "$FMODE" "$@" && bounds_of "$LINE" && row_control "$BY"; then
    if is_checked "$CLINE"; then CUR=true; else CUR=false; fi
    if [ "$CUR" = "$WANT" ]; then log "   set $WANT: $1"; return 0; fi
    warn "could not set $WANT: $1 (still $CUR)"; return 1
  fi
  log "   tapped -> $WANT (unverified): $1"
  return 0
}

confirm_dialog() {
  nap 1
  dump || return 0
  if find_text exact "确认" "確認" "Confirm" "CONFIRM" "OK" "确定" "אישור"; then tap_found; fi
}

launch() { # $1 pkg  (multi-user safe: user 0 and user 10)
  LP=$1
  for PERM in android.permission.ACCESS_FINE_LOCATION android.permission.ACCESS_COARSE_LOCATION android.permission.READ_EXTERNAL_STORAGE android.permission.WRITE_EXTERNAL_STORAGE android.permission.POST_NOTIFICATIONS; do
    grant_perm "$LP" "$PERM"
  done
  ACT=$(cmd package resolve-activity --brief --user "$U" -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$LP" 2>/dev/null | tr -d '\r' | grep '/' | tail -n1 | tr -d ' ')
  case "$ACT" in *.*) ;; *) ACT="" ;; esac
  if [ "$U" = 0 ]; then
    monkey -p "$LP" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
    if [ -n "$ACT" ]; then nap 2; cur_pkg_is "$LP" || am start -n "$ACT" >/dev/null 2>&1; fi
  else
    if [ -n "$ACT" ]; then
      am start --user "$U" -n "$ACT" >/dev/null 2>&1
    else
      am start --user "$U" -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -p "$LP" >/dev/null 2>&1 || warn "could not launch $LP for user $U"
    fi
  fi
  nap 4
}

# cur_pkg_is PKG -> 0 if PKG is on screen (foreground)
cur_pkg_is() {
  dumpsys window 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp' | grep -q "$1"
}

back() { input keyevent 4 >/dev/null 2>&1; nap 2; }

# ================================================================ [1/5]
log "[1/5] Install apps from AZ Drive store"
TMPD=/data/local/tmp
RAW=https://raw.githubusercontent.com/guyazran95-del/-azrancontrol-releases/main/store
REL=https://github.com/guyazran95-del/-azrancontrol-releases/releases/download/store
ABI=$(getprop ro.product.cpu.abilist 2>/dev/null)
case "$ABI" in *arm64*|*x86_64*) IS64=1 ;; *) IS64=0 ;; esac
log "   ABI: ${ABI:-unknown} (64-bit: $IS64)"
INSTALLED=0; SKIPPED=0; FAILED=0

fetch() { # $1 url $2 out -> 0 if downloaded a real file
  rm -f "$2"
  curl -sL "$1" -o "$2" 2>/dev/null
  [ -s "$2" ] || return 1
  SZ=$(wc -c < "$2" | tr -cd '0-9')
  [ "${SZ:-0}" -gt 1000 ] || return 1
  return 0
}

# download_app URL -> $TMPD/az_app.apk (joins .001/.002/... parts)
download_app() {
  OUT=$TMPD/az_app.apk
  rm -f "$OUT" "$TMPD"/az_part.*
  case "$1" in
    *.001)
      BASE=${1%.001}
      N=1
      while [ $N -le 9 ]; do
        PN=$(printf '%03d' $N)
        if fetch "$BASE.$PN" "$TMPD/az_part.$PN"; then
          cat "$TMPD/az_part.$PN" >> "$OUT"
          rm -f "$TMPD/az_part.$PN"
        else
          rm -f "$TMPD/az_part.$PN"
          [ $N -eq 1 ] && return 1
          break
        fi
        N=$((N+1))
      done
      ;;
    *) fetch "$1" "$OUT" || return 1 ;;
  esac
  # must be a zip/apk
  head -c 2 "$OUT" | grep -q 'PK' || return 1
  return 0
}

# install_app NAME PKG URL
install_app() {
  NAME=$1; PKG=$2; URL=$3
  if pm list packages --user "$U" 2>/dev/null | grep -qx "package:$PKG"; then
    log "   SKIP (already installed): $NAME [$PKG]"
    [ "$PKG" = app.revanced.android.gms ] && log "   kept the existing microG as-is (not replaced), so its logins stay"
    SKIPPED=$((SKIPPED+1))
    return 0
  fi
  if pm list packages 2>/dev/null | grep -qx "package:$PKG"; then
    # installed for another user only -> enable it for this user
    cmd package install-existing --user "$U" "$PKG" >/dev/null 2>&1
    if pm list packages --user "$U" 2>/dev/null | grep -qx "package:$PKG"; then
      log "   enabled for user $U (already installed): $NAME [$PKG]"
      INSTALLED=$((INSTALLED+1)); return 0
    fi
  fi
  log "   downloading $NAME ..."
  if ! download_app "$URL"; then
    warn "download failed: $NAME"
    FAILED=$((FAILED+1)); rm -f "$TMPD/az_app.apk"
    return 1
  fi
  if [ "$U" != 0 ]; then
    RES=$(pm install -r --user "$U" "$TMPD/az_app.apk" 2>&1)
  else
    RES=$(pm install -r "$TMPD/az_app.apk" 2>&1)
  fi
  if ! echo "$RES" | grep -q Success; then
    RES2=$(pm install -r "$TMPD/az_app.apk" 2>&1)
    echo "$RES2" | grep -q Success && RES=$RES2
  fi
  rm -f "$TMPD/az_app.apk"
  if echo "$RES" | grep -q Success; then
    if [ "$U" != 0 ] && ! pm list packages --user "$U" 2>/dev/null | grep -q "^package:$PKG\$"; then
      cmd package install-existing --user "$U" "$PKG" >/dev/null 2>&1
    fi
    log "   installed: $NAME [$PKG]"
    INSTALLED=$((INSTALLED+1))
    return 0
  fi
  warn "install failed: $NAME -> $(echo "$RES" | tr '\n' ' ')"
  FAILED=$((FAILED+1))
  return 1
}

if [ -n "$SKIP_INSTALL" ]; then
  log "   skipped (SKIP_INSTALL)"
else
  # microG FIRST, before YouTube ReVanced
  # MicroG RE 7.6.2 (universal). If any app.revanced.android.gms is already installed it is KEPT (skip), so existing logins are not touched.
  install_app "MicroG RE 7.6.2" app.revanced.android.gms "$RAW/MicroG-RE-7.6.2.apk.001"
  install_app "Aptoide" cm.aptoide.pt "$RAW/Aptoide-9.22.5.3.apk"
  install_app "Aurora Store" com.aurora.store "$RAW/AuroraStore.apk"
  install_app "BYD ADB Rescue" de.tozzi.bydadbkeeperdiag "$RAW/BYD-ADB-Rescue-1.4.0-modern.apk"
  if [ "$IS64" = 1 ]; then
    install_app "Gboard Sealion 5 / C-Lion 5 (64-bit)" com.google.android.inputmethod.latin "$RAW/Gboard-18.5.10-arm64.apk"
  else
    log "   32-bit car: installing regular Gboard instead of the 64-bit build"
    install_app "Gboard" com.google.android.inputmethod.latin "$RAW/Gboard-18.5.10.apk"
  fi
  install_app "Electro" br.com.rory.electro "$RAW/Electro-1.16.1.apk"
  install_app "Magic Manager" cc.omycar.magicmanager "$RAW/Magic-Manager-2.8.01.apk"
  install_app "Magic Sentry" cc.omycar.magicsentry "$RAW/Magic-Sentry-2.8.03.apk"
  install_app "Google" com.google.android.googlequicksearchbox "$REL/Google-16.50.55.apk"
  install_app "MediaBox HD" com.box.iceage.plus "$RAW/MediaBox-HD-1.0.76.apk"
  install_app "NewPipe" org.schabi.newpipe "$RAW/NewPipe-0.29.3.apk"
  install_app "Overdrive" com.overdrive.app "$RAW/Overdrive-70.3.2.apk.001"
  install_app "ReVanced Manager Plus" com.revanced.net.revancedmanager "$RAW/ReVanced-Manager-Plus-3.6.25.apk"
  install_app "XEQ Equalizer" com.frack.xeq "$RAW/XEQ-Equalizer-25.16.0.apk"
  install_app "Waze" com.waze "$RAW/Waze-4.102.0.2.apk"
  install_app "Televizo" com.ottplay.ottplay "$RAW/Televizo-1.9.4.0.apk"
  install_app "Telegram" org.telegram.messenger.web "$RAW/Telegram-12.2.10.apk"
  install_app "YouTube ReVanced" app.revanced.android.youtube "$REL/default.apk"
  case "$ABI" in
    *arm64*) install_app "YouTube Morphe 21.35.448 (arm64)" app.morphe.android.youtube "$RAW/YouTube-Morphe-21.35.448-arm64.apk.001" ;;
    *) log "   SKIP YouTube Morphe: arm64-v8a only, this car is 32-bit (${ABI:-unknown ABI})" ;;
  esac
  log "   install summary: installed=$INSTALLED skipped=$SKIPPED failed=$FAILED"
  rm -f "$TMPD/az_app.apk" "$TMPD"/az_part.*
fi

# ================================================================ [2/5]
log "[2/5] microG + background / battery-optimization whitelist"
BG_PKGS="app.revanced.android.gms com.mgoogle.android.gms com.aurora.store com.google.android.inputmethod.latin com.frack.xeq cc.omycar.magicmanager cc.omycar.magicsentry com.azrancontrol.app com.overdrive.app app.revanced.android.youtube app.morphe.android.youtube app.revanced.android.apps.youtube.music app.morphe.android.apps.youtube.music com.google.android.apps.youtube.music com.waze com.ottplay.ottplay br.com.rory.electro org.schabi.newpipe com.whatsapp org.telegram.messenger.web com.box.iceage.plus de.tozzi.bydadbkeeperdiag cm.aptoide.pt com.revanced.net.revancedmanager io.github.muntashirakon.AppManager"
for P in $BG_PKGS; do
  have "$P" || continue
  dumpsys deviceidle whitelist +"$P" >/dev/null 2>&1
  cmd appops set --user "$U" "$P" RUN_IN_BACKGROUND allow >/dev/null 2>&1
  cmd appops set --user "$U" "$P" RUN_ANY_IN_BACKGROUND allow >/dev/null 2>&1
  log "   whitelisted $P"
done

# microG: open once so it initializes, accept battery-optimization dialog if shown
if have app.revanced.android.gms; then
  launch app.revanced.android.gms
  I=0
  while [ $I -lt 4 ]; do
    I=$((I+1))
    dump || break
    if find_text contains "battery optimi" || find_text contains "Battery optimi" || find_text contains "אופטימיזצי" || find_text contains "电池优化"; then
      if find_id "android:id/button1"; then
        tap_found
      elif find_text exact "Allow" "ALLOW" "OK" "אישור" "אפשר" "允许" "确定"; then
        tap_found
      fi
      log "   microG: accepted battery-optimization dialog"; nap 1; continue
    fi
    if find_id "android:id/button1" && echo "$LINE" | grep -qi 'allow\|אפשר\|允许'; then tap_found; continue; fi
    if find_text exact "Next" "NEXT" "הבא" "Continue" "CONTINUE"; then tap_found; continue; fi
    break
  done
  dumpsys deviceidle whitelist 2>/dev/null | grep -q 'app.revanced.android.gms' && log "   microG is on the battery whitelist"
  input keyevent 3 >/dev/null 2>&1; nap 1
else
  warn "MicroG RE is not installed"
fi

# turn ON the XEQ enable switch (top-right). Idempotent: taps only when checked="false".
xeq_enable() {
  dump
  SWL=""
  if find_id "$PKG_XEQ:id/switchEnable"; then SWL=$LINE
  elif find_text exact "Enable Equalizer" "启用均衡器" "הפעל אקולייזר"; then SWL=$LINE
  else
    # fallback: right-most checkable switch in the top third of the screen, left of the gear icon
    screen_wh
    BESTX=-1
    grep 'checkable="true"' "$NODES" > "$CHK" 2>/dev/null
    while IFS= read -r C; do
      bounds_of "$C" || continue
      [ $BY -gt $((SH*35/100)) ] && continue
      [ $BX -lt $((SW*55/100)) ] && continue
      [ $BX -gt $((SW*97/100)) ] && continue
      if [ $BX -gt $BESTX ]; then BESTX=$BX; SWL=$C; fi
    done < "$CHK"
    rm -f "$CHK"
  fi
  if [ -n "$SWL" ]; then
    if echo "$SWL" | grep -q 'checked="true"'; then log "   XEQ enable switch already ON"; return 0; fi
    bounds_of "$SWL" && tap_xy "$BX" "$BY"
    nap 1; dump
    if find_id "$PKG_XEQ:id/switchEnable" && echo "$LINE" | grep -q 'checked="false"'; then
      warn "XEQ enable switch still OFF after tap"
    else
      log "   XEQ enable switch turned ON"
    fi
    return 0
  fi
  # last resort: fixed position of the top-right switch on 1920x1080-style landscape screens
  screen_wh
  tap_xy $((SW*88/100)) $((SH*17/100))
  log "   XEQ enable switch not readable - tapped top-right switch position (fallback)"
}

# ================================================================ [3/5]
log "[3/5] XEQ Equalizer"
if have "$PKG_XEQ"; then
  launch "$PKG_XEQ"
  I=0
  while [ $I -lt 8 ]; do
    I=$((I+1))
    dump || break
    # battery optimization dialog: "Allow XEQ to run in background!"
    if find_id "android:id/button1"; then
      if echo "$LINE" | grep -qi 'allow\|אפשר\|允许\|разрешить\|permitir'; then tap_found; continue; fi
    fi
    if find_text exact "Allow" "ALLOW" "אפשר" "允许"; then tap_found; continue; fi
    if find_id "$PKG_XEQ:id/done" || find_text exact "DONE" "Done"; then tap_found; log "   XEQ onboarding DONE"; break; fi
    if find_id "$PKG_XEQ:id/skip"; then tap_found; continue; fi
    if find_id "$PKG_XEQ:id/next"; then tap_found; continue; fi
    if grep -q 'view_pager' "$NODES"; then swipe_left; continue; fi
    log "   XEQ: no onboarding on screen (already done)"
    break
  done
  # popups that appear AFTER onboarding DONE (permissions / battery / notices)
  nap 2
  dismiss_popups 8 "@perm_allow" "@button1" "Allow" "ALLOW" "OK" "Ok" "אישור" "אפשר" "Continue" "CONTINUE" "Accept" "ACCEPT" "Got it" "GOT IT" "Next" "NEXT" "Skip" "SKIP" "Close" "CLOSE" "允许" "确定" "确认" "同意" "我知道了"
  # make sure XEQ main screen is in front, then turn the top-right EQ enable switch ON
  cur_pkg_is "$PKG_XEQ" || { launch "$PKG_XEQ"; dismiss_popups 4 "@perm_allow" "@button1" "Allow" "OK" "אישור" "אפשר" "Continue" "Got it" "Close" "确定" "我知道了"; }
  xeq_enable
  input keyevent 3 >/dev/null 2>&1; nap 1
else
  log "   XEQ not installed, skipped"
fi

# ================================================================ [3b] first launch of Waze / MediaBox HD / Televizo / YouTube
log "[3b] First launch: Waze, MediaBox HD, Televizo, YouTube"
if have com.waze; then
  log "   Waze"
  grant_perm com.waze android.permission.ACCESS_FINE_LOCATION
  grant_perm com.waze android.permission.ACCESS_COARSE_LOCATION
  grant_perm com.waze android.permission.ACCESS_BACKGROUND_LOCATION
  launch com.waze
  nap 3
  I=0
  while [ $I -lt 8 ]; do
    I=$((I+1))
    dump || break
    if find_text exact "המשך כאורח" "Continue as guest" "המשך כאורח "; then tap_found; log "   Waze: Continue as guest"; nap 2; break; fi
    if popup_pass "@perm_allow" "While using the app" "WHILE USING THE APP" "בזמן השימוש באפליקציה" "Allow" "ALLOW" "אפשר"; then nap 1; continue; fi
    if find_text exact "מתחילים" "Get started" "GET STARTED" "בואו נתחיל" "Start" "START"; then tap_found; log "   Waze: Get started"; nap 2; continue; fi
    if popup_pass "@button1" "OK" "אישור" "Continue" "Next" "Skip" "Got it"; then nap 1; continue; fi
    nap 2
  done
  input keyevent 3 >/dev/null 2>&1; nap 1
else
  log "   Waze not installed, skipped"
fi

if have com.box.iceage.plus; then
  log "   MediaBox HD"
  launch com.box.iceage.plus
  nap 3
  dump
  if find_text exact "אישור" "OK" "Ok" "Allow" "Confirm" "אפשר" "确定"; then tap_found; log "   MediaBox HD: popup confirmed"
  elif find_id "android:id/button1"; then tap_found; log "   MediaBox HD: popup confirmed"
  else log "   MediaBox HD: no popup on screen"; fi
  nap 1
  dismiss_popups 3 "@perm_allow" "אישור" "OK" "Allow" "אפשר"
  input keyevent 3 >/dev/null 2>&1; nap 1
else
  log "   MediaBox HD not installed, skipped"
fi

if have com.ottplay.ottplay; then
  log "   Televizo"
  launch com.ottplay.ottplay
  dismiss_popups 5 "@perm_allow" "@button1" "Allow" "ALLOW" "OK" "אישור" "אפשר" "Continue" "Got it" "Skip" "Accept"
  nap 2
  input keyevent 3 >/dev/null 2>&1; nap 1
else
  log "   Televizo not installed, skipped"
fi

YT=""
if have app.morphe.android.youtube; then YT=app.morphe.android.youtube
elif have app.revanced.android.youtube; then YT=app.revanced.android.youtube
fi
if [ -n "$YT" ]; then
  log "   YouTube [$YT]"
  launch "$YT"
  dismiss_popups 5 "@perm_allow" "@button1" "Allow" "ALLOW" "OK" "אישור" "אפשר" "Continue" "Got it" "Skip" "Accept" "Dismiss" "Not now" "לא עכשיו"
  nap 2
  input keyevent 3 >/dev/null 2>&1; nap 1
else
  log "   YouTube (Morphe/ReVanced) not installed, skipped"
fi

# ================================================================ [4/5]
log "[4/5] Magic Manager + Magic Sentry (cameras)"
# Chinese / English popups on entering Magic Manager / Magic Sentry: always the positive (white) button.
# Never taps exit/disagree buttons (不同意并退出软件 / Disagree and Exit Software).
magic_popups() {
  dismiss_popups "${1:-6}" "我知道了" "知道了" "确定" "确认" "同意协议" "同意" "允许" "始终允许" "一律允许" "跳过" "关闭" "Got it" "GOT IT" "OK" "Confirm" "Agree to Terms" "Agree" "Allow" "Skip" "Close" "אישור" "אפשר" "@button1"
}

if have "$PKG_MM"; then
  launch "$PKG_MM"
  magic_popups 4
  I=0
  while [ $I -lt 10 ]; do
    I=$((I+1))
    dump || break
    # USB-debugging RSA prompt shown by Magic Manager
    if find_text contains "Always allow from this computer" || find_text contains "אפשר תמיד ממחשב זה" || find_text contains "一律允许"; then
      tap_found; dump
      if find_id "android:id/button1"; then tap_found; else tap_text exact "OK" "אישור" "确定" "Allow" "允许" >/dev/null 2>&1; fi
      log "   accepted USB debugging prompt"; continue
    fi
    if find_text exact "同意协议" "Agree to Terms"; then tap_found; continue; fi
    if find_text exact "下一步" "Next Step"; then tap_found; continue; fi
    if find_text exact "完成设置" "Complete Setup" "完成" "跳过设置" "Skip Setup"; then tap_found; continue; fi
    break
  done
  dump
  if find_text exact "启动核心" "启动魔法核心" "Start core" "Start Core" "Start Magic Core"; then
    if find_text contains "魔核正在运行中" || find_text contains "is running"; then
      log "   Magic core already running"
    else
      tap_found; log "   tapped Start core"; nap 3
    fi
  fi
else
  log "   Magic Manager not installed"
fi

# Camera settings live in Magic Sentry (智能守卫): Settings -> DVR / Sentry / Remote View / Storage
sentry_page() {
  launch "$PKG_MS"
  magic_popups 5
  dump
  if ! find_text contains "DVR Recording Settings" "行车录制设置" "行车记录仪设置" "Storage Settings" "存储管理"; then
    tap_text contains "Settings" "设置" "הגדרות" >/dev/null 2>&1
    nap 1
    magic_popups 3
  fi
  OLDMAX=$SCROLL_MAX; SCROLL_MAX=3
  scroll_find contains "$@"; R=$?
  SCROLL_MAX=$OLDMAX
  [ $R -eq 0 ] || { warn "settings entry not found: $1"; return 1; }
  tap_found; nap 2
  magic_popups 2
  return 0
}

rec_common() {
  set_row false exact "Record audio" "录制声音" "录音"
  confirm_dialog
  set_row false exact "Time watermark" "时间水印"
  set_row false exact "Camera position watermark" "摄像头位置水印"
  set_row false exact "Vehicle info icon watermark" "车辆信息图标水印"
  set_row false exact "Vehicle info text watermark" "车辆信息文字水印"
  set_row false exact "Battery Voltage" "电池电压"
  set_row false exact "Traction Battery Level" "动力电池电量"
  set_row false exact "Vehicle Speed" "车速"
  set_row false exact "Gear Box" "档位"
  set_row false exact "Turn Signal" "转向灯"
  set_row false exact "Head lights" "大灯"
}

if have "$PKG_MS"; then
  log "   DVR Recording Settings"
  if sentry_page "DVR Recording Settings" "行车录制设置" "行车记录仪设置"; then
    if scroll_find exact "Recording resolution" "录制分辨率"; then
      if echo "$LINE" | grep -q '1920x1080/1920x1440' || grep -q '1920x1080/1920x1440' "$NODES"; then
        log "   ok resolution already 1920x1080/1920x1440"
      else
        tap_found; nap 1
        if scroll_find contains "1920x1080/1920x1440"; then
          tap_found; nap 1
          tap_text exact "确认" "Confirm" "OK" "确定" >/dev/null 2>&1
          log "   resolution -> 1920x1080/1920x1440"
        else
          warn "1920x1080/1920x1440 option not found"; back
        fi
      fi
    else
      warn "Recording resolution row not found"
    fi
    rec_common
    back
  fi

  log "   Sentry Recording Settings"
  if sentry_page "Sentry Recording Settings" "侦测录制设置" "哨兵录制设置" "熄火侦测设置"; then
    rec_common
    back
  fi

  log "   Remote View Settings"
  if sentry_page "Remote View Settings" "远程查看设置"; then
    rec_common
    back
  fi

  log "   Storage Settings -> USB drive storage limit 40GB"
  if sentry_page "Storage Settings" "存储管理"; then
    scroll_find contains "USB drive storage limit" || scroll_find contains "USB drive storage usage limit" || scroll_find contains "U盘存储使用限制"
    if find_text contains "USB drive storage limit" || find_text contains "USB drive storage usage limit" || find_text contains "U盘存储使用限制"; then
      if echo "$LINE" | grep -q '40'; then
        log "   ok USB limit already 40GB"
      else
        tap_found; nap 1
        dump
        if find_text contains "40GB"; then
          tap_found; nap 1
          log "   USB limit -> 40GB"
        else
          EF=$(grep 'class="android.widget.EditText"' "$NODES" | head -n1)
          if [ -n "$EF" ] && bounds_of "$EF"; then
            tap_xy "$BX" "$BY"
            input keyevent 123 >/dev/null 2>&1
            J=0; while [ $J -lt 6 ]; do input keyevent 67 >/dev/null 2>&1; J=$((J+1)); done
            input text 40 >/dev/null 2>&1
            nap 1
            input keyevent 66 >/dev/null 2>&1
            tap_text exact "确认" "Confirm" "OK" "确定" >/dev/null 2>&1
            log "   USB limit typed 40"
          else
            warn "40GB option / input field not found"; back
          fi
        fi
      fi
    else
      warn "USB drive storage limit row not found"
    fi
    back
  fi

  log "   Home -> Driving Recording Switch ON"
  launch "$PKG_MS"
  magic_popups 4
  tap_text exact "Home" "首页" "בית" >/dev/null 2>&1
  nap 1
  set_row true exact "Driving Recording Switch" "行车录制开关" "行车记录开关"
  confirm_dialog
else
  log "   Magic Sentry not installed, camera settings skipped"
fi

# ================================================================ [5/5]
log "[5/5] BYD Settings -> Disable Auto-start (turn OFF every blue switch, as in the video)"
if [ -n "$SKIP_AUTOSTART" ]; then
  log "   skipped (SKIP_AUTOSTART)"
else
  am start --user "$U" -a android.settings.SETTINGS >/dev/null 2>&1 || am start -a android.settings.SETTINGS >/dev/null 2>&1
  nap 3
  dump
  if ! find_text contains "כללי" "General" "通用" "הגדרות" "Settings" "设置"; then
    for SP in com.byd.carsettings com.byd.settings com.android.settings; do
      pm list packages 2>/dev/null | grep -qx "package:$SP" || continue
      ACT=$(cmd package resolve-activity --brief --user "$U" -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$SP" 2>/dev/null | grep '/' | tail -n1 | tr -d ' ')
      [ -n "$ACT" ] && am start --user "$U" -n "$ACT" >/dev/null 2>&1
      nap 3; dump
      find_text contains "כללי" "General" "通用" && break
    done
  fi
  OKA=1
  scroll_find contains "כללי" "General" "通用" || OKA=0
  [ "$OKA" = 1 ] && { tap_found; nap 2; }
  if [ "$OKA" = 1 ]; then scroll_find contains "אפליקציות" "Apps" "Applications" "应用" "应用程序" || OKA=0; fi
  [ "$OKA" = 1 ] && { tap_found; nap 2; }
  if [ "$OKA" = 1 ]; then scroll_find contains "השבת הפעלה אוטומטית" "Disable Auto-start" "Disable autostart" "禁用自动启动" "禁止自动启动" || OKA=0; fi
  [ "$OKA" = 1 ] && { tap_found; nap 2; }
  if [ "$OKA" = 0 ]; then
    warn "could not reach 'Disable Auto-start' automatically - do step 5 manually"
  else
    # In Guy's video every BLUE switch on this page is tapped so it becomes grey (OFF).
    # So: tap every checkable switch that is checked="true"; never tap a grey one.
    screen_wh
    OFFN=0; STALL=0; LAST=""; PASS=0
    while [ $PASS -lt 30 ]; do
      PASS=$((PASS+1))
      dump || break
      TAPS=0
      grep 'checkable="true"' "$NODES" | grep 'checked="true"' > "$CHK" 2>/dev/null
      while IFS= read -r C; do
        [ -n "$C" ] || continue
        bounds_of "$C" || continue
        tap_xy "$BX" "$BY"
        TAPS=$((TAPS+1)); OFFN=$((OFFN+1))
      done < "$CHK"
      rm -f "$CHK"
      if [ $TAPS -gt 0 ]; then
        nap 1
        dump || break
        LEFT=$(grep 'checkable="true"' "$NODES" | grep -c 'checked="true"')
        # if taps did not turn them off, stop to avoid toggling forever
        if [ "${LEFT:-0}" -ge $TAPS ] && [ $PASS -gt 1 ]; then warn "some switches stayed blue after tapping"; fi
      fi
      SIG=$(cksum "$NODES" 2>/dev/null | cut -d' ' -f1)
      if [ "$SIG" = "$LAST" ] && [ $TAPS -eq 0 ]; then STALL=$((STALL+1)); else STALL=0; fi
      LAST=$SIG
      [ $STALL -ge 2 ] && break
      swipe_up
    done
    log "   Disable Auto-start: turned OFF $OFFN blue switch(es)"
  fi
fi

input keyevent 3 >/dev/null 2>&1
rm -f "$UI" "$NODES" "$CHK"
if [ $WARN -eq 0 ]; then log "DONE"; else log "DONE (with $WARN warnings - see above)"; fi
