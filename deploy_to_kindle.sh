#!/usr/bin/env bash
set -e

echo "╔═══════════════════════════════════════════════════╗"
echo "║   Instalador do KindleReilly (KOReader Nativo)    ║"
echo "║            100% Lua - Sem Python                  ║"
echo "╚═══════════════════════════════════════════════════╝"

# Detect Kindle mount point
KINDLE_ROOT=""
CANDIDATES=(
    "/Volumes/Kindle"
    "/mnt/Kindle"
    "/media/$USER/Kindle"
    "/run/media/$USER/Kindle"
)

for c in "${CANDIDATES[@]}"; do
    if [ -d "$c/documents" ]; then
        KINDLE_ROOT="$c"
        break
    fi
done

if [ -z "$KINDLE_ROOT" ]; then
    echo "[!] Kindle não encontrado montado via USB."
    echo "    Conecte o Kindle via cabo USB e execute este script novamente."
    exit 1
fi

echo "[*] Kindle detectado em: $KINDLE_ROOT"

# 1. Remover versão antiga legada em Python (Extensão KUAL)
if [ -d "$KINDLE_ROOT/extensions/kindlereilly" ]; then
    echo "[*] Removendo versão antiga em Python de $KINDLE_ROOT/extensions/kindlereilly..."
    rm -rf "$KINDLE_ROOT/extensions/kindlereilly"
fi

# 2. Instalar Plugin Nativo KOReader
echo "[*] Instalando Plugin Nativo do KOReader..."
if [ -d "$KINDLE_ROOT/koreader/plugins" ]; then
    KOREADER_PLUGINS="$KINDLE_ROOT/koreader/plugins"
elif [ -d "$KINDLE_ROOT/extensions/koreader/plugins" ]; then
    KOREADER_PLUGINS="$KINDLE_ROOT/extensions/koreader/plugins"
else
    mkdir -p "$KINDLE_ROOT/koreader/plugins"
    KOREADER_PLUGINS="$KINDLE_ROOT/koreader/plugins"
fi

rm -rf "$KOREADER_PLUGINS/kindlereilly.koplugin"
cp -r plugins/kindlereilly.koplugin "$KOREADER_PLUGINS/"

# 3. Criar diretório de livros da O'Reilly
mkdir -p "$KINDLE_ROOT/documents/Oreilly"

# 4. Auto-detectar e transferir credenciais do PC para o Kindle
if [ ! -f "config.json" ] || ! grep -q "orm-jwt" config.json 2>/dev/null; then
    echo "[*] Tentando detectar login da O'Reilly nos navegadores do seu computador..."
    uv run main.py auth 2>/dev/null || python3 main.py auth 2>/dev/null || true
fi

if [ -f "config.json" ]; then
    mkdir -p "$KINDLE_ROOT/koreader/settings"
    cp config.json "$KINDLE_ROOT/koreader/settings/kindlereilly.json" 2>/dev/null || true
    echo "[*] Credenciais de autenticação copiadas para o Kindle."
fi

echo ""
echo "🎉 Instalação e configuração concluídas com sucesso!"
echo "------------------------------------------------------------"
echo "Como usar no Kindle:"
echo "1. Ejete o Kindle e abra o KOReader."
echo "2. No menu superior -> selecione '📚 O'Reilly Learning'."
echo "3. Escolha '🔍 Buscar e Baixar Livro'."
echo "4. O livro é baixado e empacotado em EPUB nativamente,"
echo "   abrindo instantaneamente na sua tela!"
echo "------------------------------------------------------------"
