# E/S e armazenamento (fio)

## Máquina utilizada

| Componente | Especificação |
|---|---|
| CPU | 11th Gen Intel Core i7-1165G7 @ 2.80 GHz (4 núcleos / 8 threads) |
| RAM | 16 GiB |
| Armazenamento | Disco virtual de 1 TB (WSL2, sobre o SSD do host) |
| SO | Ubuntu 22.04.5 LTS (WSL2, kernel 6.6) |
| fio | versão 3.28, `ioengine=libaio` |

## Método

Criei um arquivo de teste de 1 GB e rodei dois cenários de leitura com o `fio`, salvando a saída em JSON (formato estável entre versões):

```
fallocate -l 1G testfile

# sequencial: blocos grandes (1 MB)
fio --name=seqread  --filename=testfile --rw=read     --bs=1M \
    --size=1G --direct=1 --runtime=20 --time_based --output-format=json > seqread.json

# aleatória: blocos pequenos (4 KB), fila de 32 requisições
fio --name=randread --filename=testfile --rw=randread --bs=4k --iodepth=32 --ioengine=libaio \
    --size=1G --direct=1 --runtime=20 --time_based --output-format=json > randread.json
```

O `parse_fio.py` lê os dois JSON e monta a tabela com bandwidth, IOPS e latência média. Toda a execução está automatizada em `run.sh`.

## Resultados

| Cenário | Bandwidth (MB/s) | Bandwidth (MiB/s) | IOPS | Latência média (µs) |
|---|---:|---:|---:|---:|
| Leitura sequencial (bs=1M) | 40.040,0 | 38.185,1 | 38.185,1 | 25,9 |
| Leitura aleatória (bs=4k, iodepth=32) | 2.683,0 | 2.558,7 | 655.029,1 | 48,6 |

A leitura sequencial entregou **~14,9× mais vazão** (MB/s) que a aleatória; em contrapartida, a aleatória fez **~17× mais operações por segundo** (IOPS). Os dois números refletem o mesmo fenômeno por ângulos diferentes, como explico abaixo.

----

A leitura **sequencial em blocos de 1 MB** chegou a ~40.040 MB/s, enquanto a **aleatória em blocos de 4 KB** ficou em ~2.683 MB/s. A explicação está na relação **bandwidth = IOPS × tamanho do bloco**. Cada operação de E/S paga um custo fixo (localizar o endereço, enfileirar o comando, esperar a resposta do controlador), independente do tamanho do bloco. Mover 1 MB por operação dilui esse custo fixo sobre muitos bytes; mover apenas 4 KB por operação paga o mesmo overhead para transferir 256× menos dados. Por isso, no cenário aleatório o gargalo deixa de ser "quantos bytes por segundo" e passa a ser **quantas operações por segundo** o dispositivo aguenta — e foi exatamente aí que o teste registrou 655.029 IOPS, contra apenas 38.185 do sequencial. A fila de 32 requisições (`iodepth=32`) ajudou a sustentar esse IOPS alto, mantendo o dispositivo sempre ocupado.

Há ainda o fator de localidade: na leitura sequencial os blocos são vizinhos, o que permite *prefetch* e leituras casadas; na aleatória, cada acesso vai para um ponto diferente, sem reaproveitamento. Em um **HDD**, essa diferença seria gigantesca, porque cada acesso aleatório exige o tempo mecânico de busca (*seek*) da cabeça de leitura; em **SSD/NVMe** a diferença é menor (não há partes móveis), mas continua existindo, porque o overhead por operação não desaparece.

A consequência prática casa com a referência da Oracle sobre arquitetura NVMe: **um banco de dados**, que faz muitas leituras/escritas pequenas e espalhadas (índices, registros isolados), depende de **IOPS alto e latência baixa** — por isso bancos pedem SSD/NVMe. Já um **streaming de vídeo**, que lê arquivos grandes do início ao fim, depende de **bandwidth sequencial (MB/s)** — para esse caso, até um disco mais simples basta, desde que a vazão sustentada cubra o *bitrate* do vídeo.

### Ressalva sobre o ambiente (WSL2)

Os valores absolutos estão altos demais para um SSD físico (um NVMe rápido faz ~7 GB/s, não 40 GB/s). Isso ocorre porque o teste rodou em **WSL2**: o `--direct=1` não é totalmente honrado nessa camada e o arquivo de 1 GB coube no **cache de página em RAM** do host. A evidência está nos próprios JSON — o `disk_util` ficou em **0,1%** (sequencial) e **1,1%** (aleatória), com `read_ios` praticamente zero, ou seja, o disco físico quase não foi tocado; e o `sys_cpu` de **94,5%** no sequencial indica cópia de memória, não E/S de dispositivo. Na prática, medi a velocidade do caminho **cache/RAM**, não a do SSD. Mesmo assim, a comparação **sequencial × aleatória continua válida e ilustra o conceito**, já que ambos os cenários passaram pela mesma camada e a diferença de ~15× na vazão reflete fielmente o efeito do tamanho do bloco. Para medir o dispositivo de verdade, o ideal seria rodar em Linux nativo (não-WSL) com `--direct=1` efetivo e um arquivo maior que a RAM.

## Referências

- **Oracle Linux Blog, *Overview of NVMe Architecture*** — base para a distinção entre cargas de IOPS (banco de dados) e de bandwidth (streaming) e para entender por que o overhead por operação domina em blocos pequenos.
- **fio HOWTO (fio.readthedocs.io)** — significado dos campos `bw_bytes`, `iops`, `lat_ns` e do uso de `--direct`, `iodepth` e `ioengine=libaio`.