-- Book Downloader and EPUB Orchestrator for KOReader KindleReilly
-- Downloads chapters, images, metadata and packages them into a native EPUB.

local EpubWriter = require("epub_writer")

local Downloader = {}
Downloader.__index = Downloader

local function sanitize_filename(name)
    if not name then return "oreilly_book" end
    local clean = name:gsub('[\\/%:%*%?%"%<%>%|]', "")
    clean = clean:gsub("%s+", " ")
    clean = clean:gsub("^%s+", ""):gsub("%s+$", "")
    return clean:sub(1, 80)
end

local function clean_html(raw_html)
    if not raw_html then return "" end
    
    -- Extract body or main content
    local content = raw_html:match("<div[^>]+id=[\"']sbo%-rt%-content[\"'][^>]*>(.-)</div>%s*</body>") or
                    raw_html:match("<body[^>]*>(.-)</body>") or
                    raw_html

    -- Remove script, style, noscript tags
    content = content:gsub("<script.-</script>", "")
    content = content:gsub("<style.-</style>", "")
    content = content:gsub("<noscript.-</noscript>", "")
    content = content:gsub("<iframe.-</iframe>", "")

    return content
end

local function extract_and_replace_images(html_content, base_url, api, downloaded_images_map, epub_writer)
    if not html_content then return "" end

    local updated_html = html_content:gsub("(<img%s+[^>]*src=[\"'])([^\"']+)([\"'][^>]*>)", function(p1, src, p2)
        local full_url
        if src:match("^https?://") then
            full_url = src
        elseif src:sub(1, 1) == "/" then
            full_url = "https://learning.oreilly.com" .. src
        else
            local prefix = base_url:match("^(https?://.+/)") or (base_url .. "/")
            full_url = prefix .. src
        end

        local local_name
        if downloaded_images_map[full_url] then
            local_name = downloaded_images_map[full_url]
        else
            local img_idx = 0
            for _ in pairs(downloaded_images_map) do img_idx = img_idx + 1 end
            img_idx = img_idx + 1

            local ext = src:match("%.([a-zA-Z0-9]+)$") or "jpg"
            ext = ext:lower()
            if ext == "jpeg" then ext = "jpg" end
            if ext ~= "jpg" and ext ~= "png" and ext ~= "gif" and ext ~= "svg" and ext ~= "webp" then
                ext = "jpg"
            end

            local filename = string.format("images/img_%04d.%s", img_idx, ext)
            local data, ctype = api:get_asset(full_url)
            if data and #data > 0 then
                epub_writer:add_image(filename, data, ctype or ("image/" .. ext))
                downloaded_images_map[full_url] = filename
                local_name = filename
            else
                local_name = src
            end
        end

        return p1 .. local_name .. p2
    end)

    return updated_html
end

function Downloader:new(api_client)
    local o = {
        api = api_client,
    }
    setmetatable(o, self)
    return o
end

function Downloader:download(book_id, progress_cb)
    progress_cb = progress_cb or function() end

    -- 1. Metadata
    progress_cb(1, 100, "Obtendo dados do livro...")
    local meta, err = self.api:get_book_metadata(book_id)
    if not meta then
        return nil, err or "Falha ao obter metadados do livro."
    end

    local title = meta.title or "Livro O'Reilly"
    local clean_title = sanitize_filename(title)
    local output_dir = "/mnt/us/documents/Oreilly"
    os.execute("mkdir -p " .. output_dir .. " 2>/dev/null")
    local output_path = string.format("%s/%s.epub", output_dir, clean_title)

    -- 2. TOC
    progress_cb(5, 100, "Obtendo sumário do livro...")
    local toc_data, toc_err = self.api:get_table_of_contents(book_id)
    if not toc_data then
        return nil, toc_err or "Falha ao carregar sumário (TOC)."
    end

    -- Flatten TOC nodes
    local chapters_list = {}
    local seen_urls = {}

    local function traverse(nodes)
        if not nodes then return end
        for _, node in ipairs(nodes) do
            local url = node.url
            local chap_title = node.title or "Capítulo"
            if url and not seen_urls[url] then
                seen_urls[url] = true
                table.insert(chapters_list, {
                    url = url,
                    title = chap_title,
                })
            end
            if node.children then
                traverse(node.children)
            end
        end
    end

    traverse(toc_data)

    if #chapters_list == 0 then
        return nil, "Nenhum capítulo encontrado no livro."
    end

    -- 3. Initialize EPUB Writer
    local writer = EpubWriter:new(meta)

    -- Cover image
    local cover_url = meta.cover_url or meta.cover
    if cover_url then
        progress_cb(8, 100, "Baixando capa...")
        local cover_data, ctype = self.api:get_asset(cover_url)
        if cover_data and #cover_data > 0 then
            writer:set_cover(cover_data, ctype)
        end
    end

    -- 4. Download chapters and images
    local total_chaps = #chapters_list
    local downloaded_images = {}

    for i, chap_info in ipairs(chapters_list) do
        local pct = 10 + math.floor((i / total_chaps) * 80)
        local short_title = chap_info.title
        if #short_title > 25 then
            short_title = short_title:sub(1, 25) .. "..."
        end
        progress_cb(pct, 100, string.format("[%d/%d] %s", i, total_chaps, short_title))

        local detail = self.api:get_chapter_info(chap_info.url)
        if detail and detail.content_url then
            local raw_html = self.api:get_chapter_html(detail.content_url)
            if raw_html then
                local body_html = clean_html(raw_html)
                local processed_html = extract_and_replace_images(
                    body_html,
                    detail.content_url,
                    self.api,
                    downloaded_images,
                    writer
                )
                local chap_filename = string.format("chapter_%03d.xhtml", i)
                writer:add_chapter(chap_info.title, processed_html, chap_filename)
            end
        end
    end

    -- 5. Package EPUB
    progress_cb(95, 100, "Empacotando EPUB nativo...")
    local ok_save, save_err = writer:save(output_path)
    if not ok_save then
        return nil, save_err or "Erro ao salvar arquivo EPUB."
    end

    progress_cb(100, 100, "Concluído!")
    return output_path, nil
end

return Downloader
