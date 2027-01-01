"""Counts the signals of the three sets by kind and strength, and looks for a seed in two sets: count.py FOLDER (one folder a set). Never prints what the recogniser said."""
import collections, csv, glob, os, sys
sets = {}
for s in ('learn', 'choose', 'exam'):
    rows = [r for p in sorted(glob.glob(os.path.join(sys.argv[1], s, '**', '*.csv'), recursive=True)) for r in csv.DictReader(open(p, newline=''))]
    seeds = [int(r['seed']) for r in rows]; sets[s] = set(seeds)
    bins = [-18, -15, -10, -5, 0, 5, 10, 15.1]; n = collections.Counter((r['label'], sum(float(r['db']) >= b for b in bins) - 1) for r in rows)
    print(f'\n{s}: {len(rows)} signals, seeds {min(seeds)}-{max(seeds)}, twice the same: {len(seeds) - len(set(seeds))}, fading {sum(float(r["spread"]) > 0 for r in rows)}, harder {sum(float(r["spread"]) >= 3 for r in rows)}')
    print('dB from'.ljust(14) + ''.join(f'{b:>6g}' for b in bins[:-1]) + '   all')
    for l in sorted({r['label'] for r in rows}): print(l.ljust(14) + ''.join(f'{n[l, i]:6d}' for i in range(len(bins) - 1)) + f'{sum(v for (a, _), v in n.items() if a == l):6d}')
both = (sets['learn'] & sets['choose']) | (sets['learn'] & sets['exam']) | (sets['choose'] & sets['exam'])
print('\nseeds in two sets:', len(both)); sys.exit(1 if both else 0)
