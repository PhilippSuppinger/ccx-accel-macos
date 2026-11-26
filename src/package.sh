#!/bin/bash
# Baut ein eigenstaendiges Paket: <ziel>/bin/ccx_accel + <ziel>/lib/*.dylib (rpath @executable_path/../lib).
# Aufruf: package.sh <ziel>    (z. B. ~/Documents/FEA/Bridge)
set -e
Z=${1:?Ziel fehlt}; E=${FEMA:-$HOME/mamba/envs/fema}/lib; B=${2:-$(cd "$(dirname "$0")" && pwd)/arm/ccx_accel}
mkdir -p "$Z/bin" "$Z/lib"
cp "$B" "$Z/bin/ccx_accel"
# alle @rpath-Abhaengigkeiten rekursiv einsammeln
todo=("$Z/bin/ccx_accel"); seen=" "
while [ ${#todo[@]} -gt 0 ]; do
  f=${todo[0]}; todo=("${todo[@]:1}")
  for d in $(otool -L "$f" | awk 'NR>1 && $1 ~ /^@rpath\//{sub("@rpath/","",$1); print $1}'); do
    case "$seen" in *" $d "*) continue;; esac
    seen="$seen$d "
    src=$(python3 -c "import os,sys;print(os.path.realpath(sys.argv[1]))" "$E/$d")
    cp "$src" "$Z/lib/$d"; chmod u+w "$Z/lib/$d"
    install_name_tool -id "@rpath/$d" "$Z/lib/$d" 2>/dev/null
    install_name_tool -add_rpath "@loader_path" "$Z/lib/$d" 2>/dev/null || true
    todo+=("$Z/lib/$d")
  done
done
for r in $(otool -l "$Z/bin/ccx_accel" | awk '/LC_RPATH/{f=1} f&&/ path /{print $2; f=0}'); do
  install_name_tool -delete_rpath "$r" "$Z/bin/ccx_accel"
done
for l in "$Z"/lib/*.dylib; do
  for r in $(otool -l "$l" | awk '/LC_RPATH/{f=1} f&&/ path /{print $2; f=0}' | grep -v loader_path); do install_name_tool -delete_rpath "$r" "$l"; done
done
install_name_tool -add_rpath "@executable_path/../lib" "$Z/bin/ccx_accel"
codesign --force -s - "$Z/bin/ccx_accel" "$Z"/lib/*.dylib 2>/dev/null
echo "Paket: $Z"; ls "$Z/lib"
otool -l "$Z/bin/ccx_accel" | grep -A2 LC_RPATH | grep path
