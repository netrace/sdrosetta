"""Do two systems make the same signals from the same seeds, and how many a minute? compare.py FOLDER_A FOLDER_B"""
import csv, glob, os, sys

def load(d):
    rows, sound = [], b''
    for p in sorted(glob.glob(os.path.join(d, 'same', '*.csv'))):
        rows += list(csv.DictReader(open(p, newline=''))); sound += open(p[:-4] + '.ulaw', 'rb').read()
    return rows, sound

a, b = (load(d) for d in sys.argv[1:3])
if not a[0] or not b[0]: sys.exit('one of the two made nothing')
n = len(a[1]) // len(a[0]); equal = near = worst = 0; keys = [k for k in a[0][0] if not k.startswith('app')]
for i, (p, q) in enumerate(zip(a[0], b[0])):
    x, y = a[1][i * n:(i + 1) * n], b[1][i * n:(i + 1) * n]; s = lambda v: v - 256 if v > 127 else v
    d = max((abs(s(u) - s(v)) for u, v in zip(x, y)), default=0); worst = max(worst, d); equal += d == 0; near += d == 1
    if d > 1 or any(p[k] != q[k] for k in keys) or p['app_15s'] != q['app_15s']:
        print(p['seed'], p['label'], p['detail'], 'largest step', d, '| labels equal', all(p[k] == q[k] for k in keys), '| app:', p['app_15s'] or '-', '/', q['app_15s'] or '-')
print(f'{len(a[0])} and {len(b[0])} signals of {n} bytes: {equal} equal to the byte, {near} that differ by one step at most, largest step {worst} of 127')
