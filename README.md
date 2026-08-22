# 📚 KindleReilly (O'Reilly Learning no Kindle & KOReader)

Aplicativo e plugin para ler e baixar livros da **O'Reilly Learning** diretamente no seu **Kindle com Jailbreak**.

---

## 🔄 Fluxo de Funcionamento no Kindle

```mermaid
sequenceDiagram
    autonumber
    actor User as Usuário no Kindle
    participant App as KOReader / KUAL App
    participant Browser as Navegador Nativo Kindle
    participant API as O'Reilly Learning API
    participant Reader as KOReader E-Reader

    User->>App: Abre o app / Menu KOReader
    App->>App: Verifica autenticação ativa
    alt Não autenticado
        App->>Browser: Abre https://learning.oreilly.com (via LIPC)
        User->>Browser: Faz login institucional (SSO)
        User->>App: Retorna ao KOReader / App
        App->>App: Extrai cookies e tokens do navegador do Kindle
    end
    User->>App: Digita nome do livro ou assunto no teclado
    App->>API: Busca acervo e baixa capítulos + imagens
    App->>App: Empacota EPUB limpo em /mnt/us/documents/Oreilly/
    App->>Reader: Abre o livro instantaneamente no KOReader!
```

---

## 📲 Como Instalar no seu Kindle (1 Comando)

1. Conecte o seu Kindle ao computador via cabo USB.
2. Na pasta do projeto no seu Mac/PC, execute:
```bash
./deploy_to_kindle.sh
```

O script copiará automaticamente:
* O plugin nativo para **`koreader/plugins/kindlereilly.koplugin`**
* A extensão de inicialização para **`extensions/kindlereilly/`**
* O diretório de leitura **`documents/Oreilly/`**

---

## 📖 Como Usar no Kindle

### Opção A: Diretamente de dentro do KOReader (Recomendada)
1. Abra o **KOReader** no seu Kindle.
2. Abra o menu superior -> clique em **`📚 O'Reilly Learning`**.
3. Escolha uma das opções:
   - **`🔍 Buscar e Baixar Livro`**: Digite qualquer termo de busca no teclado na tela. Ao selecionar, o download ocorre em segundos e o livro abre imediatamente na sua tela.
   - **`🌐 Abrir Navegador para Login (SSO)`**: Abre o navegador nativo para autenticar sua conta universitária caso a sessão expire.
   - **`🔑 Verificar Autenticação`**: Exibe o status da sua conta.

---

### Opção B: Pelo KUAL Launcher
1. Abra o **KUAL** na tela inicial do Kindle.
2. Selecione **`📚 KindleReilly (O'Reilly)`** -> **`🔍 Buscar & Baixar Livro`**.
3. O download iniciará e o KOReader abrirá com o livro selecionado.

---

## 💻 Uso Alternativo pelo Computador

Você também pode continuar usando pelo seu Mac/PC com `uv`:
```bash
# Busca interativa
uv run main.py

# Download direto por URL ou ISBN
uv run main.py 9781492056348
```
