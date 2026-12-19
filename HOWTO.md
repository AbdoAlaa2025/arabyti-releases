# تجربة أي تطبيق على محاكي حقيقي — ٥ خطوات

الـworkflow هنا (`.github/workflows/apk-smoke.yml`) بياخد أي APK عام، يثبّته على محاكي أندرويد
حقيقي على GitHub (KVM)، يفتحه، يمشي الشاشات اللي تطلبها، ويطلّع سكرين شوت لكل شاشة + logcat
كـartifact. الريبو **عام** عشان دقايق Actions تبقى مجانية — مفيش أي سر أو مفتاح جوه الـworkflow.

## الخطوات

1. **انسخ الملف**: `.github/workflows/apk-smoke.yml` من الريبو ده لريبو **عام** عندك (مش خاص — الخاص بياخد من دقايق الحساب).
2. **ارفع الـAPK في مكان عام** وخد اللينك المباشر (raw.githubusercontent.com أو موقع التحميل بتاع التطبيق).
3. من تبويب **Actions** → `apk-smoke` → **Run workflow** واملأ:
   - `apk_url`: اللينك المباشر للـAPK.
   - `package_name`: زي `com.aladdinadv.daleel`.
   - `walk`: الشاشات اللي عايز تمشيها، مفصولة بـ`;` — كل خطوة إما `tap:نص الزرار` أو أمر adb خام (زي `input keyevent KEYCODE_BACK`).
   - `label`: اسم يميّز الـartifact.
4. **استنى ٥–٨ دقايق**، بعدين نزّل الـartifact: فيه `00-launch.png` و`01-step.png`… و`logcat.txt` و`crash.txt`.
5. **بص على الصور بنفسك** — الصورة هي الدليل. لو `crash.txt` فيه `FATAL EXCEPTION` أو الـprocess مش شغال، النسخة **مش** متجربة ناجحة.

## مثال مشوار دَلِيل

```
apk_url:  https://raw.githubusercontent.com/AbdoAlaa2025/daleel-releases/main/apk/daleel-1.0.75-test.apk
package_name: com.aladdinadv.daleel
walk: tap:التالي; tap:التالي; tap:التالي; tap:التالي; input keyevent KEYCODE_BACK
```

## قواعد
- متحطش أي مفتاح توقيع أو توكن في الريبو أو في الـworkflow.
- متشغّلوش على كل push — بالإيد بس.
- `timeout-minutes: 15` سقف زمني؛ لو المحاكي اتأخر أكتر من كده الـjob بيتقفل.
