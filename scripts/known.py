#!/usr/bin/env python3
"""Rebuilds Sources/ModeCore/KnownData.swift: published schedules and aeronautical beacons for the known frequencies.

  python3 -I scripts/known.py eibi.txt navaids.csv

eibi.txt     the "freq-XNN.txt" file of the current season, from http://www.eibispace.de/ (free to copy, distribute and use in
             third-party software). A new one comes out at the end of March and of October: run this again and publish.
navaids.csv  from https://ourairports.com/data/ (public domain)
"""
import csv, os, re, sys, collections
eibi, navaids = sys.argv[1:3]
raw = open(eibi, encoding="latin-1").read().replace("\r", "")
until = re.search(r"Valid .*? - (\w+) (\d+), (\d{4})", raw)
MONTH = "January February March April May June July August September October November December".split()
until = "%s-%02d-%02d" % (until[3], MONTH.index(until[1]) + 1, int(until[2]))

# Already in the hand-made table, with translated names and exact offsets
SKIP = re.compile(r"HFDL|EFR Tele|DWD |Shannon Volmet|RAF Volmet|StPeterbg Volmet|Rostov Volmet|GYA North|SWA18|NMF Fax|The Buzzer|Squeaky|US Air Force Mess|SAQ |Channel Marker|RFID|Search and Rescue|NAVTEX")
AIR = re.compile(r"Volmet|Aeradio|(Gander|Santa Maria|Iceland|Auckland|Brisbane|New York|San Francisco|Tokyo|Tahiti|Nadi|Naha|Dakar|Piarco|Colombo|Chennai|Delhi|Kolkata|Mumbai|Mogadishu|Bodo) (Radio|R\.)|Seychelles Control")
WEATHER = re.compile(r"Fax|Meteo\b|Meterolog|Central Weather")
SEA = re.compile(r"USCG|Coast ?guard|Coastgd|CROSS|Romaradio|Olimpia Radio|TAH Turk|Telenor|Lyngby|Malin Head|Valentia|Reykjavik Radio|Bjørnøya|Stockholm Radio|Taupo|Cape Town Radio|Charleville QL|Wiluna WA|Oostende|Bermuda Harbor|Varna|Arrecife|Las Palmas|Cabo |Coruña|EAO |Valencia Radio|WLO |Duyen Hai|^(V[A-Z]{2}|CB[A-Z]|XS[A-Z]|K[FLP][A-Z]|JFE|HL[A-Z]) ")
VIETNAM = re.compile(r"Radio( XV.)?$|R\.XVS$")
MIL = re.compile(r"Ejercito|French N|PFC Navy|US Navy|Russian Navy|Israeli Navy|Trenton Military|CFH ")
ODD = re.compile(r"Spy Numbers|FGKT|Jammer|Unknown Station")
HAM = re.compile(r"OK0EU|IRTS|NZART|WA0RCR|Radio DARC")
CC = dict(p.split(":") for p in """AFS:ZA ALG:DZ ALS:US ARG:AR AUS:AU AZR:PT B:BR BEL:BE BER:BM BOL:BO BUL:BG CAN:CA CHL:CL CHN:CN CLM:CO CLN:LK CNR:ES CTI:CI CUB:CU CVA:VA CYM:KY CZE:CZ D:DE
DNK:DK E:ES EQA:EC ETH:ET F:FR FIN:FI FJI:FJ G:GB GRC:GR GUM:GU HKG:HK HNG:HU HOL:NL HWA:US I:IT IND:IN INS:ID IRL:IE IRN:IR ISL:IS ISR:IL J:JP KEN:KE KGZ:KG KOR:KR KRE:KP KWT:KW LBR:LR MDG:MG MEX:MX
MLA:MY MLI:ML MRT:MQ MYA:MM NCG:NI NOR:NO NZL:NZ OCE:PF PAK:PK PHL:PH POL:PL PRU:PE PTR:PR ROU:RO RUS:RU S:SE SEN:SN SEY:SC SLM:SB SNG:SG SOM:SO SUI:CH SVK:SK SWZ:SZ TCD:TD THA:TH TRD:TT TUN:TN TUR:TR
TWN:TW UKR:UA USA:US UZB:UZ VTN:VN VUT:VU CLA:-- XUU:--""".split())
DAY = {d: i for i, d in enumerate(("Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"))}

def days(s):
    """Bit mask, Monday = 1; 0 = irregular or only on some dates."""
    if not s or s in ("USB", "LSB"): return 127
    if s in ("irr", "alt") or not re.fullmatch(r"[1-7]+|(Mo|Tu|We|Th|Fr|Sa|Su|[-,])+", s): return 0
    if s.isdigit(): return sum(1 << int(c) - 1 for c in set(s))
    m = 0
    for p in re.findall(r"(\w\w)-(\w\w)|(\w\w)", s):
        if p[2]: m |= 1 << DAY[p[2]]; continue
        i = DAY[p[0]]
        while True:
            m |= 1 << i
            if i == DAY[p[1]]: break
            i = (i + 1) % 7
    return m

rows = collections.OrderedDict(); missing = set(); n = 0
for l in raw.split("\n"):
    m = re.match(r"^(\d+(?:\.\d+)?)\s+(\d{4})-(\d{4})\s", l)
    if not m: continue
    d, itu, name, lang = l[24:29].strip(), l[30:33].strip(), " ".join(l[34:59].split()), (l[59:64].split() or [""])[0]
    if SKIP.search(name) or lang in ("-HF", "-TS") or not 10 <= float(m[1]) <= 32000: continue
    if itu not in CC: missing.add(itu); continue
    mode = "USB"
    if HAM.search(name): g = "ham"; mode = "CW" if lang == "-CW" else "LSB" if float(m[1]) < 9000 else "AM"
    elif ODD.search(name): g = "odd"; mode = "AM" if "Jammer" in name else "USB"
    elif MIL.search(name): g = "military"
    elif WEATHER.search(name): g = "weather"; mode = "USB -1.9" if "Fax" in name else "USB"
    elif AIR.search(name): g = "air"
    elif SEA.search(name) or itu == "VTN" and VIETNAM.search(name): g = "sea"
    else: g = "broadcast"; mode = "USB" if "USB" in name else "AM"
    if lang == "-CW": mode = "CW"
    if lang == "-TY": mode = "USB -1.5"
    if d == "LSB": mode = "LSB"
    name = re.sub(r"\s*\bDIGITAL$", " (DRM)", name).replace("|", "/")
    slots = rows.setdefault((g, mode, CC[itu], name), collections.OrderedDict()).setdefault(m[1], set())
    a, b = (int(t[:2]) * 60 + int(t[2:]) for t in (m[2], m[3]))
    slots.add((days(d), a, b)); n += 1
if missing: print("countries without a code, left out:", sorted(missing), file=sys.stderr)

def merge(slots):
    """Consecutive programmes of the same station become one stretch."""
    out = []
    for mask in sorted({s[0] for s in slots}, reverse=True):
        t = []
        for _, a, b in sorted(s for s in slots if s[0] == mask):
            if t and a <= t[-1][1] and b > a: t[-1][1] = max(t[-1][1], b)
            else: t.append([a, b])
        out += [(mask, a, b) for a, b in t]
    return out

def show(slots):
    s = merge(slots)
    if s == [(127, 0, 1440)]: return ""
    return "@" + ",".join("%s%02d%02d%02d%02d" % ("" if m == 127 else "%d/" % m, a // 60, a % 60, b // 60, b % 60) for m, a, b in s)

lines = ["%s|%s|%s|%s|%s" % (g, mode, c, name, " ".join(k + show(v) for k, v in f.items())) for (g, mode, c, name), f in rows.items()]
beacons = collections.defaultdict(set)
for r in csv.DictReader(open(navaids, encoding="utf8")):
    k = int(r["frequency_khz"] or 0)
    if r["type"].startswith("NDB") and 190 <= k <= 1800 and r["iso_country"] and re.fullmatch(r"[A-Z0-9]{1,4}", r["ident"]):
        beacons[r["iso_country"]].add((k, r["ident"], re.sub(r"[\s|@:\"\\]+", "_", r["name"].strip())))
for c in sorted(beacons): lines.append("ndb|USB -1.5|%s||%s" % (c, " ".join("%d:%s_%s" % b for b in sorted(beacons[c]))))
assert not any('"""' in l or "\\" in l for l in lines)
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sources", "ModeCore", "KnownData.swift")
with open(out, "w", encoding="utf8") as f:
    f.write('// Made by scripts/known.py: do not edit by hand.\n// Schedules: EiBi, http://www.eibispace.de/ (free to copy and distribute). Aeronautical beacons: OurAirports, public domain.\n'
            '// group|mode and offset|country|name|kHz[:label][@[days/]hhmmhhmm,…] …\nenum KnownData {\n    /// Last day of the schedules.\n    static let until = "%s"\n    static let rows = """\n%s\n"""\n}\n' % (until, "\n".join(lines)))
c = collections.Counter()
for (g, *_), f in rows.items(): c[g] += len(f)
print(n, "programmes →", dict(c), "; beacons", sum(map(len, beacons.values())), "; until", until, "; bytes", os.path.getsize(out))
