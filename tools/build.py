#!/usr/bin/env python3
"""يبني index.html (ملف واحد يعمل بالنقر المزدوج) من src/template.html + data/juz30.json + assets/mascot/*.webp
الاستخدام:  python tools/build.py
"""
import json, base64, glob, os, re, subprocess, shutil
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rows = json.load(open(f"{root}/data/juz30.json", encoding="utf-8"))
AY = {}
for r in rows: AY.setdefault(r["surah"], []).append(r["text"])
assert len(rows) == 564 and len(AY) == 37, "بيانات جزء عمّ غير مكتملة"
M = {os.path.basename(f)[:-5]: "data:image/webp;base64," + base64.b64encode(open(f, "rb").read()).decode()
     for f in glob.glob(f"{root}/assets/mascot/*.webp")}
cfgp = f"{root}/config.json"
cfg = json.load(open(cfgp, encoding="utf-8")) if os.path.exists(cfgp) else {}
cfg = {"url": cfg.get("url", ""), "key": cfg.get("key", "")}
print("Supabase:", "مفعّل" if cfg["url"] and cfg["key"] else "غير مفعّل (املأ config.json)")
t = open(f"{root}/src/template.html", encoding="utf-8").read()
t = t.replace("/*D*/", json.dumps(AY, ensure_ascii=False, separators=(",", ":"))).replace("/*M*/", json.dumps(M)).replace("/*CFG*/", json.dumps(cfg))
open(f"{root}/index.html", "w", encoding="utf-8").write(t)
print(f"تم: index.html ({len(t)//1024} KB)")
if shutil.which("node"):
    js = re.search(r"<script>(.*)</script>", t, re.S).group(1)
    open("/tmp/qq_check.js", "w", encoding="utf-8").write(js)
    print("فحص الصياغة:", "سليم" if subprocess.run(["node", "--check", "/tmp/qq_check.js"]).returncode == 0 else "فيه خطأ!")
