#!/usr/bin/env bash
# =============================================================================
#  - Identificacao da maquina (PUC-Campinas / Arquitetura de Computadores)
#  Gera 'identificacao.txt' com CPU / RAM / SSD / GPU reais da SUA maquina.
#
#  Por que este script existe?
#    Roda no NAVEGADOR (WebGPU). O navegador, por privacidade,
#    mascara o modelo exato da GPU. Entao a identificacao "de verdade" sai aqui,
#    no terminal (lscpu/lsblk/lspci)
#
#    bash identifica_maquina.sh
# =============================================================================

cd "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 1
OUT="identificacao.txt"

azul(){ printf "\033[1;34m%s\033[0m\n" "$*"; }
ok(){   printf "  \033[1;32mok\033[0m %s\n" "$*"; }

azul "==> - coletando identificacao da maquina -> $OUT"

OS="$(uname -s)"

{
  echo "- IDENTIFICACAO DA MAQUINA"
  echo "======================================"
  echo
  echo "Data.........: $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "Hostname.....: $(hostname 2>/dev/null)"
  echo
  echo "----- Sistema Operacional -----"
  uname -a
  if [ -r /etc/os-release ]; then ( . /etc/os-release && echo "Distro: $PRETTY_NAME" ); fi
  echo

  if [ "$OS" = "Darwin" ]; then
    # ---------------- macOS ----------------
    echo "----- CPU -----"
    sysctl -n machdep.cpu.brand_string 2>/dev/null
    echo "Nucleos logicos: $(sysctl -n hw.logicalcpu 2>/dev/null)"
    echo "Nucleos fisicos: $(sysctl -n hw.physicalcpu 2>/dev/null)"
    echo
    echo "----- Memoria RAM -----"
    awk -v b="$(sysctl -n hw.memsize 2>/dev/null)" 'BEGIN{printf "RAM total: %.1f GB\n", b/1024/1024/1024}'
    echo
    echo "----- Armazenamento (SSD / HD) -----"
    system_profiler SPStorageDataType 2>/dev/null | grep -E "Device Name|Medium Type|Capacity|Protocol|Solid" | sed 's/^ */  /'
    echo
    echo "----- GPU -----"
    system_profiler SPDisplaysDataType 2>/dev/null | grep -E "Chipset Model|Vendor|VRAM|Metal" | sed 's/^ */  /'
  else
    # ---------------- Linux ----------------
    echo "----- CPU -----"
    if command -v lscpu >/dev/null; then
      lscpu | grep -E "Model name|Nome do modelo|Architecture|Arquitet|^CPU\(s\)|Thread|N.cleo|Core|Socket|MHz|Vendor"
      echo
      echo "Caches:"
      lscpu -C 2>/dev/null || lscpu | grep -i cache
    else
      echo "(lscpu indisponivel)"
    fi
    echo
    echo "----- Memoria RAM -----"
    if command -v free >/dev/null; then free -h; else echo "(free indisponivel)"; fi
    echo
    echo "----- Armazenamento (SSD / HD) -----"
    if command -v lsblk >/dev/null; then
      lsblk -d -o NAME,MODEL,SIZE,ROTA,TYPE,TRAN 2>/dev/null
      echo "(ROTA=0 -> SSD/flash ; ROTA=1 -> HD magnetico ; TRAN = nvme/sata/usb)"
    else
      echo "(lsblk indisponivel)"
    fi
    echo
    echo "----- GPU -----"
    if command -v nvidia-smi >/dev/null 2>&1; then
      nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader 2>/dev/null
    fi
    if command -v lspci >/dev/null; then
      lspci | grep -Ei 'vga|3d|display' || echo "(nenhuma GPU listada via lspci)"
    elif command -v lshw >/dev/null; then
      lshw -C display 2>/dev/null | grep -E 'product|vendor' || echo "(lshw sem dados de display)"
    else
      echo "(nao detectado - no Linux instale pciutils p/ ter lspci: sudo apt install pciutils)"
    fi
  fi
  echo
  echo "----- Navegador usado na -----"
  echo "(preencha: Chrome/Edge versao ___ — confira em chrome://version)"
} > "$OUT" 2>&1

ok "$OUT gerado"
echo
echo "Confira o conteudo:"
echo "  cat $OUT"
