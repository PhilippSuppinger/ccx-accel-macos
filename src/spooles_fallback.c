/* SPOOLES 2.2 als Rueckfall-Loeser fuer accel_pardiso.c.
 * Nachbau des CalculiX-Aufrufs (spooles.c): Ordnung orderViaBestOfNDandMS(800,1000,64), Pivotisierung an,
 * tau = 100, droptol = 0 (exakte Zerlegung). Eingabe: CSR 1-basiert wie fuer PARDISO
 * (symmetrisch: obere Haelfte inkl. Diagonale; unsymmetrisch: volle Matrix).
 */
#include <stdio.h>
#include <stdlib.h>
#include "misc.h"
#include "FrontMtx.h"
#include "SymbFac.h"

typedef struct {
  int n, sym;
  FrontMtx *front; SubMtxManager *mm; IV *o2n, *n2o; ETree *tree; IVL *symb; InpMtx *A; Graph *g;
} SpFac;

void spf_free(SpFac *f) {
  if (!f) return;
  if (f->front) FrontMtx_free(f->front);
  if (f->mm) SubMtxManager_free(f->mm);
  if (f->o2n) IV_free(f->o2n);
  if (f->n2o) IV_free(f->n2o);
  if (f->tree) ETree_free(f->tree);
  if (f->symb) IVL_free(f->symb);
  if (f->A) InpMtx_free(f->A);
  if (f->g) Graph_free(f->g);
  free(f);
}

/* sym: 1 = symmetrisch (obere Haelfte), 0 = unsymmetrisch (voll). Rueckgabe NULL bei Fehlschlag. */
SpFac *spf_factor(int n, int sym, const int *ia, const int *ja, const double *a) {
  SpFac *f = calloc(1, sizeof(SpFac)); f->n = n; f->sym = sym;
  int symflag = sym ? SPOOLES_SYMMETRIC : SPOOLES_NONSYMMETRIC, error = -1;
  long nnz = ia[n] - 1;
  f->A = InpMtx_new();
  InpMtx_init(f->A, INPMTX_BY_ROWS, SPOOLES_REAL, (int)nnz, n);
  for (int i = 0; i < n; i++)
    for (int k = ia[i] - 1; k < ia[i + 1] - 1; k++) InpMtx_inputRealEntry(f->A, i, ja[k] - 1, a[k]);
  InpMtx_changeStorageMode(f->A, INPMTX_BY_VECTORS);
  f->g = Graph_new();
  IVL *adj = InpMtx_fullAdjacency(f->A);
  int ne = IVL_tsize(adj);
  Graph_init2(f->g, 0, n, 0, ne, n, ne, adj, NULL, NULL);
  f->tree = orderViaBestOfNDandMS(f->g, 800, 1000, 64, 7892713, 0, stderr);
  f->o2n = ETree_oldToNewVtxPerm(f->tree); f->n2o = ETree_newToOldVtxPerm(f->tree);
  ETree_permuteVertices(f->tree, f->o2n);
  InpMtx_permute(f->A, IV_entries(f->o2n), IV_entries(f->o2n));
  if (sym) InpMtx_mapToUpperTriangle(f->A);
  InpMtx_changeCoordType(f->A, INPMTX_BY_CHEVRONS);
  InpMtx_changeStorageMode(f->A, INPMTX_BY_VECTORS);
  f->symb = SymbFac_initFromInpMtx(f->tree, f->A);
  f->front = FrontMtx_new(); f->mm = SubMtxManager_new();
  SubMtxManager_init(f->mm, NO_LOCK, 0);
  FrontMtx_init(f->front, f->tree, f->symb, SPOOLES_REAL, symflag, FRONTMTX_DENSE_FRONTS,
                SPOOLES_PIVOTING, NO_LOCK, 0, NULL, f->mm, 0, stderr);
  ChvManager *cm = ChvManager_new(); ChvManager_init(cm, NO_LOCK, 1);
  double cpus[10] = {0}; int stats[20] = {0};
  Chv *root = FrontMtx_factorInpMtx(f->front, f->A, 100.0, 0.0, cm, &error, cpus, stats, 0, stderr);
  ChvManager_free(cm);
  if (root != NULL || error >= 0) {
    fprintf(stderr, "[accel] SPOOLES-Rueckfall: Zerlegung fehlgeschlagen (error=%d)\n", error);
    spf_free(f); return NULL;
  }
  FrontMtx_postProcess(f->front, 0, stderr);
  return f;
}

void spf_solve(SpFac *f, const double *b, double *x) {
  int n = f->n; double cpus[10] = {0};
  DenseMtx *Y = DenseMtx_new(), *X = DenseMtx_new();
  DenseMtx_init(Y, SPOOLES_REAL, 0, 0, n, 1, 1, n); DenseMtx_init(X, SPOOLES_REAL, 0, 0, n, 1, 1, n);
  for (int i = 0; i < n; i++) DenseMtx_setRealEntry(Y, i, 0, b[i]);
  DenseMtx_permuteRows(Y, f->o2n);
  DenseMtx_zero(X);
  FrontMtx_solve(f->front, X, Y, f->mm, cpus, 0, stderr);
  DenseMtx_permuteRows(X, f->n2o);
  for (int i = 0; i < n; i++) DenseMtx_realEntry(X, i, 0, &x[i]);
  DenseMtx_free(X); DenseMtx_free(Y);
}
