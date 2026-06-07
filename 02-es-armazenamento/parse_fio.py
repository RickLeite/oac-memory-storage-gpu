#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# =============================================================================
#  parse_fio.py - (E/S e armazenamento)
#  Le os JSON do fio (seqread.json, randread.json) e monta a tabela com
#  bandwidth (MB/s e MiB/s), IOPS e latencia media de cada cenario.
#
#  Uso:  python3 parse_fio.py seqread.json randread.json
#  Gera: tabela.md, tabela.csv
# =============================================================================
import sys
import json


def carrega(caminho):
    with open(caminho, "r", encoding="utf-8", errors="replace") as f:
        return json.load(f)


def primeira_direcao(job):
    """Retorna o bloco de read/write que de fato teve I/O."""
    for chave in ("read", "write"):
        bloco = job.get(chave, {})
        if bloco.get("io_bytes", 0) > 0 or bloco.get("iops", 0) > 0:
            return bloco
    return job.get("read", {})


def latencia_us(bloco):
    """Latencia media em microssegundos (tenta varios campos por compatibilidade)."""
    for campo, fator in (("lat_ns", 1e-3), ("clat_ns", 1e-3),
                         ("lat", 1.0), ("clat", 1.0)):
        d = bloco.get(campo)
        if isinstance(d, dict) and d.get("mean", 0):
            return d["mean"] * fator
    return 0.0


def extrai(caminho):
    dados = carrega(caminho)
    bloco = primeira_direcao(dados["jobs"][0])
    bw_bytes = bloco.get("bw_bytes")
    if bw_bytes is None:                       # fio antigo: 'bw' em KiB/s
        bw_bytes = bloco.get("bw", 0) * 1024.0
    return {
        "mbs": bw_bytes / 1_000_000.0,          # MB/s (base 10, padrao de disco)
        "mibs": bw_bytes / (1024.0 * 1024.0),   # MiB/s (base 2)
        "iops": bloco.get("iops", 0.0),
        "lat_us": latencia_us(bloco),
    }


def fmt(n, casas=1):
    """Formata no padrao pt-BR (milhar com ponto, decimal com virgula)."""
    return f"{n:,.{casas}f}".replace(",", "X").replace(".", ",").replace("X", ".")


def main():
    if len(sys.argv) < 3:
        print("uso: python3 parse_fio.py seqread.json randread.json", file=sys.stderr)
        sys.exit(1)

    seq = extrai(sys.argv[1])
    rnd = extrai(sys.argv[2])
    seq_lbl = "Leitura sequencial (bs=1M)"
    rnd_lbl = "Leitura aleatoria (bs=4k, iodepth=32)"

    with open("tabela.md", "w", encoding="utf-8") as f:
        f.write("# Resultados do fio\n\n")
        f.write("| Cenario | Bandwidth (MB/s) | Bandwidth (MiB/s) | IOPS | Latencia media (us) |\n")
        f.write("|---|---:|---:|---:|---:|\n")
        f.write(f"| {seq_lbl} | {fmt(seq['mbs'])} | {fmt(seq['mibs'])} | {fmt(seq['iops'])} | {fmt(seq['lat_us'])} |\n")
        f.write(f"| {rnd_lbl} | {fmt(rnd['mbs'])} | {fmt(rnd['mibs'])} | {fmt(rnd['iops'])} | {fmt(rnd['lat_us'])} |\n")

    with open("tabela.csv", "w", encoding="utf-8") as f:
        f.write("cenario,bandwidth_MBps,bandwidth_MiBps,IOPS,latencia_media_us\n")
        f.write(f"seqread_1M,{seq['mbs']:.2f},{seq['mibs']:.2f},{seq['iops']:.2f},{seq['lat_us']:.2f}\n")
        f.write(f"randread_4k,{rnd['mbs']:.2f},{rnd['mibs']:.2f},{rnd['iops']:.2f},{rnd['lat_us']:.2f}\n")

    print(f"  seqread : {fmt(seq['mbs'])} MB/s | {fmt(seq['iops'])} IOPS")
    print(f"  randread: {fmt(rnd['mbs'])} MB/s | {fmt(rnd['iops'])} IOPS")
    print("  -> tabela.md, tabela.csv")


if __name__ == "__main__":
    main()
