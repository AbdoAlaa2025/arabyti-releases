#!/usr/bin/env bash
# تثبيت APK على المحاكي، فتحه، تمشية الشاشات، وتصوير كل شاشة.
# المتغيرات: PKG (اسم الباكدج) · ACT (النشاط، اختياري) · WALK (خطوات مفصولة بـ ;)
set -u

shot() {
  adb shell screencap -p "/sdcard/$1.png" < /dev/null >/dev/null 2>&1
  adb pull "/sdcard/$1.png" "$1.png" < /dev/null >/dev/null 2>&1
  echo "shot $1"
}

tap_text() {
  adb shell uiautomator dump /sdcard/ui.xml < /dev/null >/dev/null 2>&1
  adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1
  local coords
  coords=$(python3 /tmp/find_text.py "$1" 2>/dev/null)
  if [ -n "$coords" ]; then
    adb shell input tap $coords < /dev/null
    echo "tap '$1' at $coords"
  else
    echo "NOT FOUND: $1"
  fi
}

cat > /tmp/find_text.py <<'PY'
import re, sys, io
want = sys.argv[1]
try:
    s = io.open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
except Exception:
    sys.exit(0)
for m in re.finditer(r'text="([^"]*)"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', s):
    if want and want in m.group(1):
        print((int(m.group(2)) + int(m.group(4))) // 2, (int(m.group(3)) + int(m.group(5))) // 2)
        break
PY

adb install -r app.apk || { echo "INSTALL FAILED"; exit 1; }

A="${ACT:-}"
if [ -z "$A" ]; then
  A=$(adb shell cmd package resolve-activity --brief "$PKG" | tail -1 | tr -d '\r')
fi
echo "activity: $A"
adb shell am start -W -n "$A"
sleep 10
shot 00-launch

i=1
echo "${WALK:-}" | tr ';' '\n' | while read -r step; do
  step=$(echo "$step" | sed 's/^ *//; s/ *$//')
  [ -z "$step" ] && continue
  case "$step" in
    tap:*) tap_text "${step#step}" >/dev/null 2>&1 || true; tap_text "${step#tap:}" ;;
    # field:اللافتة=القيمة — يدوس الحقل، يكتب القيمة، ويقفل الكيبورد قبل الحقل اللي بعده.
    # من غير قفل الكيبورد، الكتابة التانية بتروح على نفس الحقل (الكيبورد بيغطي الحقل اللي بعده).
    field:*)
      spec="${step#field:}"
      label="${spec%%=*}"
      value="${spec#*=}"
      tap_text "$label"
      sleep 1
      adb shell input text "$value" < /dev/null
      sleep 1
      adb shell input keyevent 4 < /dev/null
      ;;
    *) adb shell $step < /dev/null ;;
  esac
  sleep 3
  shot "$(printf '%02d' "$i")-step"
  i=$((i + 1))
done

echo "== focus"
adb shell dumpsys window | grep -E "mCurrentFocus" | head -3
echo "== crash buffer"
adb logcat -d -b crash | tail -80 | tee crash.txt
adb logcat -d > logcat.txt
echo "== process"
adb shell ps -A | grep "$PKG" || echo "PROCESS NOT RUNNING"
