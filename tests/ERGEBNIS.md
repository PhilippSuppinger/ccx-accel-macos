# Verifikation ccx_accel v4 (Stand 2026-11-26)

Korpus: 775 Decks (CalculiX-Testsuite 2.24 mit `.dat.ref`, FreeCAD-FEM-Tests, CalculiX-Examples, Lastvarianten, Sandwich-Composite).
A = ccx_accel mit `SOLVER=PARDISO` (Apple Accelerate), B = CalculiX 2.24 conda-forge mit SPOOLES (unabhängige Referenz).
„ok“: max |Wert − Referenz| / max(|Referenz|, 10⁻⁶·Dateimaximum, 10⁻⁴·Spaltenmaximum) < 10⁻³. Ein Fall kann mehrere Funktionen haben.

| Funktion | Fälle | Accelerate = SPOOLES | mit Referenz | Accelerate ok | SPOOLES ok |
|---|---|---|---|---|---|
| Statik linear | 461 | 451 | 268 | 255 | 252 |
| NLGEOM | 246 | 242 | 146 | 137 | 135 |
| Plastizitaet | 39 | 39 | 19 | 19 | 19 |
| Hyperelastisch | 9 | 9 | 3 | 3 | 3 |
| Kriechen/Visko | 9 | 9 | 4 | 4 | 4 |
| Mohr-Coulomb | 6 | 6 | 0 | 0 | 0 |
| Kontakt | 91 | 90 | 56 | 53 | 53 |
| Reibung | 37 | 36 | 20 | 17 | 17 |
| Tie | 41 | 41 | 30 | 30 | 30 |
| MPC/Kopplung | 108 | 106 | 72 | 71 | 70 |
| Frequenz | 114 | 111 | 89 | 86 | 85 |
| Beulen | 5 | 5 | 2 | 2 | 2 |
| Dynamik direkt | 54 | 54 | 36 | 36 | 36 |
| Modale Dynamik | 19 | 18 | 19 | 18 | 18 |
| Harmonisch | 21 | 21 | 19 | 19 | 19 |
| Komplexe Frequenz | 6 | 5 | 2 | 2 | 1 |
| Waerme | 136 | 134 | 123 | 119 | 119 |
| Thermomechanik | 12 | 11 | 10 | 10 | 10 |
| Zyklische Symmetrie | 32 | 32 | 25 | 25 | 25 |
| Composite | 7 | 7 | 2 | 2 | 2 |
| Orthotrop/Aniso | 31 | 30 | 14 | 13 | 13 |
| Balken | 38 | 38 | 25 | 25 | 25 |
| Schale | 63 | 58 | 29 | 28 | 26 |
| Axialsymm. | 20 | 20 | 17 | 16 | 16 |
| Ebene Spannung/Dehnung | 16 | 16 | 11 | 11 | 11 |
| Feder/Daempfer | 20 | 20 | 17 | 17 | 17 |
| Fluid/Netzwerk | 121 | 120 | 112 | 112 | 111 |
| Elektromagnetik | 7 | 7 | 2 | 2 | 2 |
| Submodell | 9 | 9 | 4 | 0 | 0 |
| Sensitivitaet/Opt. | 27 | 27 | 23 | 23 | 23 |
| User-Material | 20 | 20 | 7 | 7 | 7 |
| Substruktur | 8 | 8 | 3 | 3 | 3 |
| Vorspannung | 9 | 9 | 7 | 7 | 7 |
| Rissfortschritt | 5 | 5 | 0 | 0 | 0 |
| Strahlung | 10 | 10 | 10 | 9 | 9 |
| Greensfunktion | 6 | 6 | 2 | 2 | 2 |
| Gap | 7 | 7 | 6 | 6 | 6 |
| (ohne) | 2 | 2 | 1 | 1 | 1 |

**Accelerate trifft die Referenz in jeder Funktionsgruppe mindestens so oft wie SPOOLES.**

Abweichungen Accelerate gegen SPOOLES im selben Build: 9 von 775. Davon:
- 8 auf Rundungsniveau: max |A−B| / max|B| zwischen 1·10⁻⁸ und 1,3·10⁻⁴ (doppelte Eigenwerte `acou3`, redundante MPC `beammrlinx_same`, Werte nahe null).
- 1 Abbruch `oneel20fi3`: Accelerate löst jedes Gleichungssystem exakt (Residuum 10⁻¹⁶), der Newton-Pfad reagiert aber auf die letzte Rundungsstelle. Die Brücke bzw. `bin/ccx` wiederholt solche Läufe automatisch mit SPOOLES, getestet.

Wo Accelerate besser ist als conda-SPOOLES: `contact4bad`, `contact4badnl` (SPOOLES bricht ab), `rotor2` (komplexe Frequenz: Rückfall greift, 1,4·10⁻⁴ statt 8,7·10⁻² Abweichung zur Referenz), `labyrinthstepped`, `load1`.

Leistung (M3 Pro, 18 GB): Rahmenmodell 2,4 Mio. Unbekannte 37 s (SPOOLES 64 s, MKL PARDISO in Windows-VM 235 s); Kragbalken 266k Unbekannte 10 s (SPOOLES 21 s).

Behobene Fehler auf dem Weg dorthin:
- nur eine Zerlegung für alle PARDISO-Handles → gekoppelte Rechnungen falsch (CalculiX hält `pt` und `ptcp` gleichzeitig)
- FMA-Kontraktion auf ARM → `mohr1` divergierte; Build jetzt mit `-ffp-contract=off`
- `rotor2`: Accelerate-Lösung mit Residuum 4·10⁻² → Residuenkontrolle + Rückfall auf SPOOLES
