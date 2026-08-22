# 📚 KindleReilly (O'Reilly Learning no Kindle & KOReader)

Plugin nativo em **100% Lua** para buscar, baixar e ler livros da **O'Reilly Learning** diretamente no **KOReader** (Kindle, Kobo, Android, etc.).

> **Zero dependências externas:** Não requer Python, não requer KUAL e não requer compilação de binários no Kindle. Roda diretamente no motor LuaJIT do KOReader.

---

## 🔄 Fluxo de Funcionamento no Kindle

```mermaid
sequenceDiagram
    autonumber
    actor User as Usuário no Kindle
    participant KOReader as KOReader (Plugin Lua)
    participant Browser as Navegador Nativo Kindle
    participant API as O'Reilly API (HTTPS)
    participant Reader as KOReader E-Reader

    User->>KOReader: Menu -> 📚 O'Reilly Learning
    alt Não autenticado
        KOReader->>Browser: Abre https://learning.oreilly.com (LIPC)
        User->>Browser: Faz login institucional (SSO)
        User->>KOReader: Retorna ao KOReader -> 🔑 Detectar Login
        KOReader->>KOReader: Lê cookies/token do navegador
    end
    User->>KOReader: Digita nome do livro ou assunto
    KOReader->>API: Busca acervo (HTTPS / LuaSec)
    User->>KOReader: Seleciona o livro desejado
    KOReader->>API: Baixa capítulos (XHTML) e imagens
    KOReader->>KOReader: Empacota EPUB nativo com CSS otimizado para E-Ink
    KOReader->>Reader: Abre o livro instantaneamente!
```

---

## 📲 Como Instalar no seu Kindle (1 Comando)

1. Conecte o seu Kindle ao computador via cabo USB.
2. Na pasta do projeto no seu computador, execute:
```bash
./deploy_to_kindle.sh
```

O script copiará o plugin nativo para:
* **`koreader/plugins/kindlereilly.koplugin`**
* Diretório de leitura: **`documents/Oreilly/`**

---

## 📖 Como Usar no KOReader

1. Abra o **KOReader** no seu Kindle.
2. Abra o menu superior -> clique em **`📚 O'Reilly Learning`**.
3. Escolha uma das opções:
   - **`🔍 Buscar e Baixar Livro`**: Digite qualquer termo de busca, ISBN ou URL no teclado virtual. Selecione o livro na lista e o download iniciará automaticamente, abrindo o livro assim que concluído.
   - **`📖 Meus Livros Baixados`**: Lista todos os livros já salvos em `/mnt/us/documents/Oreilly/` para abrir com um toque.
   - **`🌐 Abrir Navegador para Login (SSO)`**: Abre o navegador nativo para autenticar sua conta universitária/corporativa.
   - **`🔑 Detectar Login do Navegador`**: Importa a sessão e cookies diretamente do navegador do Kindle.
   - **`✏️ Inserir Token JWT Manualmente`**: Permite colar ou digitar o token `orm-jwt` manualmente.
   - **`ℹ️ Status da Conta`**: Exibe o status da sessão e arquivo de configurações.

---

## 💻 Uso Alternativo pelo Computador (Python CLI)

Caso queira usar pelo terminal do seu computador (Mac/Linux/Windows):
```bash
# Busca interativa no terminal
uv run main.py

# Download direto por URL ou ISBN
uv run main.py 9781492056348
```
