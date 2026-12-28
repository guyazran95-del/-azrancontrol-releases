cd /data/local/tmp
G=https://raw.githubusercontent.com/guyazran95-del/-azrancontrol-releases/main/store
R=https://github.com/guyazran95-del/-azrancontrol-releases/releases/download/atto2-apks
dl(){ f=$1; u=$2; z=$3; rm -f "$f"; i=0
 while [ $i -lt 10 ]; do
  curl -fSL# --http1.1 -C - --connect-timeout 15 --speed-time 20 --speed-limit 10000 "$u" -o "$f"
  s=$(stat -c %s "$f" 2>/dev/null)
  [ "$s" = "$z" ] && return 0
  i=$((i+1)); echo "   retry $i ($s/$z)..."; sleep 2
 done
 return 1; }
inst(){ p=$1; z=$2; f=$3; s=$(stat -c %s "$f" 2>/dev/null)
 if [ "$s" != "$z" ]; then echo "!! $p failed ($s/$z)"; rm -f "$f"; return; fi
 pm uninstall --user 10 $p >/dev/null 2>&1; pm uninstall --user 0 $p >/dev/null 2>&1; pm uninstall $p >/dev/null 2>&1
 cat "$f" | pm install -i com.android.vending -S "$z"
 cmd package install-existing --user 10 $p >/dev/null 2>&1; pm enable --user 10 $p >/dev/null 2>&1; rm -f "$f"; }
pm disable-user --user 10 com.byd.drivingrestriction >/dev/null 2>&1
settings put global verifier_verify_adb_installs 0
settings put global package_verifier_enable 0
echo "== 1/12 XEQ"; dl a.apk "$G/XEQ-20.13.0-atto2.apk" 7906878; inst com.frack.xeq 7906878 a.apk
echo "== 2/12 Televizo"; dl a.apk "$R/televizo194-do.apk" 18615370; inst com.ottplay.ottplay 18615370 a.apk
echo "== 3/12 Telegram"; dl a.apk "$R/telegram-do.apk" 98088757; inst org.telegram.messenger.web 98088757 a.apk
echo "== 4/12 MediaBox"; dl a.apk "$G/MediaBox-1.0.76-atto2.apk" 97013696; inst com.box.iceage.plus 97013696 a.apk
echo "== 5/12 Waze"; dl p1 "$G/Waze-4.102.0.2-atto2.apk.001" 41943040 && dl p2 "$G/Waze-4.102.0.2-atto2.apk.002" 41943040 && dl p3 "$G/Waze-4.102.0.2-atto2.apk.003" 18126036 && cat p1 p2 p3 > a.apk; rm -f p1 p2 p3; inst com.waze 102012116 a.apk
echo "== 6/12 Firefox"; dl p1 "$G/Firefox-161.0-atto2.apk.001" 94371840 && dl p2 "$G/Firefox-161.0-atto2.apk.002" 43287338 && cat p1 p2 > a.apk; rm -f p1 p2; inst org.mozilla.firefox 137659178 a.apk
echo "== 7/12 MicroG RE"; dl a.apk "$R/MicroG-RE-7.6.2-evo-do.apk" 113704543; inst app.revanced.android.gms 113704543 a.apk
echo "== 8/12 YouTube Morphe"; dl a.apk "$R/YouTube-Morphe-21.35.448-evo-do.apk" 115544554; inst app.morphe.android.youtube 115544554 a.apk
echo "== 9/12 OverDrive"; dl a.apk "$R/overdrive70-do.apk" 194800141; inst com.overdrive.app 194800141 a.apk
echo "== 10/12 WhatsApp"; dl a.apk "$R/whatsapp-do.apk" 179286522
if [ "$(stat -c %s a.apk 2>/dev/null)" = "179286522" ]; then
 if cat a.apk | pm install -r -i com.android.vending -S 179286522; then :
 else
  pm uninstall com.whatsapp >/dev/null 2>&1 || true
  cat a.apk | pm install -r -i com.android.vending -S 179286522
 fi
else echo "!! com.whatsapp failed ($(stat -c %s a.apk 2>/dev/null)/179286522)"; fi
cmd package install-existing --user 10 com.whatsapp >/dev/null 2>&1; pm enable --user 10 com.whatsapp >/dev/null 2>&1; rm -f a.apk
echo "== 11/12 All-FM Radio"; dl a.apk "$R/allfm-do.apk" 16921299; inst kaplandev.allfmplayer 16921299 a.apk
echo "== 12/12 AZ Drive"; dl a.apk "$R/azdrive-0.330.5-do.apk" 50212063
if [ "$(stat -c %s a.apk 2>/dev/null)" = "50212063" ] && cat a.apk | pm install -r -i com.android.vending -S 50212063; then :; else q=$(pm path com.azrancontrol.app | head -n1 | cut -d: -f2); [ -n "$q" ] && cat "$q" | pm install -r -i com.android.vending -S $(stat -c %s "$q"); fi
cmd package install-existing --user 10 com.azrancontrol.app >/dev/null 2>&1; pm enable --user 10 com.azrancontrol.app >/dev/null 2>&1; rm -f a.apk
# AZ Drive on user 10: enable its accessibility service (keeps any services already enabled) and exempt it from battery optimization,
# so 2-finger gestures come back after the EVO wakes from sleep without opening AZ Drive.
AZ_A11Y=com.azrancontrol.app/com.azrancontrol.app.AzrA11yService
CUR_A11Y=$(settings get --user 10 secure enabled_accessibility_services 2>/dev/null)
case ":$CUR_A11Y:" in
 *":$AZ_A11Y:"*) ;;
 *) if [ -z "$CUR_A11Y" ] || [ "$CUR_A11Y" = "null" ]; then settings put --user 10 secure enabled_accessibility_services "$AZ_A11Y"
    else settings put --user 10 secure enabled_accessibility_services "$CUR_A11Y:$AZ_A11Y"; fi ;;
esac
settings put --user 10 secure accessibility_enabled 1
dumpsys deviceidle whitelist +com.azrancontrol.app >/dev/null 2>&1 || true
echo "======== RESULT ========"
for p in com.azrancontrol.app com.overdrive.app com.frack.xeq com.ottplay.ottplay org.telegram.messenger.web com.box.iceage.plus com.waze org.mozilla.firefox app.revanced.android.gms app.morphe.android.youtube com.whatsapp kaplandev.allfmplayer; do if pm list packages --user 10 | grep -qx "package:$p"; then echo "OK $p"; else echo "MISSING $p"; fi; done
echo "DONE"
