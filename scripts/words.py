"""Checks that no text of the engine is translated twice in Languages/: scripts/all.sh runs it."""
import collections, glob, re, sys
bad = 0
for f in glob.glob("Sources/ModeFinderApp/Languages/*.swift"):
    s = open(f, encoding="utf-8").read(); i = s.find("CoreWords([")
    keys = re.findall(r'"((?:[^"\\]|\\.)*)"\s*:\s*"(?:[^"\\]|\\.)*"', s[i:]) if i >= 0 else []
    for k, n in collections.Counter(keys).items():
        if n > 1: bad += 1; print(f"{f}: «{k}» {n} times")
print("translations: " + ("REPEATED" if bad else "no repeats")); sys.exit(bad > 0)
