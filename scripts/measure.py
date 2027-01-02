"""Trials of the bench made once: each result is kept, tied to the sources of engine and bench, to the recordings and to the options (#27, asked for by IU2VTP).

  measure.py OPTIONS OF MODEBENCH…           the trial on this folder: from the store if it was already made on the same sources, otherwise made now
  measure.py --recordings                    all the recordings, compared with recordings/expected.txt
  measure.py --main …                        the same on `main`
  measure.py --judge review|test N …         the same for the judge of ticket N: after 30 minutes of trials really made no other begins
  measure.py --common                        the trials that every change of the engine needs, here and on `main`, one beside the other. Before calling a judge
  measure.py --ready                         exit 0 if --common has been made on these sources, or if the engine is the same as on `main`
  measure.py --list | --show ID              what the store holds | one result whole
  measure.py test                            the rules of the store, without the bench

Only trials whose noise has a seed come back from the store (SEEDED): the others, and everything in real time, are made again each time, and say so.
A figure of the store has an ID and is seen whole with --show. A judge may make any of them again with --again, for a precise doubt."""
import fcntl, hashlib, json, os, re, subprocess, sys, time
HERE = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
CODE = os.path.dirname(subprocess.run(["git", "-C", HERE, "rev-parse", "--path-format=absolute", "--git-common-dir"], capture_output=True, text=True, check=True).stdout.strip())
STORE, B, LIMIT = os.path.join(CODE, ".build", "measures"), ".build/release/modebench", 30 * 60
ENGINE = ["Package.swift", "mb.sh", "Sources/CWCore", "Sources/ModeCore", "Sources/Vectors", "Sources/CVectors", "Sources/CSystem", "Sources/modebench", "Libraries", "scripts/line.sh"]      # line.sh makes the lines of --recordings: a result kept with another line.sh is not this one (#34)
# seen to give the same result twice (01/01/2027), or drawn from a generator with a seed. A new one is added only after having been run twice
SEEDED = {"--areas", "--only", "--seeds", "--traps"}
COMMON = [["--seeds", "1", "--base", "900"], ["--traps", "--seeds", "2", "--base", "40"], ["--recordings"], ["--areas", "--only", "FT8"], ["--areas", "--steady"], ["--areas", "--between"]] + [["--areas", "--alone", "--db", "15", "--part", f"{k}/3"] for k in (1, 2, 3)]

def files(top, what):
    for w in what:
        p = os.path.join(top, w)
        if os.path.isfile(p): yield w
        for d, sub, names in os.walk(p):
            sub[:] = sorted(x for x in sub if not x.startswith(".") and x != "build")
            for n in sorted(names):
                if not n.startswith("."): yield os.path.relpath(os.path.join(d, n), top)
def digest(top, what):
    h = hashlib.sha256()
    for f in files(top, what):
        with open(os.path.join(top, f), "rb") as x: h.update(f.encode() + b"\0" + hashlib.sha256(x.read()).digest())
    return h.hexdigest()
def sources(top): return digest(top, ENGINE)
def sounds(): return digest(CODE, ["recordings", "scripts/voices"])
def name(src, snd, a): return hashlib.sha256(json.dumps([src, snd, a]).encode()).hexdigest()[:12]
def seeded(a): return a == ["--recordings"] or bool(a) and a[0] in SEEDED
def clean(s): return "\n".join(l for l in s.splitlines() if "s di audio in" not in l)
def path(i): return os.path.join(STORE, i + ".json")
def kept(i):
    try:
        with open(path(i), encoding="utf-8") as f: return json.load(f)
    except (FileNotFoundError, ValueError): return None
def keep(r):
    os.makedirs(STORE, exist_ok=True)
    with open(path(r["id"]) + ".new", "w", encoding="utf-8") as f: json.dump(r, f)
    os.replace(path(r["id"]) + ".new", path(r["id"]))

def built(top, src):
    """The bench of these very sources: built again unless the stamp says that this program came from them."""
    b, stamp = os.path.join(top, B), os.path.join(top, ".build", "bench.stamp")
    mark = lambda: f"{src} {os.stat(b).st_mtime_ns} {os.stat(b).st_size}"
    if os.path.exists(b) and os.path.exists(stamp) and open(stamp).read() == mark(): return
    print("building the bench…", file=sys.stderr)
    if subprocess.run(["./mb.sh"], cwd=top, stdout=sys.stderr).returncode: sys.exit("the bench does not build")
    if sources(top) != src: sys.exit("the sources changed while the bench was being built: again")
    with open(stamp, "w") as f: f.write(mark())

def ledger(j): return os.path.join(STORE, f"judge-{j[0]}-{j[1]}.time")
def spent(j):
    try: return sum(map(float, open(ledger(j)).read().split()))
    except FileNotFoundError: return 0.0
def spend(j, took):
    """One line a trial, added to the file: until 02/01/2027 it was opened anew, so emptied, before being read, and only the last trial counted (#43). `board.py ask` takes the file away for a new judge."""
    with open(ledger(j), "a") as f: f.write(f"{took:.1f}\n")
def make(top, a):
    """One trial, one at a time on this Mac. Gives exit code and words."""
    env = {**{k: v for k, v in os.environ.items() if k != "LC_CTYPE"}, "B": B}      # Python sets it by itself, and then `cut` in line.sh counts letters and not bytes: false differences (seen with 4.2)
    if a == ["--recordings"]:
        cmd = f"ls '{CODE}'/recordings/*.wav | tr '\\n' '\\0' | xargs -0 -P 6 -n 1 sh scripts/line.sh | LC_ALL=C sort > .build/recordings.now; diff '{CODE}'/recordings/expected.txt .build/recordings.now && echo 'recordings: as expected'"
        p = subprocess.run(["/bin/bash", "-c", cmd], cwd=top, env=env, capture_output=True, text=True)
    else: p = subprocess.run([B, *a], cwd=top, stdin=subprocess.DEVNULL, capture_output=True, text=True)
    return p.returncode, clean(p.stdout + p.stderr)
def measure(top, a, judge=None, again=False, snd=None):
    src, snd = sources(top), snd or sounds(); i = name(src, snd, a); r = kept(i) if seeded(a) and not again else None
    if r: return {**r, "was": "from the store"}
    if judge and spent(judge) >= LIMIT: sys.exit(f"30 minutes of trials of your own are over ({spent(judge) / 60:.0f}): give the verdict now, and write what you did not try")
    os.makedirs(STORE, exist_ok=True)
    with open(os.path.join(STORE, "turn"), "w") as turn:
        fcntl.flock(turn, fcntl.LOCK_EX)
        r = kept(i) if seeded(a) and not again else None      # somebody made it while this one was waiting
        if r: return {**r, "was": "from the store"}
        built(top, src); t = time.time(); code, out = make(top, a); took = time.time() - t
    if sources(top) != src: sys.exit("the sources changed during the trial: it does not count")
    r = {"id": i, "sources": src, "sounds": snd, "trial": a, "exit": code, "out": out, "seconds": round(took), "at": time.strftime("%Y-%m-%d %H:%M"), "commit": subprocess.run(["git", "-C", top, "describe", "--always", "--dirty", "--exclude", "*"], capture_output=True, text=True).stdout.strip()}
    if judge: spend(judge, took)
    if not seeded(a): return {**r, "was": "made now, its noise has no seed: NOT kept"}
    old = kept(i)
    if again and old and (old["out"], old["exit"]) != (out, code): r["was"] = f"made again and DIFFERENT from the one in the store (made {old['at']}): this trial cannot be trusted to the store"; return r
    keep(r); return {**r, "was": "made now"}
def head(r): return f"[{r['id']}] {' '.join(r['trial'])} · exit {r['exit']} · {r['seconds']} s · {r['commit']} · {r['at']} · {r.get('was', 'in the store')}"

def common(top):
    snd, bad = sounds(), 0
    for a in COMMON:
        m, h = measure(CODE, a, snd=snd), measure(top, a, snd=snd); same = (m["out"], m["exit"]) == (h["out"], h["exit"])
        print(("EQUAL     " if same else "DIFFERENT ") + " ".join(a) + f"   main [{m['id']}] exit {m['exit']}, here [{h['id']}] exit {h['exit']}", flush=True); bad |= h["exit"] != 0 and a[0] in ("--areas", "--recordings")
        if not same:
            x, y = m["out"].splitlines(), h["out"].splitlines(); gone, new = [l for l in x if l not in y], [l for l in y if l not in x]
            print("\n".join(["  < " + l[:170] for l in gone[:12]] + ["  > " + l[:170] for l in new[:12]] + ([f"  … whole: --show {m['id']}, --show {h['id']}"] if len(gone) > 12 or len(new) > 12 else [])), flush=True)
    return bad
def ready(top):
    src = sources(top)
    if src == sources(CODE): return True
    snd = sounds(); return all(kept(name(s, snd, a)) for a in COMMON for s in (src, sources(CODE)))

def test():
    import tempfile
    with tempfile.TemporaryDirectory() as d:
        os.makedirs(os.path.join(d, "Sources/ModeCore")); f = os.path.join(d, "Sources/ModeCore/a.swift"); w = lambda p, s: open(p, "w").write(s)
        w(f, "1"); one = sources(d); assert sources(d) == one, "the same sources, the same name"
        w(f, "2"); two = sources(d); assert two != one, "a changed engine never gets an old figure"
        w(f, "1"); assert sources(d) == one, "the same engine on another commit finds its figures"
        w(os.path.join(d, "Sources/ModeCore/b.swift"), ""); assert sources(d) != one, "a new file counts"
    n = name("s", "r", ["--areas"]); assert len({n, name("t", "r", ["--areas"]), name("s", "q", ["--areas"]), name("s", "r", ["--areas", "--steady"])}) == 4, "sources, recordings and options all count"
    assert seeded(["--areas", "--steady"]) and seeded(["--recordings"]) and not seeded(["--vhf"]) and not seeded(["--lrpt"]) and not seeded([]), "what has no seed is not kept"
    # two trials of one judge add up, and at the limit the next does not begin: the real way through measure(), with the bench pretended
    global STORE, make, built
    real = STORE, make, built
    with tempfile.TemporaryDirectory() as d:
        try:
            STORE, built, j = d, lambda *a: None, ("test", "0"); make = lambda *a: (time.sleep(.3), (0, "x"))[1]; left = []
            for _ in range(2): measure(HERE, ["--vhf"], j, snd="s"); left.append(spent(j))
            assert left[0] >= .2 and left[1] >= left[0] + .2, f"the trials of a judge do not add up: {left}"
            spend(j, LIMIT); stopped = False
            try: measure(HERE, ["--vhf"], j, snd="s")
            except SystemExit: stopped = True
            assert stopped and spent(("review", "0")) == 0, "over the limit nothing begins, and another judge has their own time"
        finally: STORE, make, built = real
    print("ok")

def main(a):
    top, judge, again = HERE, None, False
    while a and a[0] in ("--main", "--judge", "--again", "--in"):
        o, a = a[0], a[1:]
        if o == "--main": top = CODE
        elif o == "--again": again = True
        elif o == "--in": top, a = os.path.realpath(a[0]), a[1:]
        else:
            if len(a) < 2 or a[0] not in ("review", "test"): sys.exit(__doc__)
            judge, a = (a[0], str(int(a[1]))), a[2:]
    if not a: sys.exit(__doc__)
    if a == ["test"]: test()
    elif a == ["--common"]: sys.exit(common(top))
    elif a == ["--ready"]: sys.exit(0 if ready(top) else 1)
    elif a == ["--list"]:
        l = [kept(f[:-5]) for f in os.listdir(STORE) if f.endswith(".json")] if os.path.isdir(STORE) else []; here, m = sources(top), sources(CODE)
        for r in sorted((x for x in l if x), key=lambda x: x["at"]): print(("here " if r["sources"] == here else "") + ("main " if r["sources"] == m else "") + head(r))
    elif a[0] == "--show" and len(a) == 2: r = kept(a[1]) or sys.exit("not in the store"); print(head(r)); print(r["out"])
    else:
        r = measure(top, a, judge, again); print(head(r)); print(r["out"])
        if judge: print(f"trials of your own so far: {spent(judge) / 60:.0f} of 30 minutes")
        sys.exit(r["exit"] if 0 <= r["exit"] < 256 else 1)
main(sys.argv[1:])
