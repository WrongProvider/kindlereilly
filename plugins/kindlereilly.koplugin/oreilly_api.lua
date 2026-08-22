-- O'Reilly Learning API Client in pure Lua for KOReader
-- Connects to learning.oreilly.com for book search, TOC, metadata, chapters, and asset downloads.

local JSON = require("json")

local OreillyApi = {}
OreillyApi.__index = OreillyApi

local BASE_URL = "https://learning.oreilly.com"
local API_V2 = "https://learning.oreilly.com/api/v2"

-- Try requiring LuaSocket / LuaSec
local ok_https, https = pcall(require, "ssl.https")
local ok_http, http = pcall(require, "socket.http")
local ok_ltn12, ltn12 = pcall(require, "ltn12")

local function url_encode(str)
    if not str then return "" end
    str = tostring(str)
    str = str:gsub("\n", "\r\n")
    str = str:gsub("([^%w %-%_%.%~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
    str = str:gsub(" ", "+")
    return str
end

local function url_join(base, relative)
    if not relative or relative == "" then return base end
    if relative:match("^https?://") then return relative end
    if relative:sub(1, 1) == "/" then
        local domain = base:match("^(https?://[^/]+)")
        return (domain or BASE_URL) .. relative
    end
    local prefix = base:match("^(https?://.+/)")
    if prefix then
        return prefix .. relative
    end
    return base .. "/" .. relative
end

function OreillyApi:new(auth_manager)
    local o = {
        auth = auth_manager,
    }
    setmetatable(o, self)
    return o
end

function OreillyApi:get_headers()
    local headers = {
        ["User-Agent"] = "Mozilla/5.0 (X11; Linux armv7l) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
        ["Accept"] = "application/json, text/plain, */*",
        ["Accept-Language"] = "en-US,en;q=0.9,pt-BR;q=0.8,pt;q=0.7",
        ["Referer"] = BASE_URL .. "/",
        ["Origin"] = BASE_URL,
    }

    if self.auth then
        if self.auth.jwt_token and self.auth.jwt_token ~= "" then
            headers["Authorization"] = "Bearer " .. self.auth.jwt_token
        end
        local cookie_str = self.auth:get_cookie_header()
        if cookie_str and cookie_str ~= "" then
            headers["Cookie"] = cookie_str
        end
    end

    return headers
end

function OreillyApi:http_get(url)
    local headers = self:get_headers()
    
    -- Method A: LuaSec https / socket.http (KOReader native)
    if ok_https and ok_ltn12 then
        local resp_body = {}
        local is_https = url:match("^https://") ~= nil
        local driver = is_https and https or http
        
        local ok, code, resp_headers, status = pcall(function()
            return driver.request{
                url = url,
                method = "GET",
                headers = headers,
                sink = ltn12.sink.table(resp_body),
                protocol = "tlsv1_2",
            }
        end)

        if ok and code then
            local status_code = tonumber(code) or 0
            -- Handle redirect
            if (status_code == 301 or status_code == 302 or status_code == 307 or status_code == 308) and resp_headers and resp_headers.location then
                return self:http_get(resp_headers.location)
            end
            local body = table.concat(resp_body)
            return {
                status_code = status_code,
                headers = resp_headers or {},
                body = body,
            }
        end
    end

    -- Method B: Fallback to curl CLI on Kindle
    local header_args = {}
    for k, v in pairs(headers) do
        table.insert(header_args, string.format("-H '%s: %s'", k, (v:gsub("'", "\\'"))))
    end
    
    local curl_cmd = string.format("curl -s -L -k %s '%s' 2>/dev/null", table.concat(header_args, " "), (url:gsub("'", "\\'")))
    local handle = io.popen(curl_cmd)
    if handle then
        local body = handle:read("*a")
        handle:close()
        return {
            status_code = (body and #body > 0) and 200 or 0,
            headers = {},
            body = body or "",
        }
    end

    return { status_code = 0, body = "", headers = {} }
end

function OreillyApi:extract_book_id(input_str)
    if not input_str then return "" end
    input_str = input_str:gsub("^%s+", ""):gsub("%s+$", "")

    -- URN pattern: urn:orm:book:9781492056348
    local urn_id = input_str:match("urn:orm:book:([0-9A-Za-z_%-]+)")
    if urn_id then return urn_id end

    -- URL pattern: /view/book-slug/9781492056348/ or .../9781492056348/
    local isbn_match = input_str:match("/([0-9]{10,13}[A-Za-z0-9_%-]*)/?")
    if isbn_match then return isbn_match end

    -- Trailing slug in URL
    if input_str:find("/") then
        local slug = input_str:match("/([A-Za-z0-9_%-]+)/?$")
        if slug then return slug end
    end

    return input_str:gsub("^/+", ""):gsub("/+$", "")
end

function OreillyApi:search(query, limit, page)
    limit = limit or 10
    page = page or 1
    local url = string.format("%s/search/?query=%s&formats=book&limit=%d&page=%d", API_V2, url_encode(query), limit, page)
    local resp = self:http_get(url)

    if resp.status_code == 200 then
        return JSON.decode(resp.body)
    elseif resp.status_code == 401 or resp.status_code == 403 then
        return nil, "Falha de autenticação (HTTP " .. resp.status_code .. "). Verifique seu login no menu 'Configurar Autenticação'."
    else
        return nil, "Erro na busca (HTTP " .. resp.status_code .. ")"
    end
end

function OreillyApi:get_book_metadata(book_id)
    local clean_id = self:extract_book_id(book_id)
    local url = string.format("%s/epubs/urn:orm:book:%s/", API_V2, clean_id)
    local resp = self:http_get(url)

    if resp.status_code == 200 then
        return JSON.decode(resp.body)
    elseif resp.status_code == 404 then
        -- Try searching by ID
        local search_res = self:search(clean_id, 1)
        if search_res and search_res.results and search_res.results[1] then
            local found_id = search_res.results[1].archive_id or search_res.results[1].identifier
            if found_id and found_id ~= clean_id then
                return self:get_book_metadata(found_id)
            end
        end
        return nil, "Livro não encontrado na O'Reilly (HTTP 404)."
    else
        return nil, "Erro ao obter metadados (HTTP " .. resp.status_code .. ")"
    end
end

function OreillyApi:get_table_of_contents(book_id)
    local clean_id = self:extract_book_id(book_id)
    local url = string.format("%s/epubs/urn:orm:book:%s/table-of-contents/", API_V2, clean_id)
    local resp = self:http_get(url)

    if resp.status_code == 200 then
        return JSON.decode(resp.body)
    else
        return nil, "Erro ao obter sumário (HTTP " .. resp.status_code .. ")"
    end
end

function OreillyApi:get_chapter_info(chapter_api_url)
    local resp = self:http_get(chapter_api_url)
    if resp.status_code == 200 then
        return JSON.decode(resp.body)
    else
        return nil, "Erro ao obter dados do capítulo (HTTP " .. resp.status_code .. ")"
    end
end

function OreillyApi:get_chapter_html(content_url)
    local full_url = url_join(BASE_URL, content_url)
    local resp = self:http_get(full_url)
    if resp.status_code == 200 then
        return resp.body
    else
        return nil, "Erro ao carregar conteúdo do capítulo"
    end
end

function OreillyApi:get_asset(asset_url)
    local full_url = url_join(BASE_URL, asset_url)
    local resp = self:http_get(full_url)
    if resp.status_code == 200 then
        local ctype = (resp.headers and resp.headers["content-type"]) or "image/jpeg"
        return resp.body, ctype
    else
        return nil, "Erro ao baixar recurso"
    end
end

return OreillyApi
