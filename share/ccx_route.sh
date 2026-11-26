#!/bin/bash
# Chooses the linear solver for a CalculiX deck and sets SOLVER= in the deck.
# Usage: ccx_route.sh <job> [linear|all]   (in the job folder)  -> prints "accel" or "spooles"
#   linear (default): Apple Accelerate only for linear static decks, else SPOOLES
#   all:              Apple Accelerate for everything (built-in fallback to SPOOLES)
# In the binary, Accelerate is selected by SOLVER=PARDISO.
j="$1"; scope="${2:-linear}"
nonlin='^\*(PLASTIC|MOHR COULOMB|CYCLIC HARDENING|DAMAGE INITIATION|CONTACT DAMPING|FRICTION|SURFACE INTERACTION|HYPERELASTIC|HYPERFOAM|CREEP|DEFORMATION PLASTICITY|CONTACT PAIR|GAP|FREQUENCY|BUCKLE|DYNAMIC|MODAL DYNAMIC|STEADY STATE DYNAMICS|HEAT TRANSFER|COUPLED TEMPERATURE|UNCOUPLED TEMPERATURE|VISCO|USER MATERIAL|COMPLEX FREQUENCY|SENSITIVITY|CRACK PROPAGATION|ELECTROMAGNETICS|GREEN|SUBSTRUCTURE)'
setsolver() {  # $1 = PARDISO|SPOOLES; replace existing SOLVER=, append it to analysis keywords otherwise
  sed -i '' -E "s/SOLVER *= *[A-Z ]+(,|$)/SOLVER=$1\1/I" "$j.inp"
  sed -i '' -E "/SOLVER *=/I!s/^\*(STATIC|FREQUENCY|BUCKLE|DYNAMIC|HEAT TRANSFER|COUPLED TEMPERATURE-DISPLACEMENT|UNCOUPLED TEMPERATURE-DISPLACEMENT|STEADY STATE DYNAMICS|COMPLEX FREQUENCY|SENSITIVITY|GREEN)([, ].*)?$/*\1, SOLVER=$1\2/I" "$j.inp"
}
if [ "$scope" = all ]; then setsolver PARDISO; echo accel; exit; fi
if grep -qiE "$nonlin" "$j.inp" || { grep -iE '^\*STEP' "$j.inp" | grep -qiE 'NLGEOM *(=|,|$)' && ! grep -iE '^\*STEP' "$j.inp" | grep -qiE 'NLGEOM *= *NO'; }; then
  setsolver SPOOLES; echo spooles
else
  setsolver PARDISO; echo accel
fi
