#!/usr/bin/env bash
# تثبيت APK على المحاكي، فتحه، تمشية الشاشات، وتصوير كل شاشة.
# المتغيرات: PKG (اسم الباكدج) · ACT (النشاط، اختياري) · WALK (خطوات مفصولة بـ ;)
# خطوات مدعومة:
#   tap:نص            يدوس على عنصر بالنص
#   form:لافتة=قيمة|لافتة=قيمة   يملّى حقول بالترتيب من غير ما يقفل الشاشة بمفتاح الرجوع
#   assert:نص         يفشل اللوج لو النص مش موجود على الشاشة
#   shot:اسم          لقطة باسم مخصص
#   sleep N / أي أمر adb خام
set -u

# التطبيق في المقدمة؟ اللقطة من غير ده مش دليل — ممكن تكون صورة اللانشر.
# < /dev/null مهم: من غيره adb بياكل باقي خطوات المشوار من الـstdin بتاع الحلقة.
foreground() { adb shell dumpsys window < /dev/null 2>/dev/null | grep -E 'mCurrentFocus|mFocusedApp' | head -2; }

# «الرن نجح» ≠ «إحنا شوفنا حاجة»: أي لقطة والتطبيق مش في المقدمة = فشل الرن.
shot() {
  local focus
  # التطبيق ممكن ياخد ثواني بعد am start على محاكي بطيء — بنستناه فترة محدودة، وبعدها نفشل.
  # سطر فاضي = adb لسه مش بيرد، مش دليل إن التطبيق خرج — بنستنى بدل ما نفشل فورًا.
  for _ in $(seq 1 15); do
    focus=$(foreground)
    printf '%s' "$focus" | grep -q "${PKG:-com.fleetcontrol.ai}" && break
    sleep 2
  done
  if ! printf '%s' "$focus" | grep -q "${PKG:-com.fleetcontrol.ai}"; then
    if [ -z "$(printf '%s' "$focus" | tr -d '[:space:]')" ]; then
      echo "FOREGROUND UNKNOWN: adb did not report any focused window"
    else
      echo "FOREGROUND LOST: $(printf '%s' "$focus" | head -1)"
    fi
    echo "FOREGROUND LOST before shot $1" >> /tmp/shots_bad
    # أدلة الفشل: اللوج والـcrash — من غيرهم «فشل» مش بيقول حاجة
    timeout 40 adb logcat -d > logcat.txt 2>/dev/null || true
    timeout 20 adb shell dumpsys activity top > activity-top.txt 2>/dev/null || true
    timeout 20 adb logcat -d -b crash > crash.txt 2>/dev/null || true
    grep -E "FATAL|AndroidRuntime|$PKG" logcat.txt 2>/dev/null | tail -40 || true
    exit 1
  fi
  timeout 20 adb shell screencap -p "/sdcard/$1.png" < /dev/null >/dev/null 2>&1
  timeout 20 adb pull "/sdcard/$1.png" "$1.png" < /dev/null >/dev/null 2>&1
  echo "shot $1"
  echo x >> /tmp/shots_valid
}

dump_ui() { timeout 25 adb shell uiautomator dump /sdcard/ui.xml < /dev/null >/dev/null 2>&1; timeout 15 adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1; }

cat > /tmp/find_text.py <<'PY'
import re, sys, io
want = sys.argv[1]
try:
    s = io.open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
except Exception:
    sys.exit(0)
# حدود الشاشة من نود الجذر عشان نتجاهل أي عنصر بره الكادر
root = re.search(r'bounds="\[0,0\]\[(\d+),(\d+)\]"', s)
SW, SH = (int(root.group(1)), int(root.group(2))) if root else (1080, 2400)
def pick(mode, attr='text'):
    for m in re.finditer(attr + r'="([^"]*)"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', s):
        if not want or want not in m.group(1):
            continue
        l, t, r, b = (int(m.group(i)) for i in (2, 3, 4, 5))
        if l < 0 or t < 0 or r > SW or b > SH:   # بره الكادر — مش هنضرب عليه
            continue
        cx = (l + r) // 2
        print(cx, (t + b) // 2 if mode == 'center' else b + 90)
        return
pick(sys.argv[2] if len(sys.argv) > 2 else 'center') or pick(sys.argv[2] if len(sys.argv) > 2 else 'center', 'content-desc')
PY

# يستنى العنصر يظهر في شجرة الواجهة (بدل sleep أعمى) — المحاكي البطيء بيخلي التوقيت مش مضمون.
wait_text() {
  local want="$1" tries="${2:-12}"
  for _ in $(seq 1 "$tries"); do
    dump_ui
    if python3 /tmp/find_text.py "$want" >/dev/null 2>&1; then return 0; fi
    sleep 1
  done
  return 1
}

tap_text() {
  wait_text "$1" || true
  dump_ui
  local coords
  coords=$(python3 /tmp/find_text.py "$1" 2>/dev/null)
  if [ -n "$coords" ]; then
    adb shell input tap $coords < /dev/null
    echo "tap '$1' at $coords"
  else
    echo "NOT FOUND: $1"
  fi
}

# حقل واحد: يدوس اللافتة، يمسح اللي موجود (بدون مفتاح رجوع — ده اللي كان بيطلع من الشاشة)،
# ويكتب القيمة، ويتأكد إنها ظهرت فعلًا في شجرة الواجهة.
fill_field() {
  local label="$1" value="$2"
  tap_text "$label"
  sleep 1
  adb shell input keyevent 123 < /dev/null   # KEYCODE_MOVE_END
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    adb shell input keyevent 67 < /dev/null  # KEYCODE_DEL
  done
  adb shell input text "$value" < /dev/null
  sleep 1
  dump_ui
  if grep -q "text=\"[^\"]*$value" /tmp/ui.xml 2>/dev/null; then
    echo "filled '$label' = $value"
    return 0
  fi
  # محاولة تانية واحدة بس: مسح كامل وإعادة كتابة.
  echo "FILL RETRY: '$label' = $value"
  tap_text "$label"
  adb shell input keyevent 123 < /dev/null
  for _ in 1 2 3 4 5 6 7 8; do adb shell input keyevent 67 < /dev/null; done
  adb shell input text "$value" < /dev/null
  sleep 1
  dump_ui
  if grep -q "text=\"[^\"]*$value" /tmp/ui.xml 2>/dev/null; then
    echo "filled (retry) '$label' = $value"
  else
    echo "FILL CHECK FAILED: '$label' = $value"
  fi
}

# دايالوج «التطبيق مش بيستجيب» بتاع اللانشر بياخد الفوكس ويوقف كل اللمسات بعديه.
adb shell settings put global hide_error_dialogs 1 < /dev/null || true
adb shell settings put secure long_press_timeout 1500 < /dev/null || true

# ترقية فوق نسخة قديمة: نثبّت القديمة الأول، وبعدها نركّب الجديدة فوقها بـ-r.
# الدليل هو ناتج adb بالحرف — نجاح أو رسالة الفشل.
if [ -n "${PREV_APK_URL:-}" ]; then
  echo "== upgrade proof: installing previous build first"
  curl -fsSL -o prev.apk "$PREV_APK_URL"
  sha256sum prev.apk
  adb install -r prev.apk || { echo "PREV INSTALL FAILED"; exit 1; }
  adb shell dumpsys package "$PKG" | grep -E "versionCode|versionName" | head -3
  echo "== now installing new build over it"
  adb install -r app.apk 2>&1 | tee install-new.txt || { echo "UPGRADE INSTALL FAILED"; }
  adb shell dumpsys package "$PKG" | grep -E "versionCode|versionName" | head -3
  echo "== upgrade proof done"
fi
SH_HEIGHT=$(adb shell wm size 2>/dev/null | sed -n 's/.*x\([0-9]\+\)$/\1/p' | head -1)
case "$SH_HEIGHT" in ''|*[!0-9]*) SH_HEIGHT=2400 ;; esac
echo "screen height: $SH_HEIGHT"
: > /tmp/shots_valid; : > /tmp/shots_bad
EXPECTED_SHOTS=$(printf '%s\n' "${WALK:-}" | tr ';' '\n' | grep -c '^ *shot:' || true)
echo "requested shots: $EXPECTED_SHOTS"

timeout 240 adb install -r app.apk || { echo "INSTALL FAILED"; exit 1; }

A="${ACT:-}"
if [ -z "$A" ]; then
  A=$(adb shell cmd package resolve-activity --brief "$PKG" | tail -1 | tr -d '\r')
fi
echo "activity: $A"
timeout 90 adb shell am start -W -n "$A" || true
sleep 10
# اللانشر ممكن يفضل في المقدمة لحظة بعد am start — بنستنى التطبيق نفسه.
for _ in $(seq 1 15); do foreground | grep -q "$PKG" && break; sleep 2; done
shot 00-launch
dump_ui
python3 ci/screen_check.py --pkg "$PKG" --png 00-launch.png --ui /tmp/ui.xml --stage launch || { echo "SCREEN CHECK FAILED at launch"; exit 1; }

run_walk() {
i=1
while IFS= read -r step; do
  step=$(echo "$step" | sed 's/^ *//; s/ *$//')
  [ -z "$step" ] && continue
  case "$step" in
    tap:*) tap_text "${step#tap:}" ;;
    # field:اللافتة — تدوس الخانة اللي تحت اللافتة (اللافتة نفسها مش حقل)
    field:*)
      wait_text "${step#field:}" || true
      dump_ui
      coords=$(python3 /tmp/find_text.py "${step#field:}" below 2>/dev/null)
      if [ -n "$coords" ]; then adb shell input tap $coords < /dev/null; echo "field '${step#field:}' at $coords"; else echo "FIELD NOT FOUND: ${step#field:}"; fi
      ;;
    form:*)
      spec="${step#form:}"
      IFS='|' read -ra pairs <<< "$spec"
      for p in "${pairs[@]}"; do
        fill_field "${p%%=*}" "${p#*=}"
        sleep 1
      done
      ;;
    assert:*)
      want="${step#assert:}"
      dump_ui
      if grep -q "text=\"[^\"]*$want" /tmp/ui.xml 2>/dev/null; then
        echo "ASSERT OK: $want"
      else
        echo "ASSERT FAILED: $want"
      fi
      ;;
    # type:لافتة=قيمة — يدوس ويكتب على طول من غير أي مسح (الحقول في المشوار بتبدأ فاضية،
    # والمسح هو اللي كان بيضيّع القيمة في أول شاشة).
    type:*)
      spec="${step#type:}"
      label="${spec%%=*}"
      value="${spec#*=}"
      tap_text "$label"
      sleep 2
      adb shell input text "$value" < /dev/null
      sleep 2
      dump_ui
      # الأرقام ممكن تتعرض عربية (٠١٢…) — بنقارن بعد توحيد الأرقام.
      norm=$(python3 - "$value" <<'PYEOF'
import sys
v=sys.argv[1]
print(''.join(str('٠١٢٣٤٥٦٧٨٩'.index(c)) if c in '٠١٢٣٤٥٦٧٨٩' else c for c in v))
PYEOF
)
      if grep -q "text=\"[^\"]*\($value\|$norm\)" /tmp/ui.xml 2>/dev/null; then echo "typed '$label' = $value"; else echo "TYPE CHECK FAILED: '$label' = $value"; fi
      ;;
    # scroll:نص — يمرّر لتحت لحد ما العنصر يبان (الشاشات الطويلة)
    scroll:*)
      for _ in 1 2 3 4 5 6; do
        dump_ui
        if python3 /tmp/find_text.py "${step#scroll:}" >/dev/null 2>&1; then echo "visible: ${step#scroll:}"; break; fi
        adb shell input swipe 540 1800 540 900 300 < /dev/null
        sleep 1
      done
      ;;
    # tab — ينقل التركيز للحقل اللي بعده (من غير دوس على لافتة ممكن تكون مغطاة بالكيبورد)
    tab) adb shell input keyevent 61 < /dev/null ;;
    # typecur:قيمة — يكتب في الحقل اللي عليه التركيز دلوقتي
    typecur:*)
      adb shell input text "${step#typecur:}" < /dev/null
      sleep 1
      ;;
    # hidekb — يقفل الكيبورد من غير ما يطلع من الشاشة (ESC مش BACK)
    hidekb) adb shell input keyevent 111 < /dev/null; sleep 1 ;;
    shot:*) shot "${step#shot:}" ;;
    # push:ملف — يرفع ملف من الريبو لجهاز المحاكي (من غير أي علامات تنصيص)
    push:*) timeout 60 adb push "${step#push:}" /data/local/tmp/$(basename "${step#push:}") < /dev/null ;;
    # pull:مسار — يسحب ملف من المحاكي للـartifact
    pull:*) timeout 60 adb pull "${step#pull:}" "$(basename "${step#pull:}")" < /dev/null ;;
    sleep*) ${step} ;;
    # أي سحب من آخر ١٠٪ من تحت = إيماءة «ارجع للرئيسية» — مرفوض ومش بنعديه
    input\ swipe*)
      read -r _sx sy _rest <<< "${step#input swipe }"
      if [ -n "${sy:-}" ] && [ "$sy" -ge "$((SH_HEIGHT * 9 / 10))" ] 2>/dev/null; then
        echo "SWIPE REJECTED: y=$sy (bottom 10% of $SH_HEIGHT is the home gesture)"
        exit 1
      fi
      adb shell $step < /dev/null
      ;;
    *) adb shell $step < /dev/null ;;
  esac
  sleep 3
  shot "$(printf '%02d' "$i")-step"
  i=$((i + 1))
done < <(printf '%s\n' "${1:-}" | tr ';' '\n')
}
run_walk "${WALK:-}"

VALID_SHOTS=$(wc -l < /tmp/shots_valid 2>/dev/null || echo 0)
echo "shots: $VALID_SHOTS valid of $EXPECTED_SHOTS requested"
if [ "$VALID_SHOTS" -lt "$EXPECTED_SHOTS" ]; then
  echo "SHOTS MISSING: $VALID_SHOTS of $EXPECTED_SHOTS"
  exit 1
fi

# تثبيت نسخة تانية فوق الأولى (تجربة تحديث) والمشوار التاني — جوه نفس خطوة المحاكي،
# لأن المحاكي بيتقفل بعد ما الخطوة تخلص.
if [ -n "${SECOND_APK_URL:-}" ]; then
  echo "== تثبيت الـAPK التاني فوق الأول"
  curl -fsSL -o second.apk "$SECOND_APK_URL" || { echo "SECOND DOWNLOAD FAILED"; exit 1; }
  sha256sum second.apk | tee second-sha.txt
  timeout 240 adb install -r second.apk || { echo "SECOND INSTALL FAILED"; exit 1; }
  echo "== التحديث اتثبت فوق القديم"
  sleep 5
  timeout 90 adb shell am start -W -n "$A" >/dev/null 2>&1 || true
  sleep 8
  run_walk "${WALK2:-}"
fi

# فحص الشاشة الأخيرة كمان: مش كفاية إن أول شاشة عدّت.
LAST_SHOT=$(ls -1 [0-9][0-9]-step.png 2>/dev/null | tail -1)
if [ -n "$LAST_SHOT" ]; then
  dump_ui
  python3 ci/screen_check.py --pkg "$PKG" --png "$LAST_SHOT" --ui /tmp/ui.xml --stage final || { echo "SCREEN CHECK FAILED at final"; exit 1; }
fi
echo "WALK DONE"
echo "== focus"
timeout 20 adb shell dumpsys window 2>/dev/null | grep -E "mCurrentFocus" | head -3 || true
echo "== crash buffer"
timeout 20 adb logcat -d -b crash 2>/dev/null | tail -80 > crash.txt || true
timeout 20 adb logcat -d 2>/dev/null > logcat.txt || true
echo "== process"
timeout 15 adb shell ps -A 2>/dev/null | grep "$PKG" || echo "PROCESS NOT RUNNING"
exit 0
