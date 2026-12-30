"""Checks that no text of the engine is translated twice in Languages/, and that AppCore stays free of interface and Mac libraries: scripts/all.sh runs it."""
import collections, glob, re, sys
bad = 0
for f in glob.glob("Sources/AppCore/Languages/*.swift"):
    s = open(f, encoding="utf-8").read(); i = s.find("CoreWords([")
    keys = re.findall(r'"((?:[^"\\]|\\.)*)"\s*:\s*"(?:[^"\\]|\\.)*"', s[i:]) if i >= 0 else []
    for k, n in collections.Counter(keys).items():
        if n > 1: bad += 1; print(f"{f}: «{k}» {n} times")
print("translations: " + ("REPEATED" if bad else "no repeats"))
far = [(f, m) for f in glob.glob("Sources/AppCore/**/*.swift", recursive=True) for m in re.findall(r"^\s*(?:@\w+ )?import (?:\w+ )?(\w+)", open(f, encoding="utf-8").read(), re.M) if m not in ("Foundation", "FoundationNetworking", "Observing", "ModeCore", "SpotCore")]
for f, m in far: print(f"{f}: imports {m}, which belongs in ModeFinderApp")
print("AppCore: " + ("NOT INDEPENDENT" if far else "no interface inside")); sys.exit(bool(bad or far))
