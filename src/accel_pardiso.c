/* Ersatz fuer MKL pardiso_ auf Basis von Apple Accelerate (Sparse Solvers), fuer CalculiX auf Apple Silicon. v4
 *
 * CalculiX (pardiso.c, pardiso_cp.c) uebergibt CSR 1-basiert:
 *   mtype -2/2: symmetrisch, obere Haelfte inkl. Diagonale (= untere Haelfte als CSC) -> SparseSymmetric/Lower
 *   mtype 1/11: unsymmetrisch, volle Matrix zeilenweise -> nach CSC umsortiert -> LU
 * Phasen: 11/12/22 Analyse+Zerlegung, 33/13/23 Loesen, <=0 Freigeben. Je Handle (pt-Adresse) eine Zerlegung,
 * CalculiX haelt pt und ptcp gleichzeitig offen.
 *
 * Absicherung (SPOOLES-Verhalten als Massstab, siehe solver-mathematik.md):
 *   1. symmetrisch: Cholesky; scheitert er -> LDL^T mit Schwellwert-Pivotisierung (Toleranz 0.01 = SPOOLES tau 100)
 *   2. nach jeder Loesung relatives Residuum ||Ax-b||/||b||; > 1e-10 -> bis zu 5 Nachiterationen
 *   3. Zerlegung scheitert oder Residuum bleibt > 1e-6 -> Rueckfall auf SPOOLES (gleiche Einstellungen wie CalculiX)
 *   CCX_ACCEL_DEBUG=1: Protokoll je Loesung; CCX_ACCEL_FORCE_SPOOLES=1: immer SPOOLES (Test des Rueckfalls).
 */
#include <Accelerate/Accelerate.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

typedef int ITG; /* CalculiX ohne -DINTSIZE64 */
typedef struct SpFac SpFac;
SpFac *spf_factor(int n, int sym, const int *ia, const int *ja, const double *a);
void spf_solve(SpFac *f, const double *b, double *x);
void spf_free(SpFac *f);

#define TOL_REFINE 1e-10
#define TOL_FALLBACK 1e-6
#define MAX_REFINE 5

typedef struct {
  void *pt; SparseOpaqueFactorization_Double F; int have; long *cs; int *ri;
  int mtype, n; double *a; ITG *ia, *ja;   /* a/ia/ja: CalculiX-Speicher, lebt bis Phase <= 0 */
  SpFac *sp;                               /* SPOOLES-Rueckfall (NULL = nicht aktiv) */
} Slot;
static Slot S[8];
static int dbg = -1, force_sp = -1;
static int envon(const char *k) { const char *v = getenv(k); return v && v[0] == '1'; }

static Slot *slot(void *pt) {
  for (int i = 0; i < 8; i++) if (S[i].pt == pt) return &S[i];
  for (int i = 0; i < 8; i++) if (!S[i].pt) { S[i].pt = pt; return &S[i]; }
  fprintf(stderr, "*ERROR in accel_pardiso: zu viele gleichzeitige Systeme\n"); exit(201);
}

static void release(Slot *s) {
  if (s->have) { SparseCleanup(s->F); s->have = 0; }
  if (s->sp) { spf_free(s->sp); s->sp = NULL; }
  free(s->cs); free(s->ri); s->cs = NULL; s->ri = NULL;
}

static int is_sym(int mtype) { return mtype == -2 || mtype == 2; }

/* y = A x mit CalculiX-CSR (symmetrisch: obere Haelfte gespiegelt) */
static void matvec(Slot *s, const double *x, double *y) {
  int N = s->n, sym = is_sym(s->mtype);
  memset(y, 0, sizeof(double) * N);
  for (int i = 0; i < N; i++)
    for (ITG k = s->ia[i] - 1; k < s->ia[i + 1] - 1; k++) {
      int j = s->ja[k] - 1; double v = s->a[k];
      y[i] += v * x[j];
      if (sym && j != i) y[j] += v * x[i];
    }
}

/* r = b - A x, Rueckgabe ||r||/||b|| */
static double resid(Slot *s, const double *b, const double *x, double *r) {
  matvec(s, x, r);
  double rn = 0, bn = 0;
  for (int i = 0; i < s->n; i++) { r[i] = b[i] - r[i]; rn += r[i] * r[i]; bn += b[i] * b[i]; }
  return bn > 0 ? sqrt(rn / bn) : sqrt(rn);
}

static int sp_factor(Slot *s, const char *why) {
  fprintf(stderr, "[accel] Rueckfall auf SPOOLES: %s (N=%d, mtype=%d)\n", why, s->n, s->mtype);
  s->sp = spf_factor(s->n, is_sym(s->mtype), s->ia, s->ja, s->a);
  return s->sp != NULL;
}

static int accel_factor(Slot *s) {
  int N = s->n; long nnz = s->ia[N] - 1;
  s->cs = malloc(sizeof(long) * (N + 1)); s->ri = malloc(sizeof(int) * nnz);
  for (int i = 0; i <= N; i++) s->cs[i] = s->ia[i] - 1;
  for (long k = 0; k < nnz; k++) s->ri[k] = s->ja[k] - 1;
  SparseAttributes_t att = {0};
  if (is_sym(s->mtype)) {
    att.kind = SparseSymmetric; att.triangle = SparseLowerTriangle;
    SparseMatrix_Double A = {.structure = {.rowCount = N, .columnCount = N, .columnStarts = s->cs, .rowIndices = s->ri,
                                           .attributes = att, .blockSize = 1}, .data = s->a};
    s->F = SparseFactor(SparseFactorizationCholesky, A);
    if (s->F.status != SparseStatusOK) {
      SparseCleanup(s->F);
      SparseSymbolicFactorOptions so = _SparseDefaultSymbolicFactorOptions;
      SparseNumericFactorOptions no = _SparseDefaultNumericFactorOptions_Double;
      no.pivotTolerance = 0.01;  /* = 1/tau, SPOOLES tau = 100 */
      s->F = SparseFactor(SparseFactorizationLDLTTPP, A, so, no);
    }
  } else {
    long *c2 = calloc(N + 1, sizeof(long)); int *r2 = malloc(sizeof(int) * nnz); double *v2 = malloc(sizeof(double) * nnz);
    for (long k = 0; k < nnz; k++) c2[s->ri[k] + 1]++;
    for (int j = 0; j < N; j++) c2[j + 1] += c2[j];
    long *pos = malloc(sizeof(long) * N); memcpy(pos, c2, sizeof(long) * N);
    for (int i = 0; i < N; i++)
      for (long k = s->cs[i]; k < s->cs[i + 1]; k++) { long p = pos[s->ri[k]]++; r2[p] = i; v2[p] = s->a[k]; }
    free(pos); free(s->cs); free(s->ri); s->cs = c2; s->ri = r2;
    att.kind = SparseOrdinary;
    SparseMatrix_Double A = {.structure = {.rowCount = N, .columnCount = N, .columnStarts = s->cs, .rowIndices = s->ri,
                                           .attributes = att, .blockSize = 1}, .data = v2};
    s->F = SparseFactor(SparseFactorizationLU, A);
    free(v2);  /* SparseFactor kopiert die Werte */
  }
  if (s->F.status != SparseStatusOK) { SparseCleanup(s->F); return 0; }
  s->have = 1;
  if (dbg) fprintf(stderr, "[accel] mtype=%d N=%d nnz=%ld Zerlegung=%d\n", s->mtype, N, nnz, (int)s->F.symbolicFactorization.type);
  return 1;
}

/* Loest A x = b fuer einen rechten Seitenvektor, mit Kontrolle und Rueckfall. */
static void solve_one(Slot *s, const double *b, double *x) {
  int N = s->n; double *r = malloc(sizeof(double) * N), *dx = malloc(sizeof(double) * N), rr = INFINITY;
  if (s->have && !s->sp) {
    memcpy(x, b, sizeof(double) * N);
    SparseSolve(s->F, (DenseVector_Double){.count = N, .data = x});
    rr = resid(s, b, x, r);
    for (int it = 0; it < MAX_REFINE && rr > TOL_REFINE; it++) {   /* Nachiteration */
      memcpy(dx, r, sizeof(double) * N);
      SparseSolve(s->F, (DenseVector_Double){.count = N, .data = dx});
      for (int i = 0; i < N; i++) x[i] += dx[i];
      double rn = resid(s, b, x, r);
      if (dbg) fprintf(stderr, "[accel]   Nachiteration %d: %.3e -> %.3e\n", it + 1, rr, rn);
      if (!(rn < 0.5 * rr)) { if (rn < rr) rr = rn; break; }
      rr = rn;
    }
    if (dbg) fprintf(stderr, "[accel] Loesung: rel. Residuum %.3e\n", rr);
    if (!(rr <= TOL_FALLBACK)) {
      char why[64]; snprintf(why, sizeof why, "Residuum %.1e nach Nachiteration", rr);
      sp_factor(s, why);
    }
  }
  if (s->sp) {
    double *xs = malloc(sizeof(double) * N);
    spf_solve(s->sp, b, xs);
    double rs = resid(s, b, xs, r);
    if (dbg || rr < INFINITY) fprintf(stderr, "[accel] SPOOLES-Loesung: rel. Residuum %.3e\n", rs);
    if (!(rs >= rr)) memcpy(x, xs, sizeof(double) * N);   /* die bessere Loesung nehmen */
    free(xs);
  }
  free(r); free(dx);
}

void pardiso_(void *pt, ITG *maxfct, ITG *mnum, ITG *mtype, ITG *phase, ITG *n, double *a, ITG *ia, ITG *ja,
              ITG *perm, ITG *nrhs, ITG *iparm, ITG *msglvl, double *b, double *x, ITG *error) {
  if (dbg < 0) { dbg = envon("CCX_ACCEL_DEBUG"); force_sp = envon("CCX_ACCEL_FORCE_SPOOLES"); }
  Slot *s = slot(pt);
  *error = 0;
  if (*phase <= 0) { release(s); s->pt = NULL; return; }
  if (*phase == 11 || *phase == 12 || *phase == 22) {
    release(s);
    s->mtype = *mtype; s->n = *n; s->a = a; s->ia = ia; s->ja = ja;
    if (force_sp) { if (!sp_factor(s, "erzwungen (CCX_ACCEL_FORCE_SPOOLES)")) *error = -4; }
    else if (!accel_factor(s) && !sp_factor(s, "Accelerate-Zerlegung fehlgeschlagen")) {
      fprintf(stderr, "*ERROR in accel_pardiso: Matrix weder mit Accelerate noch mit SPOOLES zerlegbar (singulaer?)\n");
      *error = -4;
    }
    return;
  }
  if (*phase == 33 || *phase == 13 || *phase == 23) {
    if (!s->have && !s->sp) { *error = -1; return; }
    for (int r = 0; r < *nrhs; r++) solve_one(s, b + (long)r * *n, x + (long)r * *n);
  }
}
