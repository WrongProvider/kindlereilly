-- Pure Lua ZIP and EPUB Container Writer for KOReader
-- 100% Native - No C dependencies or external zip binaries required.

local ZipWriter = {}
ZipWriter.__index = ZipWriter

local function u16(val)
    val = math.floor(val or 0)
    local b1 = val % 256
    local b2 = math.floor(val / 256) % 256
    return string.char(b1, b2)
end

local function u32(val)
    val = math.floor(val or 0)
    local b1 = val % 256
    local v2 = math.floor(val / 256)
    local b2 = v2 % 256
    local v3 = math.floor(v2 / 256)
    local b3 = v3 % 256
    local v4 = math.floor(v3 / 256)
    local b4 = v4 % 256
    return string.char(b1, b2, b3, b4)
end

-- Precompute CRC-32 table
local crc_table = {}
do
    for i = 0, 255 do
        local c = i
        for _ = 1, 8 do
            if (c % 2) ~= 0 then
                -- c & 1
                c = math.floor(c / 2)
                -- XOR with 0xEDB88320
                -- Manual XOR with polynomial
                local poly = 0xEDB88320
                local res = 0
                local bit_val = 1
                for _ = 1, 32 do
                    local bit_c = c % 2
                    local bit_p = poly % 2
                    if (bit_c ~= bit_p) then
                        res = res + bit_val
                    end
                    c = math.floor(c / 2)
                    poly = math.floor(poly / 2)
                    bit_val = bit_val * 2
                end
                c = res
            else
                c = math.floor(c / 2)
            end
        end
        crc_table[i] = c
    end
end

-- Fast CRC32 function
local function calc_crc32(str)
    local crc = 0xFFFFFFFF
    for i = 1, #str do
        local b = string.byte(str, i)
        local idx = (crc + b) % 256
        local entry = crc_table[idx]
        
        -- (crc / 256) XOR entry
        local c_div = math.floor(crc / 256)
        local res = 0
        local bit_val = 1
        for _ = 1, 32 do
            local bit_c = c_div % 2
            local bit_e = entry % 2
            if (bit_c ~= bit_e) then
                res = res + bit_val
            end
            c_div = math.floor(c_div / 2)
            entry = math.floor(entry / 2)
            bit_val = bit_val * 2
        end
        crc = res
    end
    
    -- Invert crc (XOR 0xFFFFFFFF)
    local final_crc = 0
    local bit_val = 1
    for _ = 1, 32 do
        local bit_c = crc % 2
        if bit_c == 0 then
            final_crc = final_crc + bit_val
        end
        crc = math.floor(crc / 2)
        bit_val = bit_val * 2
    end
    return final_crc
end

-- Try using LuaJIT bit library if available for ultra-fast CRC
local ok_bit, bit = pcall(require, "bit")
if ok_bit and bit then
    local band, rshift, bxor = bit.band, bit.rshift, bit.bxor
    local jit_crc_table = {}
    for i = 0, 255 do
        local c = i
        for _ = 1, 8 do
            if band(c, 1) ~= 0 then
                c = bxor(0xEDB88320, rshift(c, 1))
            else
                c = rshift(c, 1)
            end
        end
        jit_crc_table[i] = c
    end

    calc_crc32 = function(str)
        local crc = 0xFFFFFFFF
        for i = 1, #str do
            local b = string.byte(str, i)
            local idx = band(bxor(crc, b), 0xFF)
            crc = bxor(rshift(crc, 8), jit_crc_table[idx])
        end
        local result = bxor(crc, 0xFFFFFFFF)
        if result < 0 then
            result = result + 4294967296
        end
        return result
    end
end

function ZipWriter:new()
    local o = {
        files = {},
        offset = 0,
        chunks = {},
    }
    setmetatable(o, self)
    return o
end

function ZipWriter:add_file(filename, data)
    data = data or ""
    local data_len = #data
    local crc = calc_crc32(data)
    local local_header_offset = self.offset

    -- Local File Header (30 bytes + name)
    local lh = table.concat({
        u32(0x04034b50),          -- Local file header signature
        u16(20),                  -- Version needed to extract (2.0)
        u16(0x0800),              -- General purpose bit flag (UTF-8 filenames)
        u16(0),                   -- Compression method: 0 (Stored)
        u16(0), u16(0),           -- Last mod file time & date
        u32(crc),                 -- CRC-32
        u32(data_len),            -- Compressed size
        u32(data_len),            -- Uncompressed size
        u16(#filename),           -- Filename length
        u16(0),                   -- Extra field length
        filename,                 -- Filename string
        data                      -- File contents
    })

    table.insert(self.chunks, lh)
    self.offset = self.offset + #lh

    table.insert(self.files, {
        name = filename,
        crc = crc,
        size = data_len,
        offset = local_header_offset,
    })
end

function ZipWriter:save(target_path)
    local f, err = io.open(target_path, "wb")
    if not f then
        return false, "Não foi possível abrir arquivo para escrita: " .. tostring(err)
    end

    -- 1. Write all local file headers & data
    for _, chunk in ipairs(self.chunks) do
        f:write(chunk)
    end

    -- 2. Build and write Central Directory
    local cd_start = self.offset
    local cd_chunks = {}
    local cd_size = 0

    for _, file in ipairs(self.files) do
        local cd = table.concat({
            u32(0x02014b50),          -- Central directory signature
            u16(0x0314),              -- Version made by (UNIX 2.0)
            u16(20),                  -- Version needed (2.0)
            u16(0x0800),              -- General purpose bit flag (UTF-8)
            u16(0),                   -- Compression method (0 = Stored)
            u16(0), u16(0),           -- Last mod time & date
            u32(file.crc),            -- CRC-32
            u32(file.size),           -- Compressed size
            u32(file.size),           -- Uncompressed size
            u16(#file.name),          -- Filename length
            u16(0),                   -- Extra field length
            u16(0),                   -- File comment length
            u16(0),                   -- Disk number start
            u16(0),                   -- Internal file attributes
            u32(0x81a40000),          -- External file attributes (-rw-r--r--)
            u32(file.offset),         -- Relative offset of local header
            file.name                 -- Filename string
        })
        table.insert(cd_chunks, cd)
        cd_size = cd_size + #cd
    end

    for _, cd_chunk in ipairs(cd_chunks) do
        f:write(cd_chunk)
    end

    -- 3. Write End of Central Directory Record (22 bytes)
    local num_files = #self.files
    local eocd = table.concat({
        u32(0x06054b50),          -- EOCD signature
        u16(0),                   -- Number of this disk
        u16(0),                   -- Disk where CD starts
        u16(num_files),           -- Number of CD records on this disk
        u16(num_files),           -- Total number of CD records
        u32(cd_size),             -- Size of central directory
        u32(cd_start),            -- Offset of start of central directory
        u16(0)                    -- ZIP comment length
    })
    f:write(eocd)
    f:close()

    return true
end

return ZipWriter
