local WidgetContainer = require("ui/widget/container/widgetcontainer")
local InputDialog = require("ui/widget/inputdialog")
local InfoMessage = require("ui/widget/infomessage")
local UIManager = require("ui/uimanager")
local Dispatcher = require("dispatcher")
local logger = require("logger")
local _ = require("gettext")

local KindleReilly = WidgetContainer:extend{
    name = "kindlereilly",
    is_doc_only = false,
}

local SCRIPT_PATH = "/mnt/us/extensions/kindlereilly/main.py"
local PYTHON_EXEC = "python3"

function KindleReilly:init()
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
                text = _("🌐 Abrir Navegador para Login (SSO)"),
                callback = function()
                    self:openBrowserLogin()
                end,
            },
            {
                text = _("🔑 Verificar Autenticação"),
                callback = function()
                    self:checkAuth()
                end,
            },
        }
    }
end

function KindleReilly:openBrowserLogin()
    os.execute("lipc-set-prop -s com.lab126.appmgrd start 'app://com.lab126.browser?url=https://learning.oreilly.com' &")
    UIManager:show(InfoMessage:new{
        text = _("Abrindo navegador do Kindle...\nFaça login na O'Reilly (com seu SSO) e depois volte ao KOReader."),
        timeout = 5,
    })
end

function KindleReilly:checkAuth()
    UIManager:show(InfoMessage:new{
        text = _("Verificando sessão e tokens da O'Reilly..."),
        timeout = 3,
    })
    
    local handle = io.popen("cd /mnt/us/extensions/kindlereilly && " .. PYTHON_EXEC .. " main.py auth 2>&1")
    local result = handle:read("*a")
    handle:close()

    UIManager:show(InfoMessage:new{
        text = result or _("Concluído."),
        timeout = 6,
    })
end

function KindleReilly:promptSearch()
    local input_dialog
    input_dialog = InputDialog:new{
        title = _("Buscar no Acervo da O'Reilly"),
        input_type = "text",
        description = _("Digite o termo de busca (ou URL / ISBN):"),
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
                    text = _("Baixar"),
                    is_enter_default = true,
                    callback = function()
                        local query = input_dialog:getInputValue()
                        UIManager:close(input_dialog)
                        if query and query ~= "" then
                            self:downloadBook(query)
                        end
                    end,
                },
            }
        }
    }
    UIManager:show(input_dialog)
end

function KindleReilly:downloadBook(target)
    UIManager:show(InfoMessage:new{
        text = _("Iniciando download do livro da O'Reilly...\nIsso pode levar alguns segundos."),
        timeout = 4,
    })

    local safe_target = target:gsub('"', '\\"')
    local cmd = "cd /mnt/us/extensions/kindlereilly && " .. PYTHON_EXEC .. " main.py \"" .. safe_target .. "\" 2>&1"
    
    local handle = io.popen(cmd)
    local output = handle:read("*a")
    handle:close()

    -- Search for generated EPUB in /mnt/us/documents/Oreilly/
    local check_cmd = "ls -t /mnt/us/documents/Oreilly/*.epub 2>/dev/null | head -n 1"
    local f_handle = io.popen(check_cmd)
    local latest_epub = f_handle:read("*line")
    f_handle:close()

    if latest_epub and latest_epub ~= "" then
        UIManager:show(InfoMessage:new{
            text = _("✓ Download concluído com sucesso!\nAbrindo no KOReader..."),
            timeout = 2,
        })
        UIManager:nextTick(function()
            self.ui:loadDocument(latest_epub)
        end)
    else
        UIManager:show(InfoMessage:new{
            text = _("Resultado do download:\n") .. (output:sub(1, 400)),
            timeout = 8,
        })
    end
end

return KindleReilly
