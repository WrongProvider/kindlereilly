#!/usr/bin/env bash
set -e

echo "╔═══════════════════════════════════════════════════╗"
echo "║      Instalador do KindleReilly para Kindle       ║"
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

# 1. Instalar extensão KUAL
echo "[*] Instalando Extensão KUAL em $KINDLE_ROOT/extensions/kindlereilly..."
mkdir -p "$KINDLE_ROOT/extensions/kindlereilly/bin"
cp -r extensions/kindlereilly/* "$KINDLE_ROOT/extensions/kindlereilly/"
cp main.py oreilly_client.py epub_builder.py auth_manager.py kindle_integration.py config.json "$KINDLE_ROOT/extensions/kindlereilly/" 2>/dev/null || true

# 2. Instalar Plugin KOReader
echo "[*] Instalando Plugin do KOReader..."
if [ -d "$KINDLE_ROOT/koreader/plugins" ]; then
    KOREADER_PLUGINS="$KINDLE_ROOT/koreader/plugins"
elif [ -d "$KINDLE_ROOT/extensions/koreader/plugins" ]; then
    KOREADER_PLUGINS="$KINDLE_ROOT/extensions/koreader/plugins"
else
    mkdir -p "$KINDLE_ROOT/koreader/plugins"
    KOREADER_PLUGINS="$KINDLE_ROOT/koreader/plugins"
fi

cp -r plugins/kindlereilly.koplugin "$KOREADER_PLUGINS/"

# 3. Criar diretório de livros da O'Reilly
mkdir -p "$KINDLE_ROOT/documents/Oreilly"

echo ""
echo "🎉 Instalação concluída com sucesso!"
echo "------------------------------------------------------------"
echo "Como usar no Kindle:"
echo "1. Abra o KOReader no seu Kindle."
echo "2. No menu principal -> selecione '📚 O'\''Reilly Learning'."
echo "3. Escolha '🔍 Buscar e Baixar Livro' ou '🌐 Abrir Navegador'."
echo "4. O livro baixado abrirá automaticamente no KOReader!"
echo "------------------------------------------------------------"
