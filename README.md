# 📚 KindleReilly (O'Reilly Learning -> Kindle & KOReader)

Ferramenta para sincronizar e baixar livros da **O'Reilly Learning Platform** convertendo-os diretamente em **EPUBs de alta qualidade otimizados para telas E-Ink** e para o leitor **KOReader** no seu Kindle.

Gerenciado com **`uv`** para máxima performance e reprodutibilidade.

---

## ✨ Principais Recursos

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

### 2. Configurar a Autenticação (`config.json`)

Seu `config.json` já vem pré-configurado com seu token JWT da O'Reilly. Se precisar atualizar o token no futuro:
1. Acesse [learning.oreilly.com](https://learning.oreilly.com) no navegador.
2. Abra o DevTools (`F12` ou `Cmd+Option+I` no Mac) -> **Application / Storage** -> **Cookies**.
3. Copie o valor do cookie `orm-jwt` (ou `sessionid`) e cole no `config.json`.

---

### 3. Execução

#### Modo 1: Busca Interativa
```bash
uv run main.py
```
Digite termos como `Python`, `Rust`, `System Design`, `Kubernetes` e selecione o número do livro.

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
