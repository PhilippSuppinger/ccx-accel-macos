# Verification of ccx_accel v4 (2026-11-26)

Corpus: 775 decks (CalculiX 2.24 test suite with `.dat.ref`, FreeCAD FEM tests, CalculiX-Examples, load variants, sandwich composite strips).
A = ccx_accel with `SOLVER=PARDISO` (Apple Accelerate), B = CalculiX 2.24 from conda-forge with SPOOLES (independent reference).
"ok": max |value − reference| / max(|reference|, 1e-6·file max, 1e-4·column max) < 1e-3. A case can belong to several feature groups.

| Feature | Cases | Accelerate = SPOOLES | with reference | Accelerate ok | SPOOLES ok |
|---|---|---|---|---|---|
| Linear static | 461 | 451 | 268 | 255 | 252 |
| NLGEOM | 246 | 242 | 146 | 137 | 135 |
| Plasticity | 39 | 39 | 19 | 19 | 19 |
| Hyperelastic | 9 | 9 | 3 | 3 | 3 |
| Creep/visco | 9 | 9 | 4 | 4 | 4 |
| Mohr-Coulomb | 6 | 6 | 0 | 0 | 0 |
| Contact | 91 | 90 | 56 | 53 | 53 |
| Friction | 37 | 36 | 20 | 17 | 17 |
| Tie | 41 | 41 | 30 | 30 | 30 |
| MPC/coupling | 108 | 106 | 72 | 71 | 70 |
| Frequency | 114 | 111 | 89 | 86 | 85 |
| Buckling | 5 | 5 | 2 | 2 | 2 |
| Direct dynamics | 54 | 54 | 36 | 36 | 36 |
| Modal dynamics | 19 | 18 | 19 | 18 | 18 |
| Steady-state dynamics | 21 | 21 | 19 | 19 | 19 |
| Complex frequency | 6 | 5 | 2 | 2 | 1 |
| Heat transfer | 136 | 134 | 123 | 119 | 119 |
| Thermomechanical | 12 | 11 | 10 | 10 | 10 |
| Cyclic symmetry | 32 | 32 | 25 | 25 | 25 |
| Composite | 7 | 7 | 2 | 2 | 2 |
| Orthotropic/anisotropic | 31 | 30 | 14 | 13 | 13 |
| Beams | 38 | 38 | 25 | 25 | 25 |
| Shells | 63 | 58 | 29 | 28 | 26 |
| Axisymmetric | 20 | 20 | 17 | 16 | 16 |
| Plane stress/strain | 16 | 16 | 11 | 11 | 11 |
| Spring/dashpot | 20 | 20 | 17 | 17 | 17 |
| Fluid/network | 121 | 120 | 112 | 112 | 111 |
| Electromagnetics | 7 | 7 | 2 | 2 | 2 |
| Submodel | 9 | 9 | 4 | 0 | 0 |
| Sensitivity/optimization | 27 | 27 | 23 | 23 | 23 |
| User material | 20 | 20 | 7 | 7 | 7 |
| Substructure | 8 | 8 | 3 | 3 | 3 |
| Pre-tension | 9 | 9 | 7 | 7 | 7 |
| Crack propagation | 5 | 5 | 0 | 0 | 0 |
| Radiation | 10 | 10 | 10 | 9 | 9 |
| Green functions | 6 | 6 | 2 | 2 | 2 |
| Gap | 7 | 7 | 6 | 6 | 6 |
| (none) | 2 | 2 | 1 | 1 | 1 |

**In every feature group, Accelerate matches the reference at least as often as SPOOLES.**

Differences between Accelerate and SPOOLES within the same build: 9 of 775.
- 8 at round-off level: max |A−B| / max|B| between 1e-8 and 1.3e-4 (repeated eigenvalues in `acou3`, redundant MPCs in `beammrlinx_same`, values close to zero).
- 1 abort, `oneel20fi3`: Accelerate solves every linear system exactly (residual 1e-16), but the Newton path is sensitive to the last digit. `bin/ccx` automatically reruns such jobs with SPOOLES (tested).

Cases where Accelerate does better than conda SPOOLES:
- `contact4bad`, `contact4badnl`: SPOOLES aborts.
- `rotor2` (complex frequency): the fallback kicks in, giving a 1.4e-4 deviation from the reference instead of 8.7e-2.
- `labyrinthstepped`, `load1`.

Bugs fixed along the way:
- One factorization was shared by all PARDISO handles, which gave wrong results in coupled analyses (CalculiX keeps `pt` and `ptcp` open at the same time).
- FMA contraction on ARM made `mohr1` diverge. The build now uses `-ffp-contract=off`.
- `rotor2`: the Accelerate solution had a residual of 4e-2. Residual checking with fallback to SPOOLES fixes this.
