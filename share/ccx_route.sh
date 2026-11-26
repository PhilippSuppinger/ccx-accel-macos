#!/bin/bash
# Waehlt den Gleichungsloeser fuer ein CalculiX-Deck und setzt SOLVER= im Deck.
# Aufruf: ccx_route.sh <job> [linear|all]   (im Arbeitsordner)  -> gibt "accel" oder "spooles" aus
#   linear (Standard): Apple Accelerate nur fuer linear-statische Decks, sonst SPOOLES
#   all:               Apple Accelerate fuer alles (mit eingebautem Rueckfall auf SPOOLES)
# Accelerate haengt im Binary an SOLVER=PARDISO.
j="$1"; scope="${2:-linear}"
nonlin='^\*(PLASTIC|MOHR COULOMB|CYCLIC HARDENING|DAMAGE INITIATION|CONTACT DAMPING|FRICTION|SURFACE INTERACTION|HYPERELASTIC|HYPERFOAM|CREEP|DEFORMATION PLASTICITY|CONTACT PAIR|GAP|FREQUENCY|BUCKLE|DYNAMIC|MODAL DYNAMIC|STEADY STATE DYNAMICS|HEAT TRANSFER|COUPLED TEMPERATURE|UNCOUPLED TEMPERATURE|VISCO|USER MATERIAL|COMPLEX FREQUENCY|SENSITIVITY|CRACK PROPAGATION|ELECTROMAGNETICS|GREEN|SUBSTRUCTURE)'
setsolver() {  # $1 = PARDISO|SPOOLES; vorhandene SOLVER= ersetzen, fehlende an Analyse-Schluesselwoerter anhaengen
  sed -i '' -E "s/SOLVER *= *[A-Z ]+(,|$)/SOLVER=$1\1/I" "$j.inp"
  sed -i '' -E "/SOLVER *=/I!s/^\*(STATIC|FREQUENCY|BUCKLE|DYNAMIC|HEAT TRANSFER|COUPLED TEMPERATURE-DISPLACEMENT|UNCOUPLED TEMPERATURE-DISPLACEMENT|STEADY STATE DYNAMICS|COMPLEX FREQUENCY|SENSITIVITY|GREEN)([, ].*)?$/*\1, SOLVER=$1\2/I" "$j.inp"
}
if [ "$scope" = all ]; then setsolver PARDISO; echo accel; exit; fi
if grep -qiE "$nonlin" "$j.inp" || { grep -iE '^\*STEP' "$j.inp" | grep -qiE 'NLGEOM *(=|,|$)' && ! grep -iE '^\*STEP' "$j.inp" | grep -qiE 'NLGEOM *= *NO'; }; then
  setsolver SPOOLES; echo spooles
else
  setsolver PARDISO; echo accel
fi
