# CPU vs GPU pelo navegador (WebGPU)

## Máquina

| Componente | Especificação |
|---|---|
| CPU | 11th Gen Intel Core i7-1165G7 @ 2.80 GHz (4 núcleos / 8 threads) |
| GPU | Intel Iris Xe Graphics (integrada, arquitetura Xe-LP / gen-12lp) |
| RAM | 16 GiB (no WSL; host com mais) |
| Navegador | Chrome/Edge 148, WebGPU habilitado |

A identificação de hardware do terminal (`identificacao.txt`) foi coletada no WSL2, onde a GPU aparece apenas como dispositivo paravirtualizado. O benchmark, porém, rodou no navegador do **Windows host**, e foi lá que o adaptador WebGPU expôs a GPU real: **Intel, arquitetura gen-12lp** — ou seja, a **Intel Iris Xe** integrada ao próprio i7-1165G7 (o Chrome mascara o modelo exato por privacidade, daí "device não exposto").

## Método

A página `gpu-webgpu.html` multiplica duas matrizes N×N em duas versões e cronometra cada uma com `performance.now()`:

- **CPU** — JavaScript puro, com o triplo laço clássico (uma célula de cada vez).
- **GPU** — um *compute shader* em WGSL, em que cada invocação calcula uma célula do resultado, identificada por `@builtin(global_invocation_id)`. O shader e o formato de matriz `[linhas, colunas, ...dados]` seguem o tutorial oficial do Chrome.

Dois cuidados garantem que a medição da GPU seja honesta: o tempo só para **depois** de `await device.queue.onSubmittedWorkDone()` (caso contrário a GPU devolveria tempos falsos, da ordem de 0,1 ms), e cada tamanho roda um descarte de aquecimento seguido do melhor de 3. A página ainda valida que CPU e GPU chegaram ao mesmo resultado (tolerância de float32).

## Resultados

| Tamanho (N×N) | CPU (ms) | GPU (ms) | Speedup (CPU/GPU) | Quem venceu |
|---|---:|---:|---:|---|
| 128×128 | 13,60 | 3,30 | 4,12× | GPU |
| 512×512 | 559,00 | 14,40 | 38,82× | GPU |
| 1024×1024 | 7.455,80 | 117,30 | 63,56× | GPU |

*Speedup = tempo CPU ÷ tempo GPU. Valor > 1 significa GPU mais rápida.*

## Comentário

Em todos os três tamanhos testados a **GPU venceu**, e a vantagem cresceu rapidamente com o tamanho da matriz: de **4,12×** em 128×128 para **63,56×** em 1024×1024. Nesta última, a GPU resolveu em 117,30 ms o que o JavaScript puro levou 7.455,80 ms — quase 7,5 segundos travando a aba.

A razão está na natureza do problema. Multiplicar matrizes N×N custa **O(N³)**: são N² células no resultado e cada uma exige N multiplicações-soma. A CPU em JavaScript executa esse trabalho **sequencialmente**, uma célula por vez. A GPU executa o mesmo compute shader **em paralelo**: seus muitos núcleos calculam várias células ao mesmo tempo, cada invocação responsável por uma posição. Por outro lado, a GPU paga um **custo fixo** que a CPU não tem: criar buffers, copiar os dados para a memória da GPU, despachar o *compute pass* e trazer o resultado de volta. A regra que decide quem ganha é a comparação entre esse overhead (quase constante) e o trabalho paralelizável (que cresce com N³). Em matrizes pequenas o overhead pesa mais; em matrizes grandes o paralelismo domina e a GPU dispara na frente — exatamente o comportamento observado: o salto de speedup de 4× para 39× e depois 64× mostra o overhead sendo diluído à medida que N cresce.

Sobre o **ponto de virada**: nesta máquina a GPU já era mais rápida no **menor tamanho testado (128×128)**, então o cruzamento real está em algum ponto **abaixo de 128**, que o experimento não chega a medir. O tutorial do Chrome cita a virada em torno de **~256×256**; a diferença é esperada, porque esse limiar depende do hardware (uma Iris Xe integrada e moderna) e, principalmente, de quão lenta é a versão CPU de referência — o JavaScript puro é um piso bem baixo de desempenho, o que antecipa a vantagem da GPU. Se a versão CPU fosse otimizada (blocagem, SIMD/WASM), o cruzamento subiria. Em suma, o resultado confirma o conceito da aula — a GPU compensa quando há trabalho paralelo suficiente para cobrir o custo de transferência — e nesta máquina esse ponto chega cedo.

## Referências

- **Google Chrome Developers, *Get started with GPU Compute on the web*** — origem do *compute shader* WGSL, do formato de matriz e do alerta sobre esperar `onSubmittedWorkDone()` antes de cronometrar; também a fonte do limiar de referência (~256×256).
- **WebGPU Fundamentals** — modelo sem estado global do WebGPU (pipeline, bind group, command encoder, `queue.submit`), que justifica por que a medição precisa aguardar o término da fila.