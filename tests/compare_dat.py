"""Vergleicht CalculiX-.dat-Ausgaben mit Referenz (.dat.ref) oder einem zweiten Lauf.
Aufruf: python3 compare_dat.py <liste> <dirA> [<dirB>]   (ohne dirB: gegen .dat.ref in dirA)
Fehlermass je Test: max |a-b| / max(|b|, 1e-6 * max|b| der Datei)."""
import re, sys, os
num = re.compile(r'[-+]?\d*\.\d+(?:[eE][-+]?\d+)?|[-+]?\d+[eE][-+]?\d+')

def nums(p):
    with open(p, errors='ignore') as f:
        return [[float(x) for x in num.findall(l)] for l in f if num.search(l)]

def err(a, b):
    if len(a) != len(b): return None, 'Zeilenzahl %d/%d' % (len(a), len(b))
    flat = [abs(v) for r in b for v in r] or [0]
    floor = max(1e-6 * max(flat), 1e-12)
    m = 0.0
    for ra, rb in zip(a, b):
        if len(ra) != len(rb): return None, 'Spaltenzahl'
        for x, y in zip(ra, rb): m = max(m, abs(x - y) / max(abs(y), floor))
    return m, ''

def main():
    lst, A = sys.argv[1], sys.argv[2]; B = sys.argv[3] if len(sys.argv) > 3 else None
    res = []
    for j in open(lst).read().split():
        pa = os.path.join(A, j + '.dat'); pb = os.path.join(B, j + '.dat') if B else pa + '.ref'
        if not (os.path.exists(pa) and os.path.exists(pb)): res.append((j, None, 'fehlt')); continue
        e, why = err(nums(pa), nums(pb)); res.append((j, e, why))
    ok = [r for r in res if r[1] is not None and r[1] < 1e-3]
    print('Tests %d, ok (<1e-3) %d' % (len(res), len(ok)))
    for j, e, why in sorted(res, key=lambda r: -(r[1] if r[1] is not None else 9)):
        if e is None or e >= 1e-3: print('  %-28s %s %s' % (j, '%.2e' % e if e is not None else '-', why))

if __name__ == '__main__':
    assert err([[1.0, 2.0]], [[1.0, 2.0]])[0] == 0 and err([[1.1]], [[1.0]])[0] > 0.09
    main()
