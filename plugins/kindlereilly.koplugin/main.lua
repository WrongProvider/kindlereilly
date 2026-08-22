-- KindleReilly KOReader Plugin (Pure Lua Edition)
-- Native O'Reilly Learning client & EPUB downloader for Kindle / KOReader.
-- 100% Lua - Zero external Python or binary dependencies.

local WidgetContainer = require("ui/widget/container/widgetcontainer")
local InputDialog = require("ui/widget/inputdialog")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local logger = require("logger")
local _ = require("gettext")

local AuthManager = require("auth")
local OreillyApi = require("oreilly_api")
local Downloader = require("downloader")
local HttpAuthServer = require("http_auth_server")

local KindleReilly = WidgetContainer:extend{
    name = "kindlereilly",
    is_doc_only = false,
}

function KindleReilly:init()
    self.auth = AuthManager:new()
    self.api = OreillyApi:new(self.auth)
    self.downloader = Downloader:new(self.api)
    self.auth_server = HttpAuthServer:new(self.auth)
    self.ui.menu:registerToMainMenu(self)
end

function KindleReilly:addToMainMenu(menu_items)
    menu_items.kindlereilly = {
        text = _("📚 O'Reilly Learning"),
        sub_item_table = {
            {
                text = _("🔍 Buscar e Baixar Livro"),
                callback = function()
                    self:promptSearch()
                end,
            },
            {
                text = _("📖 Meus Livros Baixados"),
                callback = function()
                    self:showDownloadedBooks()
                end,
            },
            {
                text = _("📡 Autenticar via Celular / PC (Wi-Fi)"),
                callback = function()
                    self:startWifiAuth()
                end,
            },
            {
                text = _("🔑 Detectar Login do Navegador"),
                callback = function()
                    self:detectBrowserAuth()
                end,
            },
            {
                text = _("✏️ Inserir Token JWT Manualmente"),
                callback = function()
                    self:promptManualToken()
                end,
            },
            {
                text = _("ℹ️ Status da Conta"),
                callback = function()
                    self:showAuthStatus()
                end,
            },
        }
    }
end

function KindleReilly:startWifiAuth()
    local ok, res = self.auth_server:start(function()
        -- On success callback
    end)
    if not ok then
        UIManager:show(InfoMessage:new{
            text = _("Erro ao iniciar servidor Wi-Fi:\n" .. tostring(res)),
            timeout = 6,
        })
    end
end

function KindleReilly:detectBrowserAuth()
    UIManager:show(InfoMessage:new{
        text = _("Escaneando cookies e credenciais do navegador do Kindle..."),
        timeout = 2,
    })

    local ok, res = self.auth:extract_kindle_cookies()
    if ok then
        UIManager:show(InfoMessage:new{
            text = _("✓ Autenticação detectada com sucesso!\nSessão ativa salva nas configurações."),
            timeout = 4,
        })
    else
        UIManager:show(InfoMessage:new{
            text = _("⚠️ " .. tostring(res) .. "\n\nSe você logou no navegador do Kindle fora do KOReader, verifique se a sessão foi salva ou use '📡 Autenticar via Wi-Fi'."),
            timeout = 6,
        })
    end
end

function KindleReilly:promptManualToken()
    local input_dialog
    input_dialog = InputDialog:new{
        title = _("Inserir Token O'Reilly (orm-jwt)"),
        input_type = "text",
        description = _("Cole o token JWT (orm-jwt) da sua sessão:"),
        input = self.auth.jwt_token or "",
        buttons = {
            {
                {
                    text = _("Cancelar"),
                    id = "close",
                    callback = function()
                        UIManager:close(input_dialog)
                    end,
                },
                {
                    text = _("Salvar"),
                    is_enter_default = true,
                    callback = function()
                        local token = input_dialog:getInputValue()
                        UIManager:close(input_dialog)
                        if token and token ~= "" then
                            token = token:gsub("^%s+", ""):gsub("%s+$", "")
                            self.auth:save_config(token, self.auth.cookies)
                            UIManager:show(InfoMessage:new{
                                text = _("✓ Token salvo com sucesso!"),
                                timeout = 3,
                            })
                        end
                    end,
                },
            }
        }
    }
    UIManager:show(input_dialog)
end

function KindleReilly:showAuthStatus()
    local is_auth = self.auth:is_authenticated()
    local msg = ""
    if is_auth then
        local token_preview = self.auth.jwt_token
        if token_preview and #token_preview > 20 then
            token_preview = token_preview:sub(1, 10) .. "..." .. token_preview:sub(-6)
        end
        msg = string.format("✓ Conectado à O'Reilly Learning\n\nToken JWT: %s\nArquivo: %s", token_preview or "Ativo", self.auth.config_file or "N/A")
    else
        msg = "⚠️ Nenhuma sessão ativa.\n\nUse '📡 Autenticar via Wi-Fi' pelo seu celular/PC ou insira seu token para autenticar."
    end

    UIManager:show(InfoMessage:new{
        text = _(msg),
        timeout = 6,
    })
end

function KindleReilly:promptSearch()
    local input_dialog
    input_dialog = InputDialog:new{
        title = _("Buscar no Acervo da O'Reilly"),
        input_type = "text",
        description = _("Digite o título, assunto, ISBN ou URL do livro:"),
        buttons = {
            {
                {
                    text = _("Cancelar"),
                    id = "close",
                    callback = function()
                        UIManager:close(input_dialog)
                    end,
                },
                {
                    text = _("Buscar"),
                    is_enter_default = true,
                    callback = function()
                        local query = input_dialog:getInputValue()
                        UIManager:close(input_dialog)
                        if query and query ~= "" then
                            self:performSearch(query)
                        end
                    end,
                },
            }
        }
    }
    UIManager:show(input_dialog)
end

function KindleReilly:performSearch(query)
    -- Check if direct ISBN / URL
    if query:match("^https?://") or query:match("^urn:orm:book:") or (query:match("^%d+$") and #query >= 10) then
        self:startDownload(query)
        return
    end

    UIManager:show(InfoMessage:new{
        text = _("🔍 Buscando '" .. query .. "' na O'Reilly Learning..."),
        timeout = 2,
    })

    local data, err = self.api:search(query, 12)
    if not data or not data.results or #data.results == 0 then
        UIManager:show(InfoMessage:new{
            text = _(err or "Nenhum livro encontrado para esta busca."),
            timeout = 5,
        })
        return
    end

    local item_table = {}
    for _, item in ipairs(data.results) do
        local book_title = item.title or "Sem título"
        local authors = table.concat(item.authors or {}, ", ")
        if authors == "" then authors = "O'Reilly Media" end
        local book_id = item.archive_id or item.identifier or item.isbn

        local display_text = string.format("📖 %s\n   ✍️ %s", book_title, authors)
        table.insert(item_table, {
            text = display_text,
            callback = function()
                self:startDownload(book_id, book_title)
            end,
        })
    end

    local results_menu = Menu:new{
        title = _(string.format("Resultados (%d livros)", #data.results)),
        item_table = item_table,
        onMenuClose = function() end,
    }
    UIManager:show(results_menu)
end

function KindleReilly:startDownload(book_id, book_title)
    local progress_info = InfoMessage:new{
        text = _(string.format("Iniciando download...\n%s", book_title or book_id)),
        timeout = 0,
    }
    UIManager:show(progress_info)

    local function progress_callback(current, total, msg)
        UIManager:nextTick(function()
            if progress_info and progress_info.text_widget then
                progress_info:setText(string.format("📚 Baixando livro...\n%s\n[%d%%] %s", book_title or "", current, msg))
            end
        end)
    end

    UIManager:nextTick(function()
        local epub_path, err = self.downloader:download(book_id, progress_callback)
        UIManager:close(progress_info)

        if epub_path then
            UIManager:show(InfoMessage:new{
                text = _("✓ Livro baixado e empacotado com sucesso!\nAbrindo no KOReader..."),
                timeout = 2,
            })
            UIManager:nextTick(function()
                self.ui:loadDocument(epub_path)
            end)
        else
            UIManager:show(InfoMessage:new{
                text = _("⚠️ Falha ao baixar livro:\n" .. tostring(err)),
                timeout = 8,
            })
        end
    end)
end

function KindleReilly:showDownloadedBooks()
    local handle = io.popen("ls -t /mnt/us/documents/Oreilly/*.epub 2>/dev/null")
    if not handle then return end
    local output = handle:read("*a")
    handle:close()

    local files = {}
    if output and output ~= "" then
        for line in output:gmatch("[^\r\n]+") do
            local filename = line:match("([^/]+)%.epub$")
            if filename then
                table.insert(files, {
                    path = line,
                    name = filename,
                })
            end
        end
    end

    if #files == 0 then
        UIManager:show(InfoMessage:new{
            text = _("Nenhum livro da O'Reilly baixado ainda.\nUse 'Buscar e Baixar Livro' para iniciar."),
            timeout = 5,
        })
        return
    end

    local item_table = {}
    for _, file in ipairs(files) do
        table.insert(item_table, {
            text = "📖 " .. file.name,
            callback = function()
                self.ui:loadDocument(file.path)
            end,
        })
    end

    local books_menu = Menu:new{
        title = _(string.format("Meus Livros O'Reilly (%d)", #files)),
        item_table = item_table,
    }
    UIManager:show(books_menu)
end

return KindleReilly
