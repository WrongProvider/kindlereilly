# 📚 KindleReilly (O'Reilly Learning -> Kindle & KOReader)

Ferramenta para sincronizar e baixar livros da **O'Reilly Learning Platform** convertendo-os diretamente em **EPUBs de alta qualidade otimizados para telas E-Ink** e para o leitor **KOReader** no seu Kindle.

Gerenciado com **`uv`** para máxima velocidade e autenticação **100% automática**.

---

## ✨ Principais Recursos

- 🔑 **Autenticação 100% Automática:** Detecta e extrai automaticamente suas credenciais de login e token JWT de qualquer navegador instalado (**Firefox, Chrome, Brave, Arc, Edge, Safari, Zen Browser, LibreWolf**), sem necessidade de abrir DevTools ou copiar cookies.
- 📖 **E-Ink High-Contrast Typography:** Folha de estilos (CSS) otimizada especificamente para telas e-ink (blocos de código legíveis, caixas de dicas/notas, tabelas limpas e diagramas proporcionais).
- 🔍 **Busca Interativa:** Pesquise no acervo da O'Reilly direto pelo terminal e escolha o livro desejado.
- ⚡ **Download Concorrente:** Extração paralela de capítulos e imagens de alta resolução em segundos.
- 🖼️ **Imagens & Diagramas Offline:** Todas as ilustrações e esquemas técnicos são baixados e incorporados localmente no EPUB.
- 📑 **Sumário (TOC) Completo & Navegável:** Suporte hierárquico a partes, capítulos e seções no KOReader.
- 📲 **Auto-Sync USB:** Detecta automaticamente quando seu Kindle estiver conectado via USB e copia os livros direto para a pasta `documents/Oreilly/`.

---

## 🚀 Como Usar com `uv`

### 1. Instalação & Sincronização

```bash
# Sincronizar o ambiente e instalar dependências instantaneamente com uv
uv sync
```

### 2. Autenticação (Zero-Configuração)

Basta estar logado na sua conta O'Reilly em qualquer navegador no seu computador. O KindleReilly detecta e renova os tokens automaticamente.

Se quiser forçar a autenticação/verificação:
```bash
uv run main.py auth
```

---

### 3. Baixando Livros

#### Modo 1: Busca Interativa
```bash
uv run main.py
```
> Digite termos como `Python`, `Rust`, `System Design`, `Kubernetes` e selecione o número do livro.

#### Modo 2: Download Direto por URL ou ISBN
```bash
# Por ISBN / ID:
uv run main.py 9781492056348

# Por URL do navegador:
uv run main.py "https://learning.oreilly.com/library/view/fluent-python-2nd/9781492056348/"
```

---

## 📱 Lendo no Kindle com KOReader

1. Conecte o Kindle via USB (o script copiará automaticamente para `documents/Oreilly`).
2. Abra o **KOReader** no seu Kindle.
3. Navegue até a pasta **`documents/Oreilly/`**.
4. Abra o livro e aproveite!
