/* Stub: Accelerate statt MKL */
#define MKL_DOMAIN_PARDISO 4
static inline int mkl_domain_set_num_threads(int n,int d){(void)n;(void)d;return 0;}
