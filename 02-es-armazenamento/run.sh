#!/usr/bin/env bash
# =============================================================================
#  E/S e armazenamento (fio)
#
#  Faz tudo de uma vez, na sua maquina:
#    1) coleta a identificacao da maquina (CPU / RAM / SSD / GPU)
#    2) checa/instala o fio
#    3) cria um arquivo de teste de 1 GB (testfile)
#    4) roda 2 cenarios: leitura sequencial 1M e leitura aleatoria 4k
#       (saida em JSON -> estavel entre versoes do fio)
#    5) monta a tabela (MB/s, MiB/s, IOPS, latencia) com o parse_fio.py
#
#  USO:   bash run.sh
#         FORCE=1 bash run.sh   # refaz a medicao do zero
# =============================================================================


cd "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit 1

OUT_ID="identificacao.txt"
TESTFILE="testfile"
SEQ_JSON="seqread.json"
RND_JSON="randread.json"

azul(){  printf "\033[1;34m%s\033[0m\n" "$*"; }
ok(){    printf "  \033[1;32mok\033[0m %s\n" "$*"; }
aviso(){ printf "  \033[1;33m!  \033[0m%s\n" "$*"; }
erro(){  printf "  \033[1;31mERRO\033[0m %s\n" "$*"; }

OS="$(uname -s 2>/dev/null)"
azul "==> E/S e armazenamento (fio)"; echo

# ---------- 1. IDENTIFICACAO -------------------------------------------------
azul "[1/6] Coletando identificacao da maquina -> $OUT_ID"
{
  echo "IDENTIFICACAO DA MAQUINA"
  echo "======================================"
  echo
  echo "Data.........: $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "Hostname.....: $(hostname 2>/dev/null)"
  echo
  echo "----- Sistema Operacional -----"
  uname -a
  [ -r /etc/os-release ] && ( . /etc/os-release && echo "Distro: $PRETTY_NAME" )
  echo
  echo "----- CPU -----"
  if command -v lscpu >/dev/null 2>&1; then
    lscpu | grep -E "Model name|Architecture|^CPU\(s\)|Thread|Core|Socket|Vendor"
  elif [ "$OS" = "Darwin" ]; then
    sysctl -n machdep.cpu.brand_string 2>/dev/null
  fi
  echo
  echo "----- Memoria RAM -----"
  command -v free >/dev/null 2>&1 && free -h
  echo
  echo "----- Armazenamento (SSD / HD) -----"
  if command -v lsblk >/dev/null 2>&1; then
    lsblk -d -o NAME,MODEL,SIZE,ROTA,TYPE,TRAN 2>/dev/null
    echo "(ROTA=0 -> SSD/flash ; ROTA=1 -> HD magnetico ; TRAN = nvme/sata/usb)"
  fi
  echo
  echo "----- GPU -----"
  if command -v lspci >/dev/null 2>&1; then
    lspci | grep -Ei 'vga|3d|display' || echo "(nenhuma GPU listada)"
  fi
} > "$OUT_ID" 2>&1
ok "$OUT_ID gerado"; echo

# ---------- 2. DEPENDENCIAS --------------------------------------------------
azul "[2/6] Verificando dependencias (fio + python3)"
FALTOU=0
command -v python3 >/dev/null 2>&1 && ok "python3" || { erro "python3 ausente"; FALTOU=1; }
if command -v fio >/dev/null 2>&1; then
  ok "fio ($(fio --version 2>/dev/null))"
else
  aviso "fio ausente - tentando instalar..."
  if   command -v apt    >/dev/null 2>&1; then sudo apt update -y >/dev/null 2>&1; sudo apt install -y fio >/dev/null 2>&1
  elif command -v dnf    >/dev/null 2>&1; then sudo dnf install -y fio >/dev/null 2>&1
  elif command -v pacman >/dev/null 2>&1; then sudo pacman -S --noconfirm fio >/dev/null 2>&1
  elif command -v brew   >/dev/null 2>&1; then brew install fio >/dev/null 2>&1
  fi
  command -v fio >/dev/null 2>&1 && ok "fio instalado" || { erro "instale o fio manualmente (ex.: sudo apt install fio)"; FALTOU=1; }
fi
[ "$FALTOU" = 1 ] && exit 1
echo

# ioengine: no Linux com libaio o iodepth=32 enche a fila de verdade.
ENGINE_RND=""
if [ "$OS" = "Linux" ] && fio --enghelp 2>/dev/null | grep -qiw libaio; then
  ENGINE_RND="--ioengine=libaio"; ok "usando ioengine=libaio (iodepth=32 efetivo)"
else
  aviso "libaio indisponivel -> engine sincrono (a comparacao seq x rand continua valida)"
fi
echo

# ---------- 3. ARQUIVO DE TESTE ---------------------------------------------
azul "[3/6] Preparando arquivo de teste de 1 GB -> $TESTFILE"
PRECISA_CRIAR=1
if [ -f "$TESTFILE" ] && [ "${FORCE:-0}" != "1" ]; then
  [ "$(wc -c < "$TESTFILE" 2>/dev/null || echo 0)" -ge 1073741824 ] && { PRECISA_CRIAR=0; aviso "reutilizando $TESTFILE"; }
fi
if [ "$PRECISA_CRIAR" = 1 ]; then
  rm -f "$TESTFILE"
  if   command -v fallocate >/dev/null 2>&1 && fallocate -l 1G "$TESTFILE" 2>/dev/null; then ok "criado com fallocate"
  elif command -v mkfile    >/dev/null 2>&1 && mkfile 1g "$TESTFILE" 2>/dev/null;        then ok "criado com mkfile"
  else dd if=/dev/zero of="$TESTFILE" bs=1M count=1024 status=none 2>/dev/null && ok "criado com dd" || { erro "falha ao criar $TESTFILE"; exit 1; }
  fi
fi
echo

# ---------- 4. RODAR O FIO ---------------------------------------------------
roda_fio(){
  local nome="$1" saida="$2"; shift 2
  echo "  > $nome ..."
  if ! fio --name="$nome" --filename="$TESTFILE" --size=1G --direct=1 \
           --runtime=20 --time_based --output-format=json "$@" > "$saida" 2>/dev/null; then
    aviso "$nome: --direct=1 falhou (O_DIRECT nao suportado). Refazendo com --direct=0."
    fio --name="$nome" --filename="$TESTFILE" --size=1G --direct=0 \
        --runtime=20 --time_based --output-format=json "$@" > "$saida" 2>/dev/null \
      || { erro "$nome: o fio falhou."; return 1; }
  fi
  ok "$saida gerado"
}
azul "[4/6] Rodando o fio (cada teste leva ~20s)"
roda_fio "seqread"  "$SEQ_JSON" --rw=read     --bs=1M                          || exit 1
roda_fio "randread" "$RND_JSON" --rw=randread --bs=4k --iodepth=32 $ENGINE_RND || exit 1
echo

# ---------- 5. TABELA --------------------------------------------------------
azul "[5/6] Montando a tabela"
python3 parse_fio.py "$SEQ_JSON" "$RND_JSON" || { erro "falha ao processar os JSON"; exit 1; }
echo

# ---------- 6. EMPACOTAR -----------------------------------------------------
azul "[6/6] Montando a entrega"
DEST="entrega"; rm -rf "$DEST"; mkdir -p "$DEST"
for f in "$OUT_ID" tabela.md tabela.csv run.sh parse_fio.py "$SEQ_JSON" "$RND_JSON"; do
  [ -f "$f" ] && cp "$f" "$DEST/"
done
if command -v zip >/dev/null 2>&1; then
  ( cd "$DEST" && zip -q -r ../entrega.zip . ) && ok "entrega.zip criado"
else
  aviso "zip indisponivel; entregue a pasta '$DEST/'"
fi
echo
azul "PRONTO. Confira a pasta 'entrega/'."
echo "  identificacao.txt  -> CPU / RAM / SSD / GPU + seus dados"
echo "  tabela.md/.csv     -> os 2 cenarios (MB/s, MiB/s, IOPS, latencia)"
echo "  parse_fio.py + run.sh -> os codigos"
echo "  seqread.json + randread.json     -> dados brutos do fio"
