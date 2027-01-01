#!/usr/bin/env python3
"""فحص الشاشة: اللقطة فيها محتوى فعلي، والتطبيق هو اللي في المقدمة، والنصوص من الحزمة نفسها.

الشرط التلاتة (بدون تخفيف):
  1) عدد الألوان المختلفة في اللقطة ≥ 500  → مش شاشة بيضا/سودا فاضية.
  2) ≥ 3 نصوص ظاهرة على الشاشة من الحزمة بتاعتنا → مش لانشر ولا تطبيق تاني.
  3) الـactivity اللي في المقدمة بتاعتنا.

«اللقطة فيها محتوى» ≠ «المحتوى صح» — العين لازم تبص على الصورة كمان.
"""
import argparse, io, re, subprocess, sys


def distinct_colors(png):
    for tool in (["magick", png, "-format", "%k", "info:"], ["convert", png, "-format", "%k", "info:"]):
        try:
            out = subprocess.run(tool, capture_output=True, text=True, timeout=60)
            if out.returncode == 0:
                n = re.sub(r"\D", "", out.stdout)
                if n:
                    return int(n)
        except Exception:
            continue
    return None


def foreground_ok(pkg):
    for cmd in (["adb", "shell", "dumpsys", "activity", "activities"], ["adb", "shell", "dumpsys", "window"]):
        try:
            out = subprocess.run(cmd, capture_output=True, text=True, timeout=40)
        except Exception:
            continue
        for line in out.stdout.splitlines():
            if ("mResumedActivity" in line or "mCurrentFocus" in line) and pkg in line:
                return True, line.strip()
    return False, ""


def texts_from_pkg(ui_xml, pkg):
    try:
        s = io.open(ui_xml, encoding="utf-8", errors="ignore").read()
    except Exception:
        return set()
    found = set()
    for m in re.finditer(r"<node[^>]*>", s):
        node = m.group(0)
        if 'package="%s"' % pkg not in node:
            continue
        t = re.search(r'\btext="([^"]*)"', node)
        if t and t.group(1).strip():
            found.add(t.group(1).strip())
    return found


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pkg", required=True)
    ap.add_argument("--png", required=True)
    ap.add_argument("--ui", required=True)
    ap.add_argument("--stage", default="screen")
    ap.add_argument("--min-colors", type=int, default=500)
    ap.add_argument("--min-texts", type=int, default=3)
    a = ap.parse_args()

    bad = []
    colors = distinct_colors(a.png)
    if colors is None:
        bad.append("مش قادر أعدّ الألوان في %s (مفيش ImageMagick)" % a.png)
    elif colors < a.min_colors:
        bad.append("ألوان اللقطة %d أقل من %d — الشاشة شكلها فاضية (%s)" % (colors, a.min_colors, a.png))
    else:
        print("colors: %d (>= %d) ✓" % (colors, a.min_colors))

    ok, line = foreground_ok(a.pkg)
    if not ok:
        bad.append("التطبيق مش في المقدمة (%s): %s" % (a.stage, line or "مفيش سطر foreground"))
    else:
        print("foreground: %s ✓" % line)

    texts = texts_from_pkg(a.ui, a.pkg)
    if len(texts) < a.min_texts:
        bad.append("نصوص الحزمة الظاهرة %d أقل من %d (%s): %s" % (len(texts), a.min_texts, a.stage, sorted(texts)[:6]))
    else:
        print("package texts: %d ✓ — %s" % (len(texts), sorted(texts)[:5]))

    if bad:
        for b in bad:
            print("SCREEN CHECK FAILED: " + b)
        sys.exit(1)
    print("SCREEN CHECK OK (%s)" % a.stage)


if __name__ == "__main__":
    main()
