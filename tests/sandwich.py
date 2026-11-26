"""Sandwich strip (S8R, *SHELL SECTION COMPOSITE) with analytical reference (sandwich beam theory).
Aufruf: python3 sandwich.py <name> <deckwinkel> [nx ny]   z.B. 0, 90, 45 (Decklagen +w/-w/Kern/-w/+w)
Streifen L=500 x b=50, beidseitig gelenkig, Flaechenlast q=0.01 MPa.
Face sheets CFRP UD (E1=135000, E2=10000, G12=5000, nu12=0.3), each 2 x 0.5 mm; core PU foam E=70, nu=0.3, c=20 mm.
Reference (0/90 deg only): w = 5 q b L^4 /(384 D) + q b L^2 /(8 S), D = Ef b t d^2/2 + Ef b t^3/6, S = Gc b d^2/c."""
import sys, math
L, B, Q = 500.0, 50.0, 0.01
E1, E2, G12, NU12 = 135000.0, 10000.0, 5000.0, 0.3
EC, NUC, C, TL = 70.0, 0.3, 20.0, 0.5

def ref(ang):
    ef = {0: E1, 90: E2}.get(ang)
    if ef is None: return None
    t = 2 * TL; d = C + t; gc = EC / (2 * (1 + NUC))
    D = ef * B * t * d**2 / 2 + ef * B * t**3 / 6; S = gc * B * d**2 / C
    return 5 * Q * B * L**4 / (384 * D) + Q * B * L**2 / (8 * S)

def orient(name, deg):
    a = math.radians(deg)
    return f'*ORIENTATION,NAME={name},SYSTEM=RECTANGULAR\n{math.cos(a):.8f},{math.sin(a):.8f},0,{-math.sin(a):.8f},{math.cos(a):.8f},0\n'

def write(name, ang, nx=100, ny=10):
    nid = {}
    def n(i, j):
        if (i, j) not in nid: nid[(i, j)] = len(nid) + 1
        return nid[(i, j)]
    els = []
    for i in range(nx):
        for j in range(ny):
            I, J = 2 * i, 2 * j
            els.append([n(I, J), n(I+2, J), n(I+2, J+2), n(I, J+2), n(I+1, J), n(I+2, J+1), n(I+1, J+2), n(I, J+1)])
    with open(name + '.inp', 'w') as f:
        f.write('*NODE,NSET=NALL\n' + ''.join(f'{k},{L*i/(2*nx):.6f},{B*j/(2*ny):.6f},0\n' for (i, j), k in nid.items()))
        f.write('*ELEMENT,TYPE=S8R,ELSET=EALL\n' + ''.join(f'{e},' + ','.join(map(str, c)) + '\n' for e, c in enumerate(els, 1)))
        f.write('*NSET,NSET=LEFT\n' + ''.join(f'{k},\n' for (i, j), k in nid.items() if i == 0))
        f.write('*NSET,NSET=RIGHT\n' + ''.join(f'{k},\n' for (i, j), k in nid.items() if i == 2 * nx))
        f.write('*NSET,NSET=MID\n' + ''.join(f'{k},\n' for (i, j), k in nid.items() if i == nx))
        f.write(f'*NSET,NSET=PIN\n{nid[(0, 0)]},\n')
        f.write(orient('OP', ang) + orient('OM', -ang) + orient('O0', 0))
        f.write(f'*MATERIAL,NAME=CFK\n*ELASTIC,TYPE=ENGINEERING CONSTANTS\n{E1},{E2},{E2},{NU12},{NU12},0.45,{G12},{G12}\n3500.,0\n')
        f.write(f'*MATERIAL,NAME=KERN\n*ELASTIC\n{EC},{NUC}\n')
        f.write(f'*SHELL SECTION,ELSET=EALL,COMPOSITE\n{TL},,CFK,OP\n{TL},,CFK,OM\n{C},,KERN,O0\n{TL},,CFK,OM\n{TL},,CFK,OP\n')
        f.write('*BOUNDARY\nLEFT,3,3\nRIGHT,3,3\nPIN,1,2\n*NSET,NSET=X0\n' + f'{nid[(2*nx, 0)]},\n' + '*BOUNDARY\nX0,2,2\n')
        f.write('*STEP\n*STATIC\n*DLOAD\n' + ''.join(f'{e},P,{Q}\n' for e in range(1, len(els) + 1)))
        f.write('*NODE PRINT,NSET=MID\nU\n*END STEP\n')
    return len(nid) * 6

if __name__ == '__main__':
    name, ang = sys.argv[1], int(sys.argv[2])
    nx, ny = (int(sys.argv[3]), int(sys.argv[4])) if len(sys.argv) > 4 else (100, 10)
    dof = write(name, ang, nx, ny); r = ref(ang)
    print(name, 'angle', ang, 'DOF ~', dof, 'reference w =', '%.4f mm' % r if r else 'none (solver comparison only)')
