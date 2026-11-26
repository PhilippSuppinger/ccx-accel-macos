"""Kragbalken (C3D8I) als CalculiX-Deck mit analytischer Referenz (Timoshenko).
Aufruf: python3 cantilever.py <name> <nx> <ny> <nz>  -> <name>.inp, druckt Referenz-Durchbiegung [mm].
L=1000, b=h=100 mm, S235-Stahl, Endlast P=10 kN in -z (gleichmaessig auf Endflaeche)."""
import sys
L, B, H, E, NU, P = 1000.0, 100.0, 100.0, 210000.0, 0.3, 10000.0

def ref():
    I = B * H**3 / 12; G = E / (2 * (1 + NU)); A = B * H
    return P * L**3 / (3 * E * I) + P * L / (5 / 6 * G * A)

def write(name, nx, ny, nz):
    nid = lambda i, j, k: 1 + i + (nx + 1) * (j + (ny + 1) * k)
    with open(name + '.inp', 'w') as f:
        f.write('*NODE, NSET=NALL\n')
        for k in range(nz + 1):
            for j in range(ny + 1):
                for i in range(nx + 1):
                    f.write(f'{nid(i,j,k)}, {L*i/nx:.6f}, {B*j/ny:.6f}, {H*k/nz:.6f}\n')
        f.write('*ELEMENT, TYPE=C3D8I, ELSET=EALL\n')
        e = 0
        for k in range(nz):
            for j in range(ny):
                for i in range(nx):
                    e += 1
                    n = [nid(i,j,k), nid(i+1,j,k), nid(i+1,j+1,k), nid(i,j+1,k),
                         nid(i,j,k+1), nid(i+1,j,k+1), nid(i+1,j+1,k+1), nid(i,j+1,k+1)]
                    f.write(f'{e}, ' + ', '.join(map(str, n)) + '\n')
        fix = [nid(0, j, k) for k in range(nz + 1) for j in range(ny + 1)]
        tip = [nid(nx, j, k) for k in range(nz + 1) for j in range(ny + 1)]
        f.write('*NSET, NSET=FIX\n' + ''.join(f'{n},\n' for n in fix))
        f.write('*NSET, NSET=TIP\n' + ''.join(f'{n},\n' for n in tip))
        f.write(f'*MATERIAL, NAME=ST\n*ELASTIC\n{E}, {NU}\n*SOLID SECTION, ELSET=EALL, MATERIAL=ST\n')
        f.write('*BOUNDARY\nFIX, 1, 3\n*STEP\n*STATIC\n*CLOAD\n')
        # konsistente Knotenkraefte fuer bilineare Endflaeche: Gewichte 1/2/4 (Ecke/Kante/innen)
        w = {}
        for k in range(nz + 1):
            for j in range(ny + 1):
                w[nid(nx, j, k)] = (1 if j in (0, ny) else 2) * (1 if k in (0, nz) else 2)
        s = sum(w.values())
        f.write(''.join(f'{n}, 3, {-P*v/s:.8f}\n' for n, v in w.items()))
        f.write('*NODE PRINT, NSET=TIP\nU\n*END STEP\n')
    return 3 * (nx + 1) * (ny + 1) * (nz + 1)

if __name__ == '__main__':
    name, nx, ny, nz = sys.argv[1], *map(int, sys.argv[2:5])
    dof = write(name, nx, ny, nz)
    print(name, 'DOF', dof, 'Referenz u_z = %.4f mm' % -ref())
