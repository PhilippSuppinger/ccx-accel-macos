#!/bin/bash
# Reproduzierbarer Bau von ccx_accel (CalculiX 2.24, Apple Accelerate + SPOOLES) auf Apple Silicon.
# Voraussetzungen: macOS 15+, Xcode Command Line Tools, micromamba (brew install micromamba).
# Aufruf: src/build.sh [arbeitsordner]   -> fertiges Paket in <repo>/bin und <repo>/lib
set -euo pipefail
SRC=$(cd "$(dirname "$0")" && pwd); REPO=$(dirname "$SRC")
W=${1:-$REPO/build}; mkdir -p "$W"; cd "$W"
export MAMBA_ROOT_PREFIX=${MAMBA_ROOT_PREFIX:-$HOME/mamba}
FEMA=$MAMBA_ROOT_PREFIX/envs/fema
# 1. Werkzeuge (nur zum Bauen; das fertige Paket braucht conda nicht)
[ -x "$FEMA/bin/arm64-apple-darwin20.0.0-gfortran" ] || \
  micromamba create -y -q -n fema -c conda-forge gfortran_osx-arm64 clang_osx-arm64 make llvm-openmp "arpack=*=nompi*"
export PATH=$FEMA/bin:$PATH
# 2. Quellen
[ -d CalculiX/ccx_2.24/src ] || { curl -sSfLO https://www.dhondt.de/ccx_2.24.src.tar.bz2; tar xjf ccx_2.24.src.tar.bz2; }
if [ ! -f spooles/spooles.a ]; then
  [ -d spooles ] || { mkdir spooles; curl -sSfL https://www.netlib.org/linalg/spooles/spooles.2.2.tgz | tar xz -C spooles; }
  sed -i '' -e "s#^  CC = .*#  CC = $FEMA/bin/arm64-apple-darwin20.0.0-clang#" \
            -e "s#^  OPTLEVEL = .*#  OPTLEVEL = -O2 -ffp-contract=off -Wno-implicit-function-declaration -Wno-int-conversion -Wno-implicit-int -Wno-return-type -Wno-incompatible-pointer-types#" \
            -e "s#^  RANLIB = .*#  RANLIB = ranlib#" spooles/Make.inc
  (cd spooles && make lib > build.log 2>&1)
fi
# 3. CalculiX mit Accelerate-Wrapper
rm -rf arm && cp -R CalculiX/ccx_2.24/src arm
cp "$SRC"/accel_pardiso.c "$SRC"/spooles_fallback.c "$SRC"/Makefile.arm arm/
mkdir -p inc && cp "$SRC"/inc/mkl_service.h inc/
(cd arm && make -f Makefile.arm -j"$(sysctl -n hw.ncpu)" E="$FEMA" SP="$W/spooles" > build.log 2>&1) || { tail -20 arm/build.log; exit 1; }
# 4. Eigenstaendiges Paket
FEMA=$FEMA "$SRC/package.sh" "$REPO" "$W/arm/ccx_accel"
echo "fertig: $REPO/bin/ccx_accel"
