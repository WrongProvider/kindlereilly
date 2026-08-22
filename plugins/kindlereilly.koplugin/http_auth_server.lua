-- Local Wi-Fi Auth Companion Server for KOReader KindleReilly
-- Allows user to authenticate from their phone or PC browser on the same Wi-Fi network.

local socket = require("socket")
local UIManager = require("ui/uimanager")
local InfoMessage = require("ui/widget/infomessage")
local _ = require("gettext")

local HttpAuthServer = {}
HttpAuthServer.__index = HttpAuthServer

local HTML_PAGE = [[<!DOCTYPE html>
<html lang="pt-BR">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>KindleReilly - Autenticação O'Reilly</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; background: #f0f2f5; margin: 0; padding: 20px; color: #1c1e21; }
        .card { max-width: 500px; margin: 30px auto; background: white; border-radius: 12px; padding: 24px; box-shadow: 0 4px 12px rgba(0,0,0,0.1); }
        h1 { font-size: 22px; color: #d32f2f; margin-top: 0; display: flex; align-items: center; gap: 8px; }
        p { font-size: 14px; line-height: 1.5; color: #606770; }
        label { font-weight: 600; font-size: 13px; display: block; margin-top: 16px; margin-bottom: 6px; }
        textarea, input[type="text"] { width: 100%; box-sizing: border-box; padding: 10px; border: 1px solid #ccd0d5; border-radius: 6px; font-family: monospace; font-size: 13px; }
        button { width: 100%; margin-top: 20px; background: #d32f2f; color: white; border: none; padding: 12px; border-radius: 6px; font-weight: bold; font-size: 15px; cursor: pointer; }
        button:hover { background: #b71c1c; }
        .tip { background: #e3f2fd; border-left: 4px solid #1976d2; padding: 10px 14px; margin: 15px 0; border-radius: 4px; font-size: 13px; color: #0d47a1; }
        code { background: #eee; padding: 2px 4px; border-radius: 3px; font-size: 12px; }
    </style>
</head>
<body>
    <div class="card">
        <h1>📚 KindleReilly</h1>
        <p>Envie sua sessão da <b>O'Reilly Learning</b> diretamente para o seu Kindle sem precisar de cabos.</p>
        
        <div class="tip">
            💡 <b>Como pegar seu Token:</b><br>
            No seu computador, logado na <a href="https://learning.oreilly.com" target="_blank">learning.oreilly.com</a>, abra o <b>F12 (DevTools)</b> &gt; <b>Application/Armazenamento</b> &gt; <b>Cookies</b> &gt; copie o valor de <code>orm-jwt</code>.
        </div>

        <form method="POST" action="/save">
            <label for="token">Token JWT (orm-jwt):</label>
            <textarea id="token" name="token" rows="4" placeholder="Cole o token (começa com eyJ...)" required></textarea>

            <button type="submit">📲 Salvar no Kindle</button>
        </form>
    </div>
</body>
</html>]]

local HTML_SUCCESS = [[<!DOCTYPE html>
<html lang="pt-BR">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Sucesso - KindleReilly</title>
    <style>
        body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; background: #f0f2f5; display: flex; align-items: center; justify-content: center; height: 100vh; margin: 0; }
        .card { max-width: 450px; background: white; border-radius: 12px; padding: 30px; text-align: center; box-shadow: 0 4px 12px rgba(0,0,0,0.1); }
        h1 { color: #2e7d32; font-size: 24px; }
        p { color: #555; font-size: 15px; }
    </style>
</head>
<body>
    <div class="card">
        <h1>✓ Token Salvo no Kindle!</h1>
        <p>A autenticação foi recebida com sucesso pelo seu Kindle.</p>
        <p>Você já pode fechar esta página e voltar ao KOReader para baixar seus livros!</p>
    </div>
</body>
</html>]]

local function get_local_ip()
    -- Try ifconfig or ip route
    local handle = io.popen("ip route get 1.1.1.1 2>/dev/null | awk '{print $7}' | head -n 1")
    if handle then
        local ip = handle:read("*line")
        handle:close()
        if ip and ip:match("^%d+%.%d+%.%d+%.%d+$") then
            return ip
        end
    end

    local handle2 = io.popen("ifconfig wlan0 2>/dev/null | grep 'inet ' | awk '{print $2}' | sed 's/addr://'")
    if handle2 then
        local ip = handle2:read("*line")
        handle2:close()
        if ip and ip:match("^%d+%.%d+%.%d+%.%d+$") then
            return ip
        end
    end

    return "IP-DO-KINDLE"
end

local function url_decode(str)
    if not str then return "" end
    str = str:gsub("+", " ")
    str = str:gsub("%%(%x%x)", function(h)
        return string.char(tonumber(h, 16))
    end)
    return str
end

function HttpAuthServer:new(auth_manager)
    local o = {
        auth = auth_manager,
        running = false,
        server = nil,
    }
    setmetatable(o, self)
    return o
end

function HttpAuthServer:start(on_success_callback)
    local port = 8080
    local server, err = socket.bind("*", port)
    if not server then
        return false, "Não foi possível abrir a porta 8080: " .. tostring(err)
    end

    server:settimeout(0.1)
    self.server = server
    self.running = true

    local ip = get_local_ip()
    local url = string.format("http://%s:%d", ip, port)

    local info_dialog = InfoMessage:new{
        text = _(string.format("📡 Servidor de Autenticação Ativo!\n\nNo seu celular ou PC (conectado ao mesmo Wi-Fi), abra:\n\n👉 %s\n\nCole o seu token na página e envie.", url)),
        timeout = 0,
    }
    UIManager:show(info_dialog)

    local function poll()
        if not self.running then return end

        local client = server:accept()
        if client then
            client:settimeout(2.0)
            local line, r_err = client:receive()
            if line then
                local method, path = line:match("^(%u+)%s+(%S+)")
                
                -- Read headers
                local content_length = 0
                while true do
                    local hline = client:receive()
                    if not hline or hline == "" or hline == "\r" then break end
                    local cl = hline:match("^[Cc]ontent%-[Ll]ength:%s*(%d+)")
                    if cl then content_length = tonumber(cl) end
                end

                if method == "POST" and path == "/save" then
                    local body = ""
                    if content_length > 0 then
                        body = client:receive(content_length) or ""
                    end
                    
                    local token = body:match("token=([^&]+)")
                    if token then
                        token = url_decode(token):gsub("^%s+", ""):gsub("%s+$", "")
                        self.auth:save_config(token, {})
                    end

                    local resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: " .. #HTML_SUCCESS .. "\r\nConnection: close\r\n\r\n" .. HTML_SUCCESS
                    client:send(resp)
                    client:close()

                    self.running = false
                    self.server:close()
                    UIManager:close(info_dialog)

                    UIManager:show(InfoMessage:new{
                        text = _("✓ Token recebido e salvo com sucesso!\nSua conta O'Reilly está configurada."),
                        timeout = 4,
                    })

                    if on_success_callback then
                        on_success_callback()
                    end
                    return
                else
                    -- Serve GET /
                    local resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: " .. #HTML_PAGE .. "\r\nConnection: close\r\n\r\n" .. HTML_PAGE
                    client:send(resp)
                    client:close()
                end
            else
                client:close()
            end
        end

        if self.running then
            UIManager:scheduleIn(0.5, poll)
        end
    end

    UIManager:scheduleIn(0.2, poll)
    return true, url
end

function HttpAuthServer:stop()
    self.running = false
    if self.server then
        pcall(function() self.server:close() end)
        self.server = nil
    end
end

return HttpAuthServer
