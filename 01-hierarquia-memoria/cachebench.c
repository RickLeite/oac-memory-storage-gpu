/*
 * cachebench.c - benchmark de hierarquia de memoria (variacao Saavedra-Barrera)
 *
 * Percorre arrays de tamanhos crescentes (1 KB ate 64 MB), variando o passo
 * (stride) entre os acessos, e mede o tempo medio por acesso em nanossegundos.
 * Cada tamanho de array que ainda "cabe" inteiro em um nivel da cache produz
 * um patamar de tempo; quando o array ultrapassa a capacidade do nivel, o
 * tempo sobe (um "degrau"), revelando L1, L2, L3 e a RAM.
 *
 * Compilar:  gcc -O2 -o cachebench cachebench.c
 * Rodar:     ./cachebench > resultado.csv
 */
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#define CACHE_MIN (1024)            /* menor array: 1 KB  */
#define CACHE_MAX (64 * 1024 * 1024) /* maior array: 64 MB */
#define SAMPLE 10                   /* repeticoes para amortizar o relogio */

/* Relogio monotonico de alta resolucao, em segundos. */
static double now_seconds(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

#define N_MAX (CACHE_MAX / sizeof(int))
volatile int x[N_MAX];   /* volatile impede o compilador de eliminar o laco */

int main(void) {
    printf("size_bytes,stride_bytes,ns_per_access\n");

    for (size_t csize = CACHE_MIN; csize <= CACHE_MAX; csize *= 2) {
        size_t n = csize / sizeof(int);                /* qtd de ints no array */
        for (size_t stride = 1; stride <= n / 2; stride *= 2) {
            size_t visits = (n + stride - 1) / stride; /* indices tocados por passada */
            long long steps = 0;
            double seconds = 0.0;

            /* Repete ate acumular >= 0.5 s para estabilizar a medida. */
            do {
                double t0 = now_seconds();
                for (int rep = 0; rep < SAMPLE; rep++)
                    for (size_t idx = 0; idx < n; idx += stride)
                        x[idx] = x[idx] + 1;
                steps++;
                seconds += now_seconds() - t0;
            } while (seconds < 0.5);

            long long total = steps * (long long)SAMPLE * (long long)visits;
            printf("%zu,%zu,%.2f\n",
                   csize,
                   stride * sizeof(int),
                   seconds * 1e9 / (double)total);
        }
    }
    return 0;
}
