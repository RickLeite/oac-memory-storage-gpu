// =============================================================================
//  Multiplicação de matrizes CPU vs GPU (WebGPU)
//
//  Baseado no tutorial oficial:
//    Google Chrome Developers — "Get started with GPU Compute on the web"
//    https://developer.chrome.com/docs/capabilities/web-apis/gpu-compute
//  e na documentação WebGPU Fundamentals (https://webgpufundamentals.org/).
//
//  Pontos que estão garantidos aqui:
//    • 3 tamanhos: 128, 512, 1024
//    • cronometragem com performance.now()
//    • await device.queue.onSubmittedWorkDone() ANTES de parar o relógio
//      (senão a GPU dá tempos falsos, tipo 0,1 ms para 1024×1024)
//    • speedup = tempo_CPU / tempo_GPU
//
// =============================================================================

const SIZES = [128, 512, 1024];
const TILE  = 8;   // @workgroup_size(8,8), igual ao tutorial do Chrome

// ---- matriz no formato do tutorial: [linhas, colunas, ...dados] -------------
function makeMatrix(rows, cols) {
  const m = new Float32Array(2 + rows * cols);
  m[0] = rows; m[1] = cols;
  for (let i = 2; i < m.length; i++) m[i] = Math.random();
  return m;
}

// ---- versão CPU: JavaScript puro (triplo laço) ------------------------------
function multiplyCPU(a, b) {
  const aRows = a[0], aCols = a[1], bCols = b[1];
  const out = new Float32Array(2 + aRows * bCols);
  out[0] = aRows; out[1] = bCols;
  for (let r = 0; r < aRows; r++) {
    for (let c = 0; c < bCols; c++) {
      let sum = 0;
      for (let k = 0; k < aCols; k++) {
        sum += a[2 + r * aCols + k] * b[2 + k * bCols + c];
      }
      out[2 + r * bCols + c] = sum;
    }
  }
  return out;
}

// ---- WGSL: shader de multiplicação (idêntico ao tutorial) -------------------
const WGSL = `
struct Matrix {
  size : vec2f,
  numbers : array<f32>,
}
@group(0) @binding(0) var<storage, read>       firstMatrix  : Matrix;
@group(0) @binding(1) var<storage, read>       secondMatrix : Matrix;
@group(0) @binding(2) var<storage, read_write> resultMatrix : Matrix;

@compute @workgroup_size(${TILE}, ${TILE})
fn main(@builtin(global_invocation_id) gid : vec3u) {
  if (gid.x >= u32(firstMatrix.size.x) || gid.y >= u32(secondMatrix.size.y)) {
    return;
  }
  resultMatrix.size = vec2(firstMatrix.size.x, secondMatrix.size.y);
  let resultCell = vec2(gid.x, gid.y);
  var result = 0.0;
  for (var i = 0u; i < u32(firstMatrix.size.y); i = i + 1u) {
    let a = i + resultCell.x * u32(firstMatrix.size.y);
    let b = resultCell.y + i * u32(secondMatrix.size.y);
    result = result + firstMatrix.numbers[a] * secondMatrix.numbers[b];
  }
  let index = resultCell.y + resultCell.x * u32(secondMatrix.size.y);
  resultMatrix.numbers[index] = result;
}`;

// ---- inicializa device + pipeline (uma vez) ---------------------------------
async function initGPU() {
  const adapter = await navigator.gpu.requestAdapter();
  if (!adapter) throw new Error("WebGPU indisponível (requestAdapter retornou null)");
  const device = await adapter.requestDevice();
  const module = device.createShaderModule({ code: WGSL });
  const pipeline = device.createComputePipeline({
    layout: "auto",
    compute: { module, entryPoint: "main" },
  });
  return { device, pipeline };
}

// ---- versão GPU: A·B, devolve tempo (ms) e resultado ------------------------
async function multiplyGPU(device, pipeline, a, b) {
  const aRows = a[0], bCols = b[1];

  const bufA = device.createBuffer({ mappedAtCreation: true, size: a.byteLength, usage: GPUBufferUsage.STORAGE });
  new Float32Array(bufA.getMappedRange()).set(a); bufA.unmap();

  const bufB = device.createBuffer({ mappedAtCreation: true, size: b.byteLength, usage: GPUBufferUsage.STORAGE });
  new Float32Array(bufB.getMappedRange()).set(b); bufB.unmap();

  const resultSize = Float32Array.BYTES_PER_ELEMENT * (2 + aRows * bCols);
  const bufR = device.createBuffer({ size: resultSize, usage: GPUBufferUsage.STORAGE | GPUBufferUsage.COPY_SRC });

  const bindGroup = device.createBindGroup({
    layout: pipeline.getBindGroupLayout(0),
    entries: [
      { binding: 0, resource: { buffer: bufA } },
      { binding: 1, resource: { buffer: bufB } },
      { binding: 2, resource: { buffer: bufR } },
    ],
  });

  const bufRead = device.createBuffer({ size: resultSize, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ });

  const t0 = performance.now();                 // <<< começa o relógio

  const enc = device.createCommandEncoder();
  const pass = enc.beginComputePass();
  pass.setPipeline(pipeline);
  pass.setBindGroup(0, bindGroup);
  pass.dispatchWorkgroups(Math.ceil(aRows / TILE), Math.ceil(bCols / TILE));
  pass.end();
  enc.copyBufferToBuffer(bufR, 0, bufRead, 0, resultSize);
  device.queue.submit([enc.finish()]);

  await device.queue.onSubmittedWorkDone();      // <<< ESPERA A GPU TERMINAR

  const t1 = performance.now();                 // <<< para o relógio

  await bufRead.mapAsync(GPUMapMode.READ);
  const out = new Float32Array(bufRead.getMappedRange().slice(0));
  bufRead.unmap();

  bufA.destroy(); bufB.destroy(); bufR.destroy(); bufRead.destroy();
  return { ms: t1 - t0, out };
}

// ---- executa os 3 tamanhos e imprime a tabela -------------------------------
async function main() {
  const { device, pipeline } = await initGPU();
  console.log("tamanho,cpu_ms,gpu_ms,speedup");
  for (const n of SIZES) {
    const A = makeMatrix(n, n);
    const B = makeMatrix(n, n);

    const c0 = performance.now();
    multiplyCPU(A, B);
    const cpuMs = performance.now() - c0;

    // 1 warm-up + melhor de 3
    await multiplyGPU(device, pipeline, A, B);
    let gpuMs = Infinity;
    for (let i = 0; i < 3; i++) {
      const { ms } = await multiplyGPU(device, pipeline, A, B);
      gpuMs = Math.min(gpuMs, ms);
    }
    const speedup = cpuMs / gpuMs;
    console.log(`${n},${cpuMs.toFixed(2)},${gpuMs.toFixed(2)},${speedup.toFixed(2)}`);
  }
}

main();
