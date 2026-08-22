-- Authentication & Session Manager for KOReader KindleReilly
-- Handles SSO browser login, JWT token persistence, and cookie extraction.

local JSON = require("json")

local AuthManager = {}
AuthManager.__index = AuthManager

local CONFIG_PATHS = {
    "/mnt/us/koreader/settings/kindlereilly.json",
    "/mnt/us/documents/Oreilly/config.json",
    "/mnt/us/extensions/kindlereilly/config.json",
    "config.json",
}

local KINDLE_COOKIE_DBS = {
    "/var/local/mesquite/browser/cookies.db",
    "/var/local/mesquite/browser/cookies.sqlite",
    "/var/local/mesquite/cookies.db",
    "/var/local/browser/cookies.sqlite",
    "/var/local/browser/cookies.db",
}

function AuthManager:new()
    local o = {
        config_file = CONFIG_PATHS[1],
        jwt_token = "",
        cookies = {},
    }
    setmetatable(o, self)
    o:load_config()
    return o
end

function AuthManager:load_config()
    for _, path in ipairs(CONFIG_PATHS) do
        local f = io.open(path, "r")
        if f then
            local content = f:read("*a")
            f:close()
            local data = JSON.decode(content)
            if data and data.auth then
                self.jwt_token = data.auth.jwt_token or ""
                self.cookies = data.auth.cookies or {}
                self.config_file = path
                return data
            end
        end
    end
    return nil
end

function AuthManager:save_config(jwt_token, cookies)
    self.jwt_token = jwt_token or self.jwt_token
    self.cookies = cookies or self.cookies

    local cfg = {
        auth = {
            jwt_token = self.jwt_token,
            cookies = self.cookies,
        },
        output_dir = "/mnt/us/documents/Oreilly",
    }

    -- Ensure settings directory exists
    os.execute("mkdir -p /mnt/us/koreader/settings /mnt/us/documents/Oreilly 2>/dev/null")

    local f = io.open(self.config_file, "w")
    if not f then
        f = io.open(CONFIG_PATHS[2], "w")
        if f then self.config_file = CONFIG_PATHS[2] end
    end

    if f then
        f:write(JSON.encode(cfg, true))
        f:close()
        return true
    end
    return false
end

function AuthManager:open_browser_sso()
    -- Launch native WebKit/Mesquite browser on Kindle via LIPC
    local cmd = "lipc-set-prop -s com.lab126.appmgrd start 'app://com.lab126.browser?url=https://learning.oreilly.com' &"
    os.execute(cmd)
end

function AuthManager:extract_kindle_cookies()
    local found = {}

    -- Try sqlite3 CLI tool first
    for _, db in ipairs(KINDLE_COOKIE_DBS) do
        local check = io.open(db, "r")
        if check then
            check:close()
            local sql_cmd = string.format("sqlite3 '%s' \"SELECT name, value FROM cookies WHERE (host LIKE '%%oreilly.com%%' OR domain LIKE '%%oreilly.com%%') AND name IN ('orm-jwt', 'sessionid', 'groot_sessionid', 'orm-rt');\" 2>/dev/null", db)
            local handle = io.popen(sql_cmd)
            if handle then
                local res = handle:read("*a")
                handle:close()
                if res and res ~= "" then
                    for line in res:gmatch("[^\r\n]+") do
                        local name, val = line:match("([^|]+)|(.+)")
                        if name and val then
                            found[name] = val
                            if name == "orm-jwt" and val ~= "" then
                                self.jwt_token = val
                            end
                        end
                    end
                end
            end

            -- If sqlite3 CLI failed, try fast binary pattern scan
            if not found["orm-jwt"] then
                local f = io.open(db, "rb")
                if f then
                    local data = f:read("*a")
                    f:close()
                    -- Look for JWT pattern: eyJ...
                    local jwt_match = data:match("(eyJ[A-Za-z0-9%-_]+%.eyJ[A-Za-z0-9%-_]+%.[A-Za-z0-9%-_]+)")
                    if jwt_match and #jwt_match > 50 then
                        found["orm-jwt"] = jwt_match
                        self.jwt_token = jwt_match
                    end
                end
            end
        end
    end

    if found["orm-jwt"] or next(found) ~= nil then
        for k, v in pairs(found) do
            self.cookies[k] = v
        end
        self:save_config(self.jwt_token, self.cookies)
        return true, found
    end

    return false, "Nenhum cookie da O'Reilly encontrado nos navegadores do Kindle."
end

function AuthManager:get_cookie_header()
    local parts = {}
    if self.jwt_token and self.jwt_token ~= "" then
        table.insert(parts, "orm-jwt=" .. self.jwt_token)
    end
    for k, v in pairs(self.cookies) do
        if v and v ~= "" and k ~= "orm-jwt" then
            table.insert(parts, k .. "=" .. v)
        end
    end
    return table.concat(parts, "; ")
end

function AuthManager:is_authenticated()
    return (self.jwt_token ~= nil and self.jwt_token ~= "") or (next(self.cookies) ~= nil)
end

return AuthManager
