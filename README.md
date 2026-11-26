# ccx-accel-macos

CalculiX 2.24 (`ccx`) nativ für Apple Silicon – mit Apple Accelerate als Gleichungslöser und SPOOLES als eingebauter Rückfallebene.

- **Schnell:** Die Zerlegung läuft über die Sparse-Solver von Apple Accelerate. Gemessen an einem Rahmenmodell mit 2,4 Mio. Unbekannten (M3 Pro): **37 s** gegenüber 64 s mit SPOOLES und 235 s mit PARDISO in einer Windows-VM.
- **Abgesichert:** Nach jeder Lösung wird das Residuum ‖Ax−b‖/‖b‖ geprüft und bei Bedarf nachiteriert. Scheitert die Zerlegung oder bleibt das Residuum über 10⁻⁶, rechnet der Solver automatisch mit SPOOLES weiter. Das geschieht mit denselben Einstellungen wie in CalculiX (Pivotisierung, τ = 100).
- **Eigenständig:** ein Ordner mit `bin/` und `lib/`. Kein conda, kein Compiler, kein Homebrew nötig.

## Installation

```bash
unzip ccx-accel-macos-arm64.zip -d ~/Programme
xattr -dr com.apple.quarantine ~/Programme/ccx-accel-macos   # nicht signierter Download
echo 'export PATH="$HOME/Programme/ccx-accel-macos/bin:$PATH"' >> ~/.zshrc
```

Voraussetzung: Mac mit Apple Silicon, macOS 15 oder neuer.

## Rechnen

```bash
ccx pfad/zum/modell.inp        # Ergebnisse (.frd, .dat, .sta) landen neben dem Deck
ccx modell                     # wie das Original: Jobname im aktuellen Ordner
ccx --solver accel modell.inp  # Accelerate für alle Analysearten
```

| `--solver` | Wirkung |
|---|---|
| `auto` (Standard) | Accelerate für linear-statische Decks, sonst SPOOLES |
| `accel` | Accelerate für alles (mit Rückfall auf SPOOLES) |
| `spooles` | nur SPOOLES |
| `deck` | `SOLVER=` aus dem Deck übernehmen (`PARDISO` = Accelerate) |

Das Deck wird nicht verändert. Scheitert ein Lauf mit Accelerate, wird er automatisch mit SPOOLES wiederholt.
Diagnose: `CCX_ACCEL_DEBUG=1 ccx …` gibt für jede Lösung Zerlegungsart und Residuum aus.

In anderen Programmen (FreeCAD FEM, PrePoMax-Port u. a.) trägt man als CalculiX-Programm den Pfad zu `bin/ccx` ein.

## App: CCX Queue (Drag and Drop)

`CCX Queue.app` ist ein Fenster, in das man `.inp`-Dateien zieht. Die Rechnung startet sofort, die Ergebnisse landen neben dem Deck. Das geht auch, wenn das Deck in einer Windows-VM (z. B. PrePoMax) erstellt wurde und in einem freigegebenen Ordner liegt. Decks kann man auch aufs Dock-Symbol ziehen oder über „Öffnen mit“ starten.

- **Zahnrad / ⌘,**: Kerne, Arbeitsspeicher-Budget, Löser.
- **Planung:** Die App schätzt den Speicherbedarf aus der Deckgröße (etwa das 40-Fache).
  - Große Decks (mehr als das halbe RAM-Budget) laufen allein mit allen Kernen.
  - Kleine Decks laufen parallel mit je 2 Kernen, solange Kerne und RAM reichen.
  - Alles Weitere wartet in der Schlange.

Bauen: `app/build_app.sh` (nur Xcode Command Line Tools). Das Skript packt `bin/`, `lib/` und `share/` in die App.

## Verifikation

Testkorpus mit 775 Decks: CalculiX-Testsuite 2.24 mit Referenzergebnissen, FreeCAD-FEM-Tests, CalculiX-Examples, Lastvarianten und Sandwich-Composite-Streifen mit analytischer Lösung. Ergebnisse siehe `tests/ERGEBNIS.md`, Ablauf siehe `tests/corpus.py`.

## Selbst bauen

```bash
brew install micromamba
src/build.sh          # lädt CalculiX 2.24 und SPOOLES 2.2, baut und packt nach bin/ und lib/
```

Wichtige Bauentscheidungen (Details in `src/Makefile.arm`):
- `-ffp-contract=off`: Auf ARM fasst der Compiler a·b+c sonst zu einer Rechenoperation mit nur einer Rundung zusammen (FMA). Dadurch divergiert z. B. das Mohr-Coulomb-Material (Test `mohr1`). Ohne FMA rechnet der Build wie auf x86.
- `accel_pardiso.c` ersetzt MKLs `pardiso_`: symmetrisch Cholesky, sonst LDLᵀ mit Schwellwert-Pivotisierung; unsymmetrisch LU; eine Zerlegung je PARDISO-Handle.
- `spooles_fallback.c`: SPOOLES-Aufruf wie in CalculIX `spooles.c` (Nested Dissection/Multisection, Pivotisierung, τ = 100).

## Lizenzen

CalculiX: GPL-2.0 (G. Dhondt) – dieses Paket steht deshalb ebenfalls unter GPL-2.0, der Quellcode liegt in `src/`.
SPOOLES 2.2: gemeinfrei. ARPACK-NG: BSD-3. libgfortran/libgcc_s/libquadmath: GPL-3 mit GCC-Laufzeitausnahme. LLVM OpenMP: Apache-2.0 mit LLVM-Ausnahme. OpenBLAS/LAPACK: BSD.
