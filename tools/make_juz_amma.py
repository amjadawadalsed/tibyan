#!/usr/bin/env python3
"""يحوّل ملف نص القرآن من تنزيل (Tanzil) إلى data/juz30.json (جزء عمّ).

الاستخدام:
    python tools/make_juz_amma.py quran-uthmani.txt

الملف المطلوب: من https://tanzil.net/download/ اختر Uthmani ثم صيغة Text (with aya numbers)
وكل سطر فيه:  رقم_السورة|رقم_الآية|نص_الآية
النص يُنسخ كما هو دون أي تعديل (شرط الرخصة CC BY 3.0).
"""
import json, re, sys, pathlib

# عدد آيات كل سورة في جزء عمّ (78 إلى 114) للتحقق من اكتمال الملف
EXPECTED = {78:40,79:46,80:42,81:29,82:19,83:36,84:25,85:22,86:17,87:19,88:26,89:30,90:20,
            91:15,92:21,93:11,94:8,95:8,96:19,97:5,98:8,99:8,100:11,101:11,102:8,103:3,
            104:9,105:5,106:4,107:7,108:3,109:6,110:3,111:5,112:4,113:5,114:6}

src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "quran-uthmani.txt")
if not src.exists():
    sys.exit(f"لم أجد الملف: {src}")

rows = []
for line in src.read_text(encoding="utf-8-sig").splitlines():
    line = line.strip()
    if not line or line.startswith("#"):
        continue
    parts = line.split("|", 2)
    if len(parts) != 3 or not parts[0].isdigit() or not parts[1].isdigit():
        continue
    s, a, text = int(parts[0]), int(parts[1]), parts[2].strip()
    if 78 <= s <= 114:
        rows.append({"surah": s, "ayah": a, "text": text})

# بعض نسخ تنزيل تضيف البسملة في أول الآية الأولى من كل سورة، والبسملة ليست آية منها.
# نحذفها فقط إذا طابقت البسملة بعد إزالة التشكيل، ولا نغيّر أي حرف آخر.
def norm(t):
    t = re.sub(r"[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u0640]", "", t)
    return re.sub(r"[\u0622\u0623\u0625\u0671]", "\u0627", t).replace("\u0649", "\u064A")

BASMALA = "بسم الله الرحمن الرحيم"
stripped = 0
for r in rows:
    if r["ayah"] == 1:
        w = r["text"].split()
        if len(w) > 4 and norm(" ".join(w[:4])) == BASMALA:
            r["text"] = " ".join(w[4:])
            stripped += 1
print(f"حُذفت البسملة من أول {stripped} سورة")

# تحقق: عدد الآيات وتسلسلها
bad = []
for s, n in EXPECTED.items():
    nums = [r["ayah"] for r in rows if r["surah"] == s]
    if nums != list(range(1, n + 1)):
        bad.append(f"سورة {s}: وجدت {len(nums)} من {n}")
if bad or len(rows) != 564:
    sys.exit("الملف غير مكتمل أو بصيغة مختلفة:\n" + "\n".join(bad) + f"\nالمجموع {len(rows)} من 564")

out = pathlib.Path(__file__).resolve().parent.parent / "data" / "juz30.json"
out.parent.mkdir(exist_ok=True)
out.write_text(json.dumps(rows, ensure_ascii=False, indent=0), encoding="utf-8")
print(f"تم: {len(rows)} آية في {out}")
