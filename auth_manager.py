import os
import glob
import json
import sqlite3
import shutil
import tempfile
import webbrowser
import platform
import subprocess
from typing import Dict, Any, Optional, Tuple
from curl_cffi import requests
from kindle_integration import KindleIntegration

try:
    from Cryptodome.Cipher import AES
    from Cryptodome.Protocol.KDF import PBKDF2
    HAS_CRYPTO = True
except ImportError:
    HAS_CRYPTO = False

try:
    import browser_cookie3
    HAS_BROWSER_COOKIE3 = True
except ImportError:
    HAS_BROWSER_COOKIE3 = False


class AuthManager:
    API_TEST_URL = "https://learning.oreilly.com/api/v2/search/?query=test&limit=1"

    def __init__(self, config_path: str = "config.json"):
        self.config_path = config_path

    def load_config(self) -> Dict[str, Any]:
        if os.path.exists(self.config_path):
            try:
                with open(self.config_path, "r", encoding="utf-8") as f:
                    return json.load(f)
            except Exception:
                pass
        return {"auth": {"jwt_token": "", "cookies": {}}, "output_dir": "./downloads", "kindle_auto_copy": True}

    def save_config(self, jwt_token: str, cookies: Dict[str, str]):
        cfg = self.load_config()
        if "auth" not in cfg:
            cfg["auth"] = {}
        cfg["auth"]["jwt_token"] = jwt_token
        cfg["auth"]["cookies"] = cookies
        with open(self.config_path, "w", encoding="utf-8") as f:
            json.dump(cfg, f, indent=2)

    def validate_token(self, jwt_token: str, cookies: Optional[Dict[str, str]] = None) -> bool:
        """Verify if token is currently valid by sending a test request."""
        if not jwt_token and not cookies:
            return False
        headers = {
            "Accept": "application/json, text/plain, */*",
            "Referer": "https://learning.oreilly.com/",
            "Origin": "https://learning.oreilly.com",
        }
        cookie_parts = []
        if jwt_token:
            headers["Authorization"] = f"Bearer {jwt_token}"
            cookie_parts.append(f"orm-jwt={jwt_token}")
        if cookies:
            for k, v in cookies.items():
                if v:
                    cookie_parts.append(f"{k}={v}")
        if cookie_parts:
            headers["Cookie"] = "; ".join(cookie_parts)

        try:
            s = requests.Session(impersonate="chrome120")
            r = s.get(self.API_TEST_URL, headers=headers, timeout=10)
            return r.status_code == 200
        except Exception:
            return False

    def extract_from_firefox_family(self) -> Dict[str, str]:
        """Extract cookies from Firefox, LibreWolf, Zen, Waterfox, Floorp profiles."""
        patterns = [
            # macOS
            os.path.expanduser("~/Library/Application Support/Firefox/Profiles/*/cookies.sqlite"),
            os.path.expanduser("~/Library/Application Support/zen/Profiles/*/cookies.sqlite"),
            os.path.expanduser("~/Library/Application Support/LibreWolf/Profiles/*/cookies.sqlite"),
            os.path.expanduser("~/Library/Application Support/Waterfox/Profiles/*/cookies.sqlite"),
            # Linux
            os.path.expanduser("~/.mozilla/firefox/*/cookies.sqlite"),
            os.path.expanduser("~/.var/app/org.mozilla.firefox/data/firefox/*/cookies.sqlite"),
            os.path.expanduser("~/.librewolf/*/cookies.sqlite"),
            os.path.expanduser("~/.zen/*/cookies.sqlite"),
            # Windows
            os.path.expanduser("~/AppData/Roaming/Mozilla/Firefox/Profiles/*/cookies.sqlite"),
            os.path.expanduser("~/AppData/Roaming/zen/Profiles/*/cookies.sqlite"),
        ]

        found_cookies: Dict[str, str] = {}
        for pattern in patterns:
            for db_path in glob.glob(pattern):
                if not os.path.exists(db_path):
                    continue
                tmp_dir = tempfile.mkdtemp()
                tmp_db = os.path.join(tmp_dir, "cookies.sqlite")
                try:
                    shutil.copy2(db_path, tmp_db)
                    conn = sqlite3.connect(tmp_db)
                    cur = conn.cursor()
                    cur.execute(
                        "SELECT name, value FROM moz_cookies WHERE host LIKE '%oreilly.com%' "
                        "AND name IN ('orm-jwt', 'sessionid', 'groot_sessionid', 'orm-rt', '_safari_session')"
                    )
                    for name, val in cur.fetchall():
                        if val and name not in found_cookies:
                            found_cookies[name] = val
                    conn.close()
                except Exception:
                    pass
                finally:
                    shutil.rmtree(tmp_dir, ignore_errors=True)

        return found_cookies

    def _get_macos_keychain_password(self, service_name: str) -> Optional[bytes]:
        try:
            cmd = ["security", "find-generic-password", "-wa", service_name]
            p = subprocess.run(cmd, capture_output=True, text=True, check=True)
            pwd = p.stdout.strip().encode("utf-8")
            return PBKDF2(pwd, b"saltysalt", 16, count=1003)
        except Exception:
            return None

    def _decrypt_chromium_cookie(self, enc_val: bytes, key: bytes) -> str:
        if not enc_val or not key:
            return ""
        if enc_val.startswith(b"v10"):
            enc_val = enc_val[3:]
        try:
            cipher = AES.new(key, AES.MODE_CBC, IV=b" " * 16)
            dec = cipher.decrypt(enc_val)
            pad_len = dec[-1]
            if isinstance(pad_len, int) and 1 <= pad_len <= 16:
                dec = dec[:-pad_len]
            return dec.decode("utf-8", errors="ignore")
        except Exception:
            return ""

    def extract_from_chromium_family(self) -> Dict[str, str]:
        """Extract cookies from Chrome, Brave, Arc, Edge, Chromium, Opera."""
        if not HAS_CRYPTO:
            return {}

        found_cookies: Dict[str, str] = {}
        system = platform.system()

        targets = [
            ("Google Chrome", "Chrome Safe Storage", "~/Library/Application Support/Google/Chrome/*/Cookies"),
            ("Google Chrome", "Chrome Safe Storage", "~/Library/Application Support/Google/Chrome/*/Network/Cookies"),
            ("Arc", "Arc Safe Storage", "~/Library/Application Support/Arc/User Data/*/Cookies"),
            ("Arc", "Arc Safe Storage", "~/Library/Application Support/Arc/User Data/*/Network/Cookies"),
            ("Brave", "Brave Safe Storage", "~/Library/Application Support/BraveSoftware/Brave-Browser/*/Cookies"),
            ("Brave", "Brave Safe Storage", "~/Library/Application Support/BraveSoftware/Brave-Browser/*/Network/Cookies"),
            ("Edge", "Microsoft Edge Safe Storage", "~/Library/Application Support/Microsoft Edge/*/Cookies"),
            ("Edge", "Microsoft Edge Safe Storage", "~/Library/Application Support/Microsoft Edge/*/Network/Cookies"),
            ("Chromium", "Chromium Safe Storage", "~/Library/Application Support/Chromium/*/Cookies"),
            ("Chromium", "Chromium Safe Storage", "~/Library/Application Support/Chromium/*/Network/Cookies"),
        ]

        for app_name, service_name, path_pattern in targets:
            key = None
            if system == "Darwin":
                key = self._get_macos_keychain_password(service_name)

            for db_path in glob.glob(os.path.expanduser(path_pattern)):
                if not os.path.exists(db_path):
                    continue
                tmp_dir = tempfile.mkdtemp()
                tmp_db = os.path.join(tmp_dir, "Cookies")
                try:
                    shutil.copy2(db_path, tmp_db)
                    conn = sqlite3.connect(tmp_db)
                    cur = conn.cursor()
                    cur.execute(
                        "SELECT name, encrypted_value, value FROM cookies WHERE host_key LIKE '%oreilly.com%' "
                        "AND name IN ('orm-jwt', 'sessionid', 'groot_sessionid', 'orm-rt', '_safari_session')"
                    )
                    for name, enc_val, plain_val in cur.fetchall():
                        val = plain_val
                        if not val and enc_val and key:
                            val = self._decrypt_chromium_cookie(enc_val, key)
                        if val and name not in found_cookies:
                            found_cookies[name] = val
                    conn.close()
                except Exception:
                    pass
                finally:
                    shutil.rmtree(tmp_dir, ignore_errors=True)

        return found_cookies

    def extract_from_browser_cookie3(self) -> Dict[str, str]:
        """Fallback extractor using browser_cookie3."""
        if not HAS_BROWSER_COOKIE3:
            return {}

        found_cookies: Dict[str, str] = {}
        browser_loaders = [
            ("chrome", getattr(browser_cookie3, "chrome", None)),
            ("firefox", getattr(browser_cookie3, "firefox", None)),
            ("brave", getattr(browser_cookie3, "brave", None)),
            ("edge", getattr(browser_cookie3, "edge", None)),
            ("safari", getattr(browser_cookie3, "safari", None)),
            ("arc", getattr(browser_cookie3, "arc", None)),
            ("opera", getattr(browser_cookie3, "opera", None)),
        ]

        for name, func in browser_loaders:
            if not func:
                continue
            try:
                cj = func(domain_name="oreilly.com")
                for c in cj:
                    if c.name in ["orm-jwt", "sessionid", "groot_sessionid", "orm-rt"] and c.value:
                        if c.name not in found_cookies:
                            found_cookies[c.name] = c.value
            except Exception:
                pass

        return found_cookies

    def scan_all_browsers(self) -> Tuple[Optional[str], Dict[str, str]]:
        """Scan all available browsers (Kindle, Firefox, Chrome, etc.) for valid credentials."""
        # 0. Check Kindle native browser storage if on Kindle device
        if KindleIntegration.is_kindle():
            kindle_cookies = KindleIntegration.extract_kindle_browser_cookies()
            jwt = kindle_cookies.get("orm-jwt")
            if jwt and self.validate_token(jwt, kindle_cookies):
                return jwt, kindle_cookies
            elif kindle_cookies and self.validate_token("", kindle_cookies):
                return None, kindle_cookies

        # 1. Try Firefox family
        cookies = self.extract_from_firefox_family()
        jwt = cookies.get("orm-jwt")
        if jwt and self.validate_token(jwt, cookies):
            return jwt, cookies

        # 2. Try Chromium family
        chrom_cookies = self.extract_from_chromium_family()
        for k, v in chrom_cookies.items():
            if k not in cookies:
                cookies[k] = v
        jwt = cookies.get("orm-jwt")
        if jwt and self.validate_token(jwt, cookies):
            return jwt, cookies

        # 3. Try browser_cookie3
        bc3_cookies = self.extract_from_browser_cookie3()
        for k, v in bc3_cookies.items():
            if k not in cookies:
                cookies[k] = v
        jwt = cookies.get("orm-jwt")
        if jwt and self.validate_token(jwt, cookies):
            return jwt, cookies

        # If any cookie combination is valid
        if cookies and self.validate_token(jwt or "", cookies):
            return jwt, cookies

        return None, {}

    def get_valid_auth(self, auto_open_browser: bool = True) -> Tuple[str, Dict[str, str]]:
        """Get valid auth tokens from config, browser, or interactive login prompt."""
        cfg = self.load_config()
        auth = cfg.get("auth", {})
        jwt = auth.get("jwt_token", "")
        cookies = auth.get("cookies", {})

        # Step 1: Validate existing token in config
        if jwt and self.validate_token(jwt, cookies):
            return jwt, cookies

        # Step 2: Auto-scan installed browsers (including Kindle native browser)
        detected_jwt, detected_cookies = self.scan_all_browsers()
        if detected_jwt or (detected_cookies and self.validate_token("", detected_cookies)):
            jwt_final = detected_jwt or detected_cookies.get("orm-jwt", "")
            self.save_config(jwt_final, detected_cookies)
            return jwt_final, detected_cookies

        # Step 3: If no active session found, assist the user
        if auto_open_browser:
            if KindleIntegration.is_kindle():
                print("\n[!] Nenhuma sessão ativa da O'Reilly encontrada no Kindle.")
                print("[*] Abrindo o navegador do Kindle na página de login da O'Reilly...")
                KindleIntegration.open_browser("https://learning.oreilly.com/home/")
                input("[*] Após fazer login no navegador do Kindle e fechar/voltar ao app, pressione [ENTER] aqui...")
            else:
                print("\n[!] Nenhuma sessão ativa da O'Reilly encontrada no seu navegador.")
                print("[*] Abrindo a página de login da O'Reilly no seu navegador padrão...")
                KindleIntegration.open_browser("https://learning.oreilly.com/home/")
                input("[*] Após fazer login no navegador, pressione [ENTER] aqui para detectar automaticamente...")
            
            # Re-scan after user logged in
            detected_jwt, detected_cookies = self.scan_all_browsers()
            if detected_jwt or detected_cookies:
                jwt_final = detected_jwt or detected_cookies.get("orm-jwt", "")
                self.save_config(jwt_final, detected_cookies)
                return jwt_final, detected_cookies

        raise PermissionError(
            "Não foi possível autenticar na O'Reilly. Certifique-se de que está logado no navegador "
            "em https://learning.oreilly.com ou atualize as credenciais no config.json."
        )
