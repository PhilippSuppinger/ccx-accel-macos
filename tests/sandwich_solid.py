"""Sandwich strip as solid model (C3D8I), same data as sandwich.py, 1 element per face sheet, nzc elements through the core.
Aufruf: python3 sandwich_solid.py <name> <deckwinkel> [nzc]"""
import sys, math
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from sandwich import L, B, Q, E1, E2, G12, NU12, EC, NUC, C, TL, ref, orient

def write(name, ang, nzc=6, nx=100, ny=10):
    t = 2 * TL
    zs = [0.0, t] + [t + C * k / nzc for k in range(1, nzc + 1)] + [t + C + t]
    nz = len(zs) - 1
    nid = lambda i, j, k: 1 + i + (nx + 1) * (j + (ny + 1) * k)
    with open(name + '.inp', 'w') as f:
        f.write('*NODE,NSET=NALL\n')
        for k, z in enumerate(zs):
            for j in range(ny + 1):
                for i in range(nx + 1):
                    f.write(f'{nid(i,j,k)},{L*i/nx:.6f},{B*j/ny:.6f},{z - (t + C/2 + 0):.6f}\n')
        sets = {'FACE': [], 'CORE': []}; e = 0
        f.write('*ELEMENT,TYPE=C3D8I,ELSET=EALL\n')
        for k in range(nz):
            for j in range(ny):
                for i in range(nx):
                    e += 1
                    f.write(f'{e},' + ','.join(map(str, [nid(i,j,k), nid(i+1,j,k), nid(i+1,j+1,k), nid(i,j+1,k),
                            nid(i,j,k+1), nid(i+1,j,k+1), nid(i+1,j+1,k+1), nid(i,j+1,k+1)])) + '\n')
                    sets['FACE' if k in (0, nz - 1) else 'CORE'].append(e)
        for s, l in sets.items(): f.write(f'*ELSET,ELSET={s}\n' + ''.join(f'{x},\n' for x in l))
        kmid = 1 + nzc // 2  # Knotenebene Kernmitte
        bot = lambda i: [nid(i, j, k) for j in range(ny + 1) for k in range(nz + 1)]
        f.write('*NSET,NSET=LEFT\n' + ''.join(f'{x},\n' for x in bot(0)))
        f.write('*NSET,NSET=RIGHT\n' + ''.join(f'{x},\n' for x in bot(nx)))
        f.write('*NSET,NSET=MID\n' + ''.join(f'{nid(nx//2, j, kmid)},\n' for j in range(ny + 1)))
        f.write(f'*NSET,NSET=PIN\n{nid(0,0,kmid)},\n*NSET,NSET=X0\n{nid(nx,0,kmid)},\n')
        f.write(orient('OF', ang))
        f.write(f'*MATERIAL,NAME=CFK\n*ELASTIC,TYPE=ENGINEERING CONSTANTS\n{E1},{E2},{E2},{NU12},{NU12},0.45,{G12},{G12}\n3500.,0\n')
        f.write(f'*MATERIAL,NAME=KERN\n*ELASTIC\n{EC},{NUC}\n')
        f.write('*SOLID SECTION,ELSET=FACE,MATERIAL=CFK,ORIENTATION=OF\n*SOLID SECTION,ELSET=CORE,MATERIAL=KERN\n')
        f.write('*BOUNDARY\nLEFT,3,3\nRIGHT,3,3\nPIN,1,2\nX0,2,2\n*STEP\n*STATIC\n*DLOAD\n')
        top = [e for e in sets['FACE'] if e > nx * ny]  # top face sheet, face 2 = top side for C3D8
        f.write(''.join(f'{x},P2,{Q}\n' for x in top))
        f.write('*NODE PRINT,NSET=MID\nU\n*END STEP\n')

if __name__ == '__main__':
    name, ang = sys.argv[1], int(sys.argv[2]); nzc = int(sys.argv[3]) if len(sys.argv) > 3 else 6
    write(name, ang, nzc); print(name, ang, 'Referenz', ref(ang))
