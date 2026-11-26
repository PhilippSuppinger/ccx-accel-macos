# BETA Version of Native Apple silicon calculix solver

CalculiX 2.24 (`ccx`) built natively for Apple Silicon. It uses Apple Accelerate as the sparse linear solver and keeps SPOOLES built in as a fallback.

**Download (v1.0.0):** [Solver (command line)](https://github.com/PhilippSuppinger/ccx-accel-macos/releases/download/v1.0.0/ccx-accel-macos-arm64.zip) · [CCX Queue app (drag and drop, solver included)](https://github.com/PhilippSuppinger/ccx-accel-macos/releases/download/v1.0.0/CCX-Queue-macos-arm64.zip) · [all releases](https://github.com/PhilippSuppinger/ccx-accel-macos/releases)

> **Beta:** verified against 775 test decks (see [Verification](#verification)), but not yet proven in long-term production use. Please report problems as issues.

- **Fast:** factorization runs on Apple Accelerate's sparse solvers. On a frame model with 2.4 M unknowns (M3 Pro) it takes **37 s**, compared with 64 s for SPOOLES and 235 s for PARDISO in a Windows VM (details under [Performance](#performance)).
- **Safe:**
  - After every solve, the residual ‖Ax−b‖/‖b‖ is checked and refined iteratively if needed.
  - If the factorization fails or the residual stays above 1e-6, the solver automatically continues with SPOOLES, using CalculiX's own settings (pivoting, τ = 100).
- **Self-contained:** a single folder with `bin/` and `lib/`. No conda, compiler or Homebrew required.

## Installation

```bash
unzip ccx-accel-macos-arm64.zip -d ~/Applications
xattr -dr com.apple.quarantine ~/Applications/ccx-accel-macos   # unsigned download
echo 'export PATH="$HOME/Applications/ccx-accel-macos/bin:$PATH"' >> ~/.zshrc
```

Requirements: Mac with Apple Silicon, macOS 15 or later.

## Usage

```bash
ccx path/to/model.inp          # results (.frd, .dat, .sta) are written next to the deck
ccx model                      # like the original: job name in the current folder
ccx --solver accel model.inp   # Accelerate for all analysis types
```

| `--solver` | Effect |
|---|---|
| `auto` (default) | Accelerate for linear static decks, SPOOLES otherwise |
| `accel` | Accelerate for everything (with fallback to SPOOLES) |
| `spooles` | SPOOLES only |
| `deck` | use `SOLVER=` from the deck (`PARDISO` = Accelerate) |

The deck is not modified.

If a run with Accelerate fails, it is automatically repeated with SPOOLES.

`-t N` sets the number of threads (default 4).

For diagnostics, `CCX_ACCEL_DEBUG=1 ccx …` prints the factorization type and residual for every solve.

To use it from other programs (FreeCAD FEM, PrePoMax port, etc.), set `bin/ccx` as the CalculiX executable.

**Decks from a Windows VM (e.g. PrePoMax in Parallels):** write the input file to a shared folder and run it on the Mac with `ccx` or the CCX Queue app. The results land in the same folder, so you can open them in the VM.

## Verification

The test corpus has 775 decks:
- the CalculiX 2.24 test suite, with reference results
- the FreeCAD FEM tests
- CalculiX-Examples
- load variants
- sandwich composite strips with an analytical solution

In every feature group (linear static, NLGEOM, contact, frequency, heat transfer, composites, …), Accelerate matches the reference at least as often as SPOOLES.

Full table: [`tests/RESULTS.md`](tests/RESULTS.md). Procedure: [`tests/corpus.py`](tests/corpus.py).

## Performance

Measured on a MacBook Pro M3 Pro (18 GB). The times are wall-clock times for the whole ccx run.

| Model | Unknowns | Accelerate | SPOOLES (native) | MKL PARDISO (Windows VM, 4 cores) | MKL via Rosetta 2 |
|---|---|---|---|---|---|
| Frame structure, shells + solids, ties | 2.4 M | **37 s** | 61–68 s | 235–285 s | 73–100 s |
| Cantilever, C3D20R | 266 k | **10 s** | 21 s | – | – |

- Accelerate uses a supernodal Cholesky or LDLᵀ factorization on all performance cores. SPOOLES in CalculiX runs mostly single-threaded.
- The speed-up grows with model size. For small decks (< 50 k unknowns), the matrix setup dominates and both solvers take about the same time.
- **Memory:** Accelerate needs about as much RAM as SPOOLES. A model with 2.4 M unknowns fits comfortably into 18 GB.
- Running several large jobs in parallel brings no gain: they compete for memory bandwidth. Small jobs do run well in parallel.

## Companion app: CCX Queue

`CCX Queue.app` is a small drag-and-drop front end for the solver.
- Drop `.inp` files into the window and the solver starts right away. Results land next to the deck.
- You can also drop decks onto the Dock icon or use "Open With".
- **⚙︎ / ⌘,** opens the settings: CPU cores, RAM budget and solver.
- **Scheduling:** the app estimates memory from the deck size (about 40×).
  - Large decks (more than half of the RAM budget) run alone on all cores.
  - Small decks run in parallel with 2 cores each, as long as cores and RAM allow.
  - Everything else waits in the queue.

The release ZIP contains the app with the solver bundled. The app is unsigned, so on first launch right-click it and choose **Open**, or run:

```bash
xattr -dr com.apple.quarantine "/Applications/CCX Queue.app"
```

To build it yourself: `app/build_app.sh` (needs only the Xcode Command Line Tools).

## Building from source

```bash
brew install micromamba
src/build.sh          # downloads CalculiX 2.24 and SPOOLES 2.2, builds, packages into bin/ and lib/
```

Key build decisions (details in `src/Makefile.arm`):
- **`-ffp-contract=off`:** on ARM the compiler otherwise fuses a·b+c into one operation with a single rounding (FMA). This made the Mohr-Coulomb material diverge (test `mohr1`). Without FMA the build computes like on x86.
- **`accel_pardiso.c`** replaces MKL's `pardiso_`:
  - symmetric systems: Cholesky, or LDLᵀ with threshold pivoting;
  - unsymmetric systems: LU;
  - one factorization per PARDISO handle.
- **`spooles_fallback.c`:** calls SPOOLES as CalculiX's `spooles.c` does (nested dissection/multisection, pivoting, τ = 100).

## Licenses

CalculiX: GPL-2.0 (G. Dhondt). This package is therefore GPL-2.0 as well, and the source is in `src/`.

| Component | License |
|---|---|
| SPOOLES 2.2 | public domain |
| ARPACK-NG | BSD-3 |
| libgfortran, libgcc_s, libquadmath | GPL-3 with GCC runtime exception |
| LLVM OpenMP | Apache-2.0 with LLVM exception |
| OpenBLAS/LAPACK | BSD |
