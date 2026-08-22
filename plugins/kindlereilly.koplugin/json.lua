-- Safe JSON parser and encoder for KOReader (LuaJIT)
local JSON = {}

-- Try native fast modules first
local ok_rapid, rapidjson = pcall(require, "rapidjson")
local ok_json, koreader_json = pcall(require, "json")
local ok_dk, dkjson = pcall(require, "dkjson")

-- Pure Lua JSON Fallback (Decoder + Encoder)
local function pure_lua_decode(str)
    if not str or str == "" then return nil end
    
    local pos = 1
    local len = #str

    local function skip_whitespace()
        while pos <= len do
            local c = str:sub(pos, pos)
            if c == " " or c == "\t" or c == "\n" or c == "\r" then
                pos = pos + 1
            else
                break
            end
        end
    end

    local parse_value

    local function parse_string()
        pos = pos + 1 -- skip opening quote
        local start_pos = pos
        local chunks = {}
        while pos <= len do
            local c = str:sub(pos, pos)
            if c == '"' then
                table.insert(chunks, str:sub(start_pos, pos - 1))
                pos = pos + 1
                return table.concat(chunks)
            elseif c == '\\' then
                table.insert(chunks, str:sub(start_pos, pos - 1))
                pos = pos + 1
                local esc = str:sub(pos, pos)
                if esc == '"' or esc == '\\' or esc == '/' then
                    table.insert(chunks, esc)
                elseif esc == 'b' then table.insert(chunks, '\b')
                elseif esc == 'f' then table.insert(chunks, '\f')
                elseif esc == 'n' then table.insert(chunks, '\n')
                elseif esc == 'r' then table.insert(chunks, '\r')
                elseif esc == 't' then table.insert(chunks, '\t')
                elseif esc == 'u' then
                    local hex = str:sub(pos + 1, pos + 4)
                    local code = tonumber(hex, 16) or 63
                    if code < 128 then
                        table.insert(chunks, string.char(code))
                    else
                        table.insert(chunks, string.char(
                            192 + math.floor(code / 64),
                            128 + (code % 64)
                        ))
                    end
                    pos = pos + 4
                end
                pos = pos + 1
                start_pos = pos
            else
                pos = pos + 1
            end
        end
        return table.concat(chunks)
    end

    local function parse_number()
        local start_pos = pos
        while pos <= len do
            local c = str:sub(pos, pos)
            if c:match("[0-9eE%+%-%.]") then
                pos = pos + 1
            else
                break
            end
        end
        local num_str = str:sub(start_pos, pos - 1)
        return tonumber(num_str)
    end

    local function parse_array()
        pos = pos + 1 -- skip [
        local arr = {}
        skip_whitespace()
        if str:sub(pos, pos) == ']' then
            pos = pos + 1
            return arr
        end
        while pos <= len do
            skip_whitespace()
            local val = parse_value()
            table.insert(arr, val)
            skip_whitespace()
            local c = str:sub(pos, pos)
            if c == ']' then
                pos = pos + 1
                return arr
            elseif c == ',' then
                pos = pos + 1
            end
        end
        return arr
    end

    local function parse_object()
        pos = pos + 1 -- skip {
        local obj = {}
        skip_whitespace()
        if str:sub(pos, pos) == '}' then
            pos = pos + 1
            return obj
        end
        while pos <= len do
            skip_whitespace()
            if str:sub(pos, pos) ~= '"' then break end
            local key = parse_string()
            skip_whitespace()
            if str:sub(pos, pos) == ':' then
                pos = pos + 1
            end
            skip_whitespace()
            local val = parse_value()
            obj[key] = val
            skip_whitespace()
            local c = str:sub(pos, pos)
            if c == '}' then
                pos = pos + 1
                return obj
            elseif c == ',' then
                pos = pos + 1
            end
        end
        return obj
    end

    parse_value = function()
        skip_whitespace()
        if pos > len then return nil end
        local c = str:sub(pos, pos)
        if c == '"' then
            return parse_string()
        elseif c == '{' then
            return parse_object()
        elseif c == '[' then
            return parse_array()
        elseif c == 't' and str:sub(pos, pos + 3) == "true" then
            pos = pos + 4
            return true
        elseif c == 'f' and str:sub(pos, pos + 4) == "false" then
            pos = pos + 5
            return false
        elseif c == 'n' and str:sub(pos, pos + 3) == "null" then
            pos = pos + 4
            return nil
        else
            return parse_number()
        end
    end

    return parse_value()
end

local function pure_lua_encode(val)
    local t = type(val)
    if t == "nil" then
        return "null"
    elseif t == "boolean" then
        return val and "true" or "false"
    elseif t == "number" then
        return tostring(val)
    elseif t == "string" then
        local s = val:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r'):gsub('\t', '\\t')
        return '"' .. s .. '"'
    elseif t == "table" then
        local is_array = true
        local max_idx = 0
        local count = 0
        for k, v in pairs(val) do
            count = count + 1
            if type(k) ~= "number" or k <= 0 or math.floor(k) ~= k then
                is_array = false
                break
            end
            if k > max_idx then max_idx = k end
        end
        if is_array and max_idx == count then
            local parts = {}
            for i = 1, max_idx do
                table.insert(parts, pure_lua_encode(val[i]))
            end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {}
            for k, v in pairs(val) do
                table.insert(parts, '"' .. tostring(k) .. '":' .. pure_lua_encode(v))
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

function JSON.decode(str)
    if not str or str == "" then return nil end
    if ok_rapid and rapidjson and rapidjson.decode then
        local ok, res = pcall(rapidjson.decode, str)
        if ok and res ~= nil then return res end
    end
    if ok_json and koreader_json and koreader_json.decode then
        local ok, res = pcall(koreader_json.decode, str)
        if ok and res ~= nil then return res end
    end
    if ok_dk and dkjson and dkjson.decode then
        local ok, res = pcall(dkjson.decode, str)
        if ok and res ~= nil then return res end
    end
    return pure_lua_decode(str)
end

function JSON.encode(val, pretty)
    if ok_rapid and rapidjson and rapidjson.encode then
        local ok, res = pcall(rapidjson.encode, val, { pretty = pretty or false })
        if ok and res ~= nil then return res end
    end
    if ok_json and koreader_json and koreader_json.encode then
        local ok, res = pcall(koreader_json.encode, val)
        if ok and res ~= nil then return res end
    end
    if ok_dk and dkjson and dkjson.encode then
        local ok, res = pcall(dkjson.encode, val, { indent = pretty })
        if ok and res ~= nil then return res end
    end
    return pure_lua_encode(val)
end

return JSON
