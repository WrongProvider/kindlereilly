import os
import re
import hashlib
import urllib.parse
from concurrent.futures import ThreadPoolExecutor, as_completed
from typing import Dict, Any, List, Optional, Set, Tuple
from bs4 import BeautifulSoup
import ebooklib
from ebooklib import epub
from oreilly_client import OreillyClient

EINK_CSS = """
@charset "utf-8";

/* E-Ink Base Styles */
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

/* Blockquotes & Callouts */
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

/* Lists */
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
"""

class EpubBuilder:
    def __init__(self, client: OreillyClient, max_workers: int = 8):
        self.client = client
        self.max_workers = max_workers
        self.downloaded_images: Dict[str, Tuple[str, bytes, str]] = {}  # url -> (internal_filename, bytes, mime_type)

    def clean_html(self, raw_html: str, chapter_file_url: str) -> Tuple[str, List[Tuple[str, str]]]:
        """Clean HTML, format tags, and extract image URLs."""
        soup = BeautifulSoup(raw_html, "html.parser")
        
        # Remove unwanted script, style, iframe tags
        for tag in soup(["script", "noscript", "style", "iframe", "svg-placeholder"]):
            tag.decompose()

        # Target content container if present
        content_container = soup.find("div", id="sbo-rt-content") or soup.find("section") or soup.body or soup

        image_urls = []
        # Process images
        for img in content_container.find_all("img"):
            src = img.get("src")
            if not src:
                continue
                
            full_img_url = urllib.parse.urljoin(chapter_file_url, src)
            image_urls.append((src, full_img_url))

        return str(content_container), image_urls

    def build_epub(self, book_id: str, output_path: str, progress_callback=None) -> str:
        """Download book and create a clean EPUB file using concurrent fetching."""
        meta = self.client.get_book_metadata(book_id)
        toc_data = self.client.get_table_of_contents(book_id)
        
        title = meta.get("title", "O'Reilly Book")
        authors = meta.get("authors", [])
        publisher = meta.get("publisher", {}).get("name", "O'Reilly Media") if isinstance(meta.get("publisher"), dict) else "O'Reilly Media"
        isbn = meta.get("isbn") or meta.get("identifier") or book_id
        description = meta.get("description", "")
        cover_url = meta.get("cover_url") or meta.get("cover")

        # Initialize EPUB Book
        book = epub.EpubBook()
        book.set_identifier(f"urn:isbn:{isbn}")
        book.set_title(title)
        book.set_language("en")
        
        for author in authors:
            book.add_author(author)
        book.add_metadata("DC", "publisher", publisher)
        if description:
            book.add_metadata("DC", "description", description)

        # Add CSS
        css_item = epub.EpubItem(
            uid="style_eink",
            file_name="style/eink.css",
            media_type="text/css",
            content=EINK_CSS.encode("utf-8")
        )
        book.add_item(css_item)

        # Add Cover Image if available
        if cover_url:
            try:
                cover_data, ctype = self.client.get_asset(cover_url)
                ext = "jpg" if "jpeg" in ctype or "jpg" in ctype else "png"
                book.set_cover(f"cover.{ext}", cover_data)
            except Exception as e:
                print(f"[Warning] Could not fetch cover image: {e}")

        # Flatten TOC & identify unique chapter content files
        unique_chapters: Dict[str, Dict[str, Any]] = {}
        ordered_chapter_urls: List[str] = []

        def traverse_toc(nodes: List[Dict[str, Any]], depth=0):
            for node in nodes:
                node_url = node.get("url")  # Chapter API URL
                title_node = node.get("title") or "Chapter"
                ref_id = node.get("reference_id") or ""
                fragment = node.get("fragment") or ""
                
                if node_url:
                    if node_url not in unique_chapters:
                        unique_chapters[node_url] = {
                            "title": title_node,
                            "api_url": node_url,
                            "sections": []
                        }
                        ordered_chapter_urls.append(node_url)
                    
                    if fragment:
                        unique_chapters[node_url]["sections"].append({
                            "title": title_node,
                            "fragment": fragment
                        })
                        
                children = node.get("children", [])
                if children:
                    traverse_toc(children, depth + 1)

        traverse_toc(toc_data)

        # Step 1: Concurrently fetch chapter raw HTMLs
        total_chapters = len(ordered_chapter_urls)
        chapter_contents: Dict[str, Tuple[str, str, List[Tuple[str, str]]]] = {} # url -> (title, cleaned_html, image_refs)

        def fetch_chapter(chap_api_url: str):
            chap_info = unique_chapters[chap_api_url]
            chap_title = chap_info["title"]
            try:
                detail = self.client.get_chapter_info(chap_api_url)
                content_url = detail.get("content_url")
                if not content_url:
                    return chap_api_url, chap_title, "", []
                raw_html = self.client.get_chapter_html(content_url)
                cleaned_html, image_refs = self.clean_html(raw_html, content_url)
                return chap_api_url, chap_title, cleaned_html, image_refs
            except Exception as e:
                print(f"[Warning] Error fetching {chap_title}: {e}")
                return chap_api_url, chap_title, "", []

        completed_chaps = 0
        all_image_urls: Set[str] = set()

        with ThreadPoolExecutor(max_workers=self.max_workers) as executor:
            future_to_url = {executor.submit(fetch_chapter, url): url for url in ordered_chapter_urls}
            for future in as_completed(future_to_url):
                chap_api_url, chap_title, cleaned_html, image_refs = future.result()
                chapter_contents[chap_api_url] = (chap_title, cleaned_html, image_refs)
                for orig_src, full_url in image_refs:
                    all_image_urls.add(full_url)
                completed_chaps += 1
                if progress_callback:
                    progress_callback(completed_chaps, total_chapters, f"Baixando capítulos: {chap_title}")

        # Step 2: Concurrently fetch all unique images
        def fetch_image(img_url: str):
            try:
                img_bytes, mime_type = self.client.get_asset(img_url)
                img_hash = hashlib.md5(img_url.encode("utf-8")).hexdigest()[:10]
                ext = "png"
                if "jpeg" in mime_type or "jpg" in mime_type:
                    ext = "jpg"
                elif "gif" in mime_type:
                    ext = "gif"
                elif "svg" in mime_type:
                    ext = "svg"
                elif "webp" in mime_type:
                    ext = "webp"
                internal_name = f"images/img_{img_hash}.{ext}"
                return img_url, internal_name, img_bytes, mime_type
            except Exception as e:
                return img_url, None, None, None

        if all_image_urls:
            with ThreadPoolExecutor(max_workers=self.max_workers) as executor:
                img_futures = [executor.submit(fetch_image, u) for u in all_image_urls]
                for f in as_completed(img_futures):
                    u, internal_name, img_bytes, mime_type = f.result()
                    if internal_name and img_bytes:
                        self.downloaded_images[u] = (internal_name, img_bytes, mime_type)

        # Add image items to EPUB manifest
        for img_url, (internal_name, img_bytes, mime_type) in self.downloaded_images.items():
            img_hash = hashlib.md5(img_url.encode("utf-8")).hexdigest()[:10]
            img_item = epub.EpubItem(
                uid=f"img_{img_hash}",
                file_name=internal_name,
                media_type=mime_type,
                content=img_bytes
            )
            book.add_item(img_item)

        # Step 3: Assemble EPUB chapters in proper order
        epub_chapters: List[epub.EpubHtml] = []
        spine = ["nav"]
        toc_links = []

        for idx, chap_api_url in enumerate(ordered_chapter_urls):
            chap_info = unique_chapters[chap_api_url]
            chap_title, cleaned_html, image_refs = chapter_contents.get(chap_api_url, (chap_info["title"], "", []))
            
            if not cleaned_html:
                continue

            # Update img src references
            soup_chap = BeautifulSoup(cleaned_html, "html.parser")
            for orig_src, full_url in image_refs:
                if full_url in self.downloaded_images:
                    internal_name, _, _ = self.downloaded_images[full_url]
                    for img_tag in soup_chap.find_all("img", src=orig_src):
                        img_tag["src"] = internal_name

            chapter_filename = f"chapter_{idx+1:03d}.xhtml"
            full_page_html = f"""<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">
<head>
    <meta charset="utf-8" />
    <title>{chap_title}</title>
    <link rel="stylesheet" type="text/css" href="style/eink.css" />
</head>
<body>
{str(soup_chap)}
</body>
</html>"""

            epub_chap = epub.EpubHtml(
                title=chap_title,
                file_name=chapter_filename,
                lang="en"
            )
            epub_chap.content = full_page_html.encode("utf-8")
            epub_chap.add_item(css_item)

            book.add_item(epub_chap)
            epub_chapters.append(epub_chap)
            spine.append(epub_chap)

            # Build TOC link
            sub_links = []
            for sec in chap_info["sections"]:
                frag = sec["fragment"]
                sub_links.append(epub.Link(f"{chapter_filename}#{frag}", sec["title"], f"sec_{frag}"))

            if sub_links:
                toc_links.append((epub.Section(chap_title, href=chapter_filename), sub_links))
            else:
                toc_links.append(epub.Link(chapter_filename, chap_title, f"chap_{idx+1}"))

        # Finalize EPUB Structure
        book.toc = toc_links
        book.spine = spine
        book.add_item(epub.EpubNcx())
        book.add_item(epub.EpubNav())

        # Ensure directory exists and write EPUB
        os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)
        epub.write_epub(output_path, book, {})
        return output_path
