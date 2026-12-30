"""Has the table of generated signals got worse? table.py BEFORE NOW: every signal recognised before and missed now, exit 1 if there is one. Both hold only the rows with a miss."""
import re, sys
def rows(f): return {l[:22].strip(): re.findall(r"✓|\d+/\d+", l[22:]) for l in open(f, encoding="utf-8") if "/1 " in l}
was, now = rows(sys.argv[1]), rows(sys.argv[2]); what = ["clean", "0 dB", "fading", "pulses", "carrier"]; bad = 0
for m, c in now.items():
    old = was.get(m, ["✓"] * 5)
    if len(c) != 5 or len(old) != 5: sys.exit(f"{m}: row not understood")
    for k in range(5):
        if c[k] != "✓" and old[k] == "✓": print(f"{m}: no longer recognised ({what[k]})"); bad = 1
sys.exit(bad)
