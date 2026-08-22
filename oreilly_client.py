import re
import json
import os
import urllib.parse
from typing import Dict, Any, List, Optional, Tuple
from curl_cffi import requests

class OreillyClient:
    BASE_URL = "https://learning.oreilly.com"
    API_V2 = "https://learning.oreilly.com/api/v2"

    def __init__(self, config_path: str = "config.json", jwt_token: Optional[str] = None, cookies: Optional[Dict[str, str]] = None):
        self.jwt_token = jwt_token
        self.cookies = cookies or {}
        
        if os.path.exists(config_path):
            with open(config_path, "r", encoding="utf-8") as f:
                cfg = json.load(f)
                auth = cfg.get("auth", {})
                if not self.jwt_token and auth.get("jwt_token"):
                    self.jwt_token = auth.get("jwt_token")
                if not self.cookies and auth.get("cookies"):
                    self.cookies = auth.get("cookies")
        
        self.session = requests.Session(impersonate="chrome120")
        self._setup_headers()

    def _setup_headers(self):
        headers = {
            "Accept": "application/json, text/plain, */*",
            "Accept-Language": "en-US,en;q=0.9,pt-BR;q=0.8,pt;q=0.7",
            "Referer": f"{self.BASE_URL}/",
            "Origin": self.BASE_URL,
        }
        
        cookie_parts = []
        if self.jwt_token:
            headers["Authorization"] = f"Bearer {self.jwt_token}"
            cookie_parts.append(f"orm-jwt={self.jwt_token}")
            
        for k, v in self.cookies.items():
            if v:
                cookie_parts.append(f"{k}={v}")
                
        if cookie_parts:
            headers["Cookie"] = "; ".join(cookie_parts)
            
        self.session.headers.update(headers)

    def extract_book_id(self, input_str: str) -> str:
        """Extract book ID or ISBN from URL, URN or raw ID."""
        input_str = input_str.strip()
        
        # URN pattern: urn:orm:book:9781492056348
        urn_match = re.search(r"urn:orm:book:([0-9A-Za-z_-]+)", input_str)
        if urn_match:
            return urn_match.group(1)
            
        # URL pattern: .../view/.../9781492056348/ or .../9781492056348/...
        url_match = re.search(r"/([0-9]{10,13}[A-Za-z0-9_-]*)/?", input_str)
        if url_match:
            return url_match.group(1).rstrip("/")
            
        # URL with slug at the end
        url_match_any = re.search(r"/([A-Za-z0-9_-]+)/?$", input_str)
        if url_match_any and "/" in input_str:
            return url_match_any.group(1)

        # Raw string / ISBN
        return input_str.strip("/")

    def search(self, query: str, limit: int = 10, page: int = 1) -> Dict[str, Any]:
        """Search books on O'Reilly."""
        url = f"{self.API_V2}/search/?query={urllib.parse.quote(query)}&formats=book&limit={limit}&page={page}"
        response = self.session.get(url)
        if response.status_code == 200:
            return response.json()
        elif response.status_code == 401 or response.status_code == 403:
            raise PermissionError(f"Authentication failed (HTTP {response.status_code}). Check your JWT token or cookies.")
        else:
            raise RuntimeError(f"Search failed with HTTP {response.status_code}: {response.text}")

    def get_book_metadata(self, book_id: str) -> Dict[str, Any]:
        """Get book metadata (title, authors, cover, etc.)."""
        clean_id = self.extract_book_id(book_id)
        url = f"{self.API_V2}/epubs/urn:orm:book:{clean_id}/"
        response = self.session.get(url)
        
        if response.status_code == 404:
            # Fallback check search if ID was a title or ISBN variant
            search_res = self.search(clean_id, limit=1)
            results = search_res.get("results", [])
            if results:
                found_id = results[0].get("archive_id") or results[0].get("identifier")
                if found_id and found_id != clean_id:
                    return self.get_book_metadata(found_id)
            raise ValueError(f"Book '{clean_id}' not found on O'Reilly (HTTP 404).")
            
        if response.status_code != 200:
            raise RuntimeError(f"Failed to fetch metadata for book {clean_id} (HTTP {response.status_code})")
            
        return response.json()

    def get_table_of_contents(self, book_id: str) -> List[Dict[str, Any]]:
        """Get the full Table of Contents."""
        clean_id = self.extract_book_id(book_id)
        url = f"{self.API_V2}/epubs/urn:orm:book:{clean_id}/table-of-contents/"
        response = self.session.get(url)
        
        if response.status_code != 200:
            raise RuntimeError(f"Failed to fetch TOC for book {clean_id} (HTTP {response.status_code})")
            
        return response.json()

    def get_chapter_info(self, chapter_api_url: str) -> Dict[str, Any]:
        """Get chapter details including content_url."""
        response = self.session.get(chapter_api_url)
        if response.status_code != 200:
            raise RuntimeError(f"Failed to fetch chapter info at {chapter_api_url} (HTTP {response.status_code})")
        return response.json()

    def get_chapter_html(self, content_url: str) -> str:
        """Fetch the raw chapter HTML."""
        if not content_url.startswith("http"):
            content_url = urllib.parse.urljoin(self.BASE_URL, content_url)
        response = self.session.get(content_url)
        if response.status_code != 200:
            raise RuntimeError(f"Failed to fetch chapter content from {content_url} (HTTP {response.status_code})")
        return response.text

    def get_asset(self, asset_url: str) -> Tuple[bytes, str]:
        """Fetch image, css, or font asset."""
        if not asset_url.startswith("http"):
            asset_url = urllib.parse.urljoin(self.BASE_URL, asset_url)
        response = self.session.get(asset_url)
        if response.status_code != 200:
            raise RuntimeError(f"Failed to fetch asset from {asset_url} (HTTP {response.status_code})")
        content_type = response.headers.get("content-type", "application/octet-stream")
        return response.content, content_type
