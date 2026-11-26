"""Testkorpus fuer CalculiX-Solver: sammeln, nach Funktion einsortieren, mit zwei Solvern rechnen, vergleichen.
  python3 corpus.py collect            -> cases.json (Fall = Ordner + Jobname + Quelle + Funktionen + Referenz)
  python3 corpus.py run <tag> <exe> [P] -> runs/<tag>/<fall>/..., runs/<tag>.json (rc, Zeit)
  python3 corpus.py report <tagA> <tagB> -> Tabelle je Funktion: A gegen Referenz, B gegen Referenz, A gegen B
Referenz: .dat.ref (CalculiX-Suite), sonst Ergebnis von <tagB> (SPOOLES, Upstream-Loeser)."""
import os, re, sys, json, glob, shutil, subprocess, time
from concurrent.futures import ThreadPoolExecutor
H = os.path.expanduser('~/Documents/FEA')
SRC = {'suite': H + '/ccx_tests/CalculiX/ccx_2.24/test',
       'freecad': H + '/ccx_corpus/freecad/src/Mod/Fem/femtest/data/calculix',
       'examples': H + '/ccx_corpus/CalculiX-Examples',
       'extra': H + '/ccx_corpus/extra'}
FEAT = [  # (Funktion, Regex auf Deck, erst ab Zeilenanfang '*')
    ('Statik linear', r'^\*STATIC'), ('NLGEOM', r'^\*STEP.*NLGEOM'), ('Plastizitaet', r'^\*(PLASTIC|CYCLIC HARDENING|DEFORMATION PLASTICITY)'),
    ('Hyperelastisch', r'^\*HYPER(ELASTIC|FOAM)'), ('Kriechen/Visko', r'^\*(CREEP|VISCO)'), ('Mohr-Coulomb', r'^\*MOHR COULOMB'),
    ('Kontakt', r'^\*CONTACT PAIR'), ('Reibung', r'^\*FRICTION'), ('Tie', r'^\*TIE'), ('MPC/Kopplung', r'^\*(EQUATION|MPC|COUPLING|DISTRIBUTING|KINEMATIC|RIGID BODY)'),
    ('Frequenz', r'^\*FREQUENCY'), ('Beulen', r'^\*BUCKLE'), ('Dynamik direkt', r'^\*DYNAMIC'), ('Modale Dynamik', r'^\*MODAL DYNAMIC'),
    ('Harmonisch', r'^\*STEADY STATE DYNAMICS'), ('Komplexe Frequenz', r'^\*COMPLEX FREQUENCY'), ('Waerme', r'^\*HEAT TRANSFER'),
    ('Thermomechanik', r'^\*(COUPLED|UNCOUPLED) TEMPERATURE'), ('Zyklische Symmetrie', r'^\*CYCLIC SYMMETRY MODEL'),
    ('Composite', r'^\*SHELL SECTION.*COMPOSITE'), ('Orthotrop/Aniso', r'^\*ELASTIC.*TYPE *= *(ORTHO|ENGINEERING|ANISO)'),
    ('Balken', r'TYPE *= *B3[12]'), ('Schale', r'TYPE *= *S[34683]'), ('Axialsymm.', r'TYPE *= *CAX'), ('Ebene Spannung/Dehnung', r'TYPE *= *CP[SE]'),
    ('Feder/Daempfer', r'^\*(SPRING|DASHPOT)'), ('Fluid/Netzwerk', r'^\*(FLUID SECTION|CFD)'), ('Elektromagnetik', r'^\*ELECTROMAGNETICS'),
    ('Submodell', r'^\*SUBMODEL'), ('Sensitivitaet/Opt.', r'^\*(SENSITIVITY|DESIGN VARIABLES)'), ('User-Material', r'^\*USER MATERIAL'),
    ('Substruktur', r'^\*(SUBSTRUCTURE|MATRIX ASSEMBLE)'), ('Vorspannung', r'^\*PRE-TENSION'), ('Rissfortschritt', r'^\*CRACK PROPAGATION'),
    ('Strahlung', r'^\*(RADIATE|VIEWFACTOR)'), ('Greensfunktion', r'^\*GREEN'), ('Gap', r'^\*GAP'),
]

def deck(path):
    """Deck inkl. *INCLUDE-Dateien (Grossbuchstaben) als Text."""
    out = []
    try:
        for l in open(path, errors='ignore'):
            out.append(l.upper())
            m = re.match(r'\*INCLUDE.*INPUT *= *([^,\s]+)', l, re.I)
            if m:
                p = os.path.join(os.path.dirname(path), m.group(1).strip())
                if os.path.exists(p) and os.path.getsize(p) < 5e7: out.append(open(p, errors='ignore').read().upper())
    except OSError: pass
    return ''.join(out)

def collect():
    cases = []
    for src, root in SRC.items():
        for p in sorted(glob.glob(root + '/**/*.inp', recursive=True)):
            job = os.path.basename(p)[:-4]; d = os.path.dirname(p)
            txt = deck(p)
            if not re.search(r'^\*STEP', txt, re.M): continue          # nur Netz/Include
            feats = [f for f, rx in FEAT if re.search(rx, txt, re.M)]
            ref = p[:-4] + '.dat.ref'
            cases.append(dict(id=f'{src}:{os.path.relpath(p, root)[:-4]}', src=src, dir=d, job=job, feats=feats,
                              ref=ref if os.path.exists(ref) and os.path.getsize(ref) > 0 else None))
    json.dump(cases, open('cases.json', 'w'), indent=0)
    cnt = {}
    for c in cases:
        for f in c['feats']: cnt[f] = cnt.get(f, 0) + 1
    print(len(cases), 'Faelle'); [print(f'  {f:24s} {cnt.get(f, 0)}') for f, _ in FEAT]

def run_one(tag, exe, c, threads, solver):
    w = os.path.join('runs', tag, c['id'].replace(':', '__').replace('/', '__'))
    if os.path.exists(w): shutil.rmtree(w)
    os.makedirs(w)
    # ponytail: nur das Deck kopieren, alles andere verlinken (frueher copytree je Fall -> 114 GB fuer 775 Faelle)
    for f in os.listdir(c['dir']):
        src = os.path.join(c['dir'], f)
        if f == c['job'] + '.inp' or not os.path.isfile(src) or f.endswith(('.frd', '.dat', '.ref', '.png', '.pdf')): continue
        os.symlink(src, os.path.join(w, f))
    s = open(os.path.join(c['dir'], c['job'] + '.inp'), errors='ignore').read()
    if solver:  # SOLVER= setzen: vorhandene ersetzen, fehlende an Analyse-Schluesselwoerter anhaengen
        s = re.sub(r'SOLVER *= *[A-Z ]+?(?=,|\n)', 'SOLVER=' + solver, s, flags=re.I)
        s = re.sub(r'^(\*(?:STATIC|FREQUENCY|BUCKLE|DYNAMIC|HEAT TRANSFER|COUPLED TEMPERATURE-DISPLACEMENT|'
                   r'UNCOUPLED TEMPERATURE-DISPLACEMENT|STEADY STATE DYNAMICS|COMPLEX FREQUENCY|SENSITIVITY|GREEN)\b)'
                   r'(?![^\n]*SOLVER)([^\n]*)$', r'\1, SOLVER=' + solver + r'\2', s, flags=re.I | re.M)
    open(os.path.join(w, c['job'] + '.inp'), 'w').write(s)
    env = dict(os.environ, OMP_NUM_THREADS=str(threads), CCX_NPROC_EQUATION_SOLVER=str(threads))
    t = time.time()
    try:
        r = subprocess.run([exe, '-i', c['job']], cwd=w, env=env, stdout=open(os.path.join(w, '_out.txt'), 'w'),
                           stderr=subprocess.STDOUT, timeout=900).returncode
    except subprocess.TimeoutExpired: r = 'timeout'
    for f in os.listdir(w):  # Platz: nur .dat, .inp, Log behalten
        p = os.path.join(w, f)
        if os.path.islink(p) or f.endswith(('.frd', '.12d', '.rout', '.rin', '.eig', '.mtx', '.sen')): os.remove(p)
    return c['id'], r, round(time.time() - t, 2)

def run(tag, exe, P=4, solver=None):
    cases = json.load(open('cases.json'))
    with ThreadPoolExecutor(P) as ex:
        res = list(ex.map(lambda c: run_one(tag, exe, c, 2, solver), cases))
    json.dump({i: [r, t] for i, r, t in res}, open(f'runs/{tag}.json', 'w'))
    print(tag, 'fertig,', sum(1 for _, r, _ in res if r != 0), 'mit rc != 0')

NUM = re.compile(r'[-+]?\d*\.\d+(?:[eE][-+]?\d+)?|[-+]?\d+[eE][-+]?\d+')
def nums(p):
    try: return [[float(x) for x in NUM.findall(l)] for l in open(p, errors='ignore') if NUM.search(l)]
    except OSError: return None

def err(a, b):
    """max |a-b| / max(|b|, 1e-6 * max|b| der Datei, 1e-4 * max|b| derselben Spalte); None = nicht vergleichbar.
    Untergrenzen: Rundungsrauschen bei Werten nahe null (z. B. 1e-21 neben 1e-5) ist kein Fehler."""
    if a is None or b is None or len(a) != len(b) or not b: return None
    cm = {}; fm = max([abs(v) for r in b for v in r] or [0.0])
    for r in b:
        for j, v in enumerate(r): cm[(len(r), j)] = max(cm.get((len(r), j), 0.0), abs(v))
    m = 0.0
    for ra, rb in zip(a, b):
        if len(ra) != len(rb): return None
        for j, (x, y) in enumerate(zip(ra, rb)):
            m = max(m, abs(x - y) / max(abs(y), 1e-6 * fm, 1e-4 * cm[(len(rb), j)], 1e-12))
    return m

def report(A, B, tol=1e-3):
    cases = json.load(open('cases.json')); ra = json.load(open(f'runs/{A}.json')); rb = json.load(open(f'runs/{B}.json'))
    dat = lambda tag, c: nums(os.path.join('runs', tag, c['id'].replace(':', '__').replace('/', '__'), c['job'] + '.dat'))
    rows, bad = {}, []
    for c in cases:
        a, b = dat(A, c), dat(B, c); ref = nums(c['ref']) if c['ref'] else None
        okA = ra[c['id']][0] == 0; okB = rb[c['id']][0] == 0
        eAB = err(a, b); eAR = err(a, ref) if ref else None; eBR = err(b, ref) if ref else None
        same = (okA == okB) and (eAB is not None and eAB < tol or (not a and not b))
        for f in c['feats'] or ['(ohne)']:
            r = rows.setdefault(f, [0, 0, 0, 0, 0]); r[0] += 1; r[1] += same
            if ref: r[2] += 1; r[3] += (eAR is not None and eAR < tol); r[4] += (eBR is not None and eBR < tol)
        if not same: bad.append((c['id'], ra[c['id']][0], rb[c['id']][0], eAB, eAR, eBR))
    print(f'{"Funktion":24s} {"Faelle":>6s} {"A=B":>6s} {"mitRef":>6s} {"A ok":>6s} {"B ok":>6s}')
    for f, _ in FEAT + [('(ohne)', '')]:
        if f in rows: print(f'{f:24s} ' + ' '.join(f'{v:6d}' for v in rows[f]))
    print(f'\nAbweichungen A gegen B ({len(bad)}): id rcA rcB err(A,B) err(A,Ref) err(B,Ref)')
    for x in bad: print('  ', x[0], x[1], x[2], *['-' if v is None else '%.1e' % v for v in x[3:]])

if __name__ == '__main__':
    assert err([[1.0]], [[1.0]]) == 0 and err([[1.1]], [[1.0]]) > 0.09 and err([[1]], [[1, 2]]) is None
    assert err([[1e2, 2e-8], [1e2, 5.0]], [[1e2, -1e-8], [1e2, 5.0]]) < 1e-3
    os.makedirs('runs', exist_ok=True)
    cmd = sys.argv[1]
    if cmd == 'collect': collect()
    elif cmd == 'run': run(sys.argv[2], sys.argv[3], int(sys.argv[4]) if len(sys.argv) > 4 else 4, sys.argv[5] if len(sys.argv) > 5 else None)
    elif cmd == 'report': report(sys.argv[2], sys.argv[3])
