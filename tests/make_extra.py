"""Ergaenzt duenn besetzte Funktionen um Varianten (Lastfaktor) und eigene Faelle -> extra/.
Varianten: Zahlenwert am Zeilenende in *CLOAD/*DLOAD/*BOUNDARY/*CFLUX/*DFLUX-Datenzeilen * Faktor."""
import os, re, shutil, glob, subprocess
H = os.path.expanduser('~/Documents/FEA'); S = H + '/ccx_tests/CalculiX/ccx_2.24/test'; X = H + '/ccx_corpus/extra'
os.makedirs(X, exist_ok=True)
LOADKW = re.compile(r'^\*(CLOAD|DLOAD|BOUNDARY|CFLUX|DFLUX)', re.I)

def variant(job, fac, tag):
    src = open(f'{S}/{job}.inp', errors='ignore').read().splitlines(); out = []; inload = False
    for l in src:
        if l.startswith('*'): inload = bool(LOADKW.match(l)); out.append(l); continue
        if inload and l.strip() and not l.startswith('**'):
            p = [q.strip() for q in l.split(',')]
            try:
                v = float(p[-1])
                if v != 0 and len(p) >= 3: p[-1] = repr(v * fac)
            except ValueError: pass
            l = ','.join(p)
        out.append(l)
    d = f'{X}/{job}_{tag}'; os.makedirs(d, exist_ok=True)
    for f in glob.glob(f'{S}/*'):  # Include-Dateien mitnehmen (klein)
        if not f.endswith(('.inp', '.ref', '.dat', '.frd')) and os.path.getsize(f) < 2e6: shutil.copy(f, d)
    for f in re.findall(r'INPUT *= *([^\s,]+)', '\n'.join(src), re.I):
        if os.path.exists(f'{S}/{f}'): shutil.copy(f'{S}/{f}', d)
    open(f'{d}/{job}_{tag}.inp', 'w').write('\n'.join(out) + '\n')

for job in ['beamnh', 'beamog', 'beamhf', 'mohr1', 'mohr2', 'rotor', 'rotor2', 'induction', 'induction2']:
    for fac, tag in ((0.5, 'f05'), (1.5, 'f15')): variant(job, fac, tag)

# eigene Composite-Faelle (Sandwichstreifen, verifiziert gegen Sandwichtheorie/Volumenmodell)
os.makedirs(f'{X}/sandwich', exist_ok=True)
for a in (0, 90, 45, 30):
    subprocess.run(['python3', f'{H}/ccx_tests/sandwich.py', f'sw{a}', str(a), '40', '6'], cwd=f'{X}/sandwich', check=True)
print('extra:', len(glob.glob(f'{X}/**/*.inp', recursive=True)), 'Decks')
