#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Le 'resultado.csv' (gerado por ./cachebench) e plota o grafico da hierarquia
de memoria em 'hierarquia_memoria.png'.

A linha em destaque (vermelha) usa stride = 64 B (uma linha de cache), que e a
que melhor expoe a latencia de cada nivel. As linhas cinzas ao fundo sao a
"montanha de memoria": as demais familias de stride.

As linhas tracejadas verticais marcam os tamanhos reais de cache desta maquina
(L1d, L2, L3), lidos do lscpu do i7-1165G7. Ajuste as constantes abaixo para
rodar em outra maquina.

Dependencia: matplotlib.
"""

import csv
from collections import defaultdict

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.ticker as mticker

CSV = "resultado.csv"

# Caches desta maquina (i7-1165G7), em KiB.
L1_KIB = 48      # L1d por nucleo
L2_KIB = 1280    # 1.25 MiB por nucleo
L3_KIB = 12288   # 12 MiB compartilhada


def ler_csv():
    """stride_bytes -> lista ordenada de (size_bytes, ns_per_access)."""
    por_stride = defaultdict(list)
    with open(CSV, newline="") as fh:
        for row in csv.DictReader(fh):
            por_stride[int(row["stride_bytes"])].append(
                (int(row["size_bytes"]), float(row["ns_per_access"])))
    for s in por_stride:
        por_stride[s].sort()
    return por_stride


def fmt_kib(kib):
    if kib < 1024:
        return f"{kib} KiB"
    mib = kib / 1024
    return f"{mib:g} MiB"  # 1.25 MiB, 12 MiB (sem zeros sobrando)


def plotar(por_stride):
    fig, ax = plt.subplots(figsize=(10, 6))

    # Familia cinza: demais strides (a "montanha de memoria").
    for stride, pts in por_stride.items():
        if 4 <= stride <= 4096:
            ax.plot([p[0] / 1024.0 for p in pts], [p[1] for p in pts],
                    color="0.8", lw=1, zorder=1)

    # Linha principal: stride = 64 B (uma linha de cache).
    linha = sorted(por_stride[64])
    ax.plot([p[0] / 1024.0 for p in linha], [p[1] for p in linha],
            "o-", color="#c0392b", lw=2.4, ms=5, zorder=3,
            label="stride = 64 B (1 linha de cache)")

    ymax = max(p[1] for pts in por_stride.values() for p in pts) * 1.05
    for kib, cor, nome in [(L1_KIB, "#2980b9", "L1d"),
                           (L2_KIB, "#27ae60", "L2"),
                           (L3_KIB, "#8e44ad", "L3")]:
        ax.axvline(kib, color=cor, ls="--", lw=1.5, zorder=2)
        ax.text(kib, ymax * 0.96, f" {nome} {fmt_kib(kib)}", color=cor,
                fontsize=9, rotation=90, va="top")

    ax.set_xscale("log", base=2)
    ax.xaxis.set_major_formatter(mticker.FuncFormatter(
        lambda v, p: f"{v / 1024:.0f} MB" if v >= 1024 else f"{v:.0f} KB"))
    ax.set_xlabel("Tamanho do array (escala log)")
    ax.set_ylabel("Tempo medio por acesso (ns)")
    ax.set_title("Hierarquia de memoria - benchmark Saavedra-Barrera")
    ax.grid(True, which="both", ls=":", alpha=0.4)
    ax.set_ylim(0, ymax)
    ax.legend(loc="upper left")
    fig.tight_layout()
    fig.savefig("hierarquia_memoria.png", dpi=150)
    print("  -> hierarquia_memoria.png")


def main():
    por_stride = ler_csv()
    plotar(por_stride)


if __name__ == "__main__":
    main()
