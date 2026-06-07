# Hierarquia de memória

## Máquina

| Componente | Especificação |
|---|---|
| CPU | 11th Gen Intel Core i7-1165G7 @ 2.80 GHz (4 núcleos / 8 threads) |
| L1d | 48 KiB por núcleo (12-way) |
| L2 | 1.25 MiB por núcleo (20-way) |
| L3 | 12 MiB compartilhada (12-way) |
| Linha de cache | 64 bytes |
| RAM | 16 GiB |
| SO | Ubuntu 22.04.5 LTS (WSL2, kernel 6.6) |

Caches obtidas com `lscpu -C`; demais dados com `lscpu`, `free -h` e `lsblk`.

## Método

O benchmark (`cachebench.c`, variação do clássico Saavedra–Barrera) percorre arrays de tamanho crescente — de 1 KB a 64 MB — incrementando cada posição (`x[i] = x[i] + 1`). Para cada tamanho ele repete o percurso com diferentes passos (*stride*) e mede o tempo médio por acesso, em nanossegundos.

A linha em destaque do gráfico usa **stride de 64 bytes**, igual ao tamanho da linha de cache. Esse passo é proposital: a cada acesso o programa toca uma linha nova, anulando o *prefetch* de hardware e expondo a latência "crua" de cada nível. As linhas cinzas ao fundo são as demais famílias de stride (a "montanha de memória" descrita por Drepper).

![Hierarquia de memória](hierarquia_memoria.png)

Patamares medidos na linha de stride = 64 B:

| Nível | Faixa de tamanho | Tempo médio | Salto em relação ao anterior |
|---|---|---|---|
| L1d | até 48 KiB | ~0,49 ns | — |
| L2 | até 1.25 MiB | ~0,95 ns | 1,9× mais lento |
| L3 | até 12 MiB | ~1,54 ns | 1,6× mais lento |
| RAM | acima de 12 MiB | ~4,47 ns | 2,9× mais lento |

**Quatro níveis** ficaram visíveis, e as transições caem exatamente sobre os tamanhos de cache reportados pelo `lscpu`.

--

O gráfico mostra o tempo médio de acesso em função do tamanho do array. Cada **patamar** corresponde a uma faixa de tamanhos em que o array inteiro ainda cabe num nível da hierarquia: como quase todos os acessos são acertos (*hits*) nesse nível, o tempo se estabiliza perto da latência de acerto dele (~0,49 ns no L1d, ~0,95 ns no L2, ~1,54 ns no L3 e ~4,47 ns na RAM).

Os **degraus** surgem nas transições. Quando o array ultrapassa a capacidade de um nível, parte dos acessos passa a falhar (*miss*) e os dados precisam ser buscados no nível seguinte, mais lento. Isso é exatamente o que prevê a fórmula do tempo médio de acesso à memória (AMAT), discutida na aula 14 do MIT 6.004:

> AMAT = tempo_de_acerto + taxa_de_falhas × penalidade_de_falha

Enquanto o *working set* cabe no nível, a taxa de falhas é baixa e o AMAT fica colado no tempo de acerto daquele nível. Quando o array cresce e deixa de caber, a taxa de falhas dispara e o tempo "sobe um degrau" rumo à latência do nível inferior. As posições dos três degraus coincidem com os limites de 48 KiB (L1d), 1.25 MiB (L2) e 12 MiB (L3) da máquina, o que confirma a interpretação.

Dois detalhes finais, em linha com Drepper (*What Every Programmer Should Know About Memory*, partes 2 e 3): (1) as bordas dos degraus não são perfeitamente verticais, porque a cache é compartilhada com o sistema operacional e a política de substituição não é ideal — sempre há acessos que escapam um pouco antes ou depois do limite teórico; e (2) como o benchmark **escreve** além de ler, ainda existe o custo de *write-back* das linhas sujas quando o *working set* excede um nível, o que acentua a subida do tempo nos níveis mais altos. Comparando as curvas cinzas, vê-se também que os strides pequenos (acesso quase sequencial) ficam bem mais baixos: nesses casos o *prefetcher* adianta a próxima linha e mascara boa parte da latência — daí a escolha do stride de 64 B para a linha principal.

## Referências

- **Ulrich Drepper, *What Every Programmer Should Know About Memory*** — base da ideia de stride/“montanha de memória” e da escolha do passo de 64 B para anular o *prefetch* (partes 2 e 3).
- **MIT OCW 6.004, aula 14** — fórmula do AMAT usada para explicar por que cada degrau aparece.