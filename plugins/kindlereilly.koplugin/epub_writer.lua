-- Pure Lua EPUB Generator for KOReader (Kindle E-Ink Edition)
-- Assembles books downloaded from O'Reilly into valid, beautiful EPUBs with zero external tools.

local ZipWriter = require("zip_writer")

local EpubWriter = {}
EpubWriter.__index = EpubWriter

local EINK_CSS = [[@charset "utf-8";

/* Kindle & KOReader E-Ink Optimized Styles */
body {
    font-family: Georgia, "Nimbus Roman No9 L", "Times New Roman", serif;
    line-height: 1.5;
    margin: 0;
    padding: 0.5em 1em;
    color: #000000;
    background-color: #ffffff;
    text-align: justify;
    text-rendering: optimizeLegibility;
}

h1, h2, h3, h4, h5, h6 {
    font-family: "Helvetica Neue", Helvetica, Arial, sans-serif;
    font-weight: bold;
    line-height: 1.25;
    margin-top: 1.2em;
    margin-bottom: 0.6em;
    page-break-after: avoid;
    text-align: left;
}

h1 { font-size: 1.6em; border-bottom: 1px solid #000; padding-bottom: 0.3em; }
h2 { font-size: 1.35em; }
h3 { font-size: 1.15em; }
h4, h5, h6 { font-size: 1.05em; }

p {
    margin: 0.6em 0;
}

/* Code Blocks & Inline Code for E-Ink */
pre, code, kbd, samp {
    font-family: "Consolas", "Courier New", Courier, monospace;
    font-size: 0.88em;
}

code {
    background-color: #f0f0f0;
    padding: 0.1em 0.3em;
    border-radius: 3px;
    border: 1px solid #e0e0e0;
}

pre {
    background-color: #f8f8f8;
    border: 1px solid #cccccc;
    border-left: 3px solid #333333;
    padding: 0.8em;
    margin: 1em 0;
    overflow-x: auto;
    white-space: pre-wrap;
    word-break: break-word;
    page-break-inside: avoid;
}

pre code {
    background-color: transparent;
    padding: 0;
    border: none;
}

/* Callouts & Quotes */
blockquote, div.note, div.warning, div.tip, div.caution, div.important {
    margin: 1em 0;
    padding: 0.8em 1em;
    border-left: 4px solid #333333;
    background-color: #f7f7f7;
    page-break-inside: avoid;
}

blockquote p {
    margin: 0.4em 0;
}

/* Images & Figures */
img {
    max-width: 100% !important;
    height: auto !important;
    display: block;
    margin: 1em auto;
    page-break-inside: avoid;
}

figure {
    margin: 1em 0;
    text-align: center;
    page-break-inside: avoid;
}

figcaption {
    font-size: 0.85em;
    font-style: italic;
    margin-top: 0.4em;
}

/* Tables */
table {
    border-collapse: collapse;
    width: 100%;
    margin: 1em 0;
    page-break-inside: avoid;
    font-size: 0.9em;
}

th, td {
    border: 1px solid #888888;
    padding: 0.4em 0.6em;
    text-align: left;
}

th {
    background-color: #e8e8e8;
    font-weight: bold;
}

ul, ol {
    margin: 0.6em 0;
    padding-left: 1.5em;
}

li {
    margin: 0.3em 0;
}

hr {
    border: 0;
    border-top: 1px solid #999999;
    margin: 1.5em 0;
}
]]

local function xml_escape(str)
    if not str then return "" end
    str = tostring(str)
    str = str:gsub("&", "&amp;")
    str = str:gsub("<", "&lt;")
    str = str:gsub(">", "&gt;")
    str = str:gsub('"', "&quot;")
    str = str:gsub("'", "&apos;")
    return str
end

function EpubWriter:new(book_metadata)
    local o = {
        meta = book_metadata or {},
        chapters = {},
        images = {},
        css_files = {},
    }
    setmetatable(o, self)
    return o
end

function EpubWriter:add_chapter(title, xhtml_content, filename)
    local idx = #self.chapters + 1
    filename = filename or string.format("chapter_%03d.xhtml", idx)
    table.insert(self.chapters, {
        id = string.format("chap_%03d", idx),
        title = title or ("Chapter " .. idx),
        content = xhtml_content or "",
        filename = filename,
    })
end

function EpubWriter:add_image(filename, image_bytes, mime_type)
    local idx = #self.images + 1
    table.insert(self.images, {
        id = string.format("img_%04d", idx),
        filename = filename,
        data = image_bytes,
        mime_type = mime_type or "image/jpeg",
    })
end

function EpubWriter:set_cover(image_bytes, mime_type)
    self.cover = {
        data = image_bytes,
        mime_type = mime_type or "image/jpeg",
        filename = "cover.jpg",
    }
end

function EpubWriter:build_content_opf()
    local title = xml_escape(self.meta.title or "O'Reilly Book")
    local authors = self.meta.authors or {}
    local publisher = xml_escape(self.meta.publisher or "O'Reilly Media")
    local isbn = xml_escape(self.meta.isbn or self.meta.identifier or "9780000000000")
    local description = xml_escape(self.meta.description or "")

    local creator_tags = {}
    if #authors == 0 then
        table.insert(creator_tags, "<dc:creator>O'Reilly Media</dc:creator>")
    else
        for _, author in ipairs(authors) do
            table.insert(creator_tags, string.format("<dc:creator>%s</dc:creator>", xml_escape(author)))
        end
    end

    local manifest_items = {
        '    <item id="style_eink" href="style/eink.css" media-type="text/css"/>',
        '    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
        '    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
    }

    if self.cover then
        table.insert(manifest_items, string.format('    <item id="cover_img" href="%s" media-type="%s" properties="cover-image"/>', self.cover.filename, self.cover.mime_type))
    end

    for _, chap in ipairs(self.chapters) do
        table.insert(manifest_items, string.format('    <item id="%s" href="%s" media-type="application/xhtml+xml"/>', chap.id, chap.filename))
    end

    for _, img in ipairs(self.images) do
        table.insert(manifest_items, string.format('    <item id="%s" href="%s" media-type="%s"/>', img.id, img.filename, img.mime_type))
    end

    local spine_items = {}
    for _, chap in ipairs(self.chapters) do
        table.insert(spine_items, string.format('    <itemref idref="%s"/>', chap.id))
    end

    return string.format([[<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="BookId" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
    <dc:identifier id="BookId">urn:isbn:%s</dc:identifier>
    <dc:title>%s</dc:title>
    <dc:language>en</dc:language>
    <dc:publisher>%s</dc:publisher>
    <dc:description>%s</dc:description>
    %s
    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>
    %s
  </metadata>
  <manifest>
%s
  </manifest>
  <spine toc="ncx">
%s
  </spine>
</package>]],
        isbn,
        title,
        publisher,
        description,
        table.concat(creator_tags, "\n    "),
        self.cover and '<meta name="cover" content="cover_img"/>' or '',
        table.concat(manifest_items, "\n"),
        table.concat(spine_items, "\n")
    )
end

function EpubWriter:build_toc_ncx()
    local title = xml_escape(self.meta.title or "O'Reilly Book")
    local isbn = xml_escape(self.meta.isbn or self.meta.identifier or "9780000000000")

    local nav_points = {}
    for idx, chap in ipairs(self.chapters) do
        table.insert(nav_points, string.format([[
    <navPoint id="navPoint-%d" playOrder="%d">
      <navLabel><text>%s</text></navLabel>
      <content src="%s"/>
    </navPoint>]], idx, idx, xml_escape(chap.title), chap.filename))
    end

    return string.format([[<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE ncx PUBLIC "-//NISO//DTD ncx 2005-1//EN" "http://www.daisy.org/z3986/2005/ncx-2005-1.dtd">
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head>
    <meta name="dtb:uid" content="urn:isbn:%s"/>
    <meta name="dtb:depth" content="1"/>
    <meta name="dtb:totalPageCount" content="0"/>
    <meta name="dtb:maxPageNumber" content="0"/>
  </head>
  <docTitle><text>%s</text></docTitle>
  <navMap>
%s
  </navMap>
</ncx>]], isbn, title, table.concat(nav_points, "\n"))
end

function EpubWriter:build_nav_xhtml()
    local title = xml_escape(self.meta.title or "O'Reilly Book")
    local li_items = {}
    for _, chap in ipairs(self.chapters) do
        table.insert(li_items, string.format('      <li><a href="%s">%s</a></li>', chap.filename, xml_escape(chap.title)))
    end

    return string.format([[<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">
<head>
  <meta charset="utf-8"/>
  <title>%s</title>
  <link rel="stylesheet" type="text/css" href="style/eink.css"/>
</head>
<body>
  <nav epub:type="toc" id="toc">
    <h1>Table of Contents</h1>
    <ol>
%s
    </ol>
  </nav>
</body>
</html>]], title, table.concat(li_items, "\n"))
end

function EpubWriter:save(output_filepath)
    local zip = ZipWriter:new()

    -- 1. mimetype (MUST be first, uncompressed)
    zip:add_file("mimetype", "application/epub+zip")

    -- 2. META-INF/container.xml
    local container_xml = [[<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>]]
    zip:add_file("META-INF/container.xml", container_xml)

    -- 3. Stylesheet
    zip:add_file("OEBPS/style/eink.css", EINK_CSS)

    -- 4. Cover image if exists
    if self.cover and self.cover.data then
        zip:add_file("OEBPS/" .. self.cover.filename, self.cover.data)
    end

    -- 5. Chapters
    for _, chap in ipairs(self.chapters) do
        local full_chapter_html = string.format([[<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">
<head>
  <meta charset="utf-8"/>
  <title>%s</title>
  <link rel="stylesheet" type="text/css" href="style/eink.css"/>
</head>
<body>
%s
</body>
</html>]], xml_escape(chap.title), chap.content)

        zip:add_file("OEBPS/" .. chap.filename, full_chapter_html)
    end

    -- 6. Images
    for _, img in ipairs(self.images) do
        if img.data and #img.data > 0 then
            zip:add_file("OEBPS/" .. img.filename, img.data)
        end
    end

    -- 7. content.opf
    zip:add_file("OEBPS/content.opf", self:build_content_opf())

    -- 8. toc.ncx & nav.xhtml
    zip:add_file("OEBPS/toc.ncx", self:build_toc_ncx())
    zip:add_file("OEBPS/nav.xhtml", self:build_nav_xhtml())

    -- Save archive to target path
    return zip:save(output_filepath)
end

return EpubWriter
