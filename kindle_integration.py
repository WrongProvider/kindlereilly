import os
import sys
import glob
import sqlite3
import shutil
import tempfile
import subprocess
from typing import Dict, Optional

class KindleIntegration:
    """Helper utilities for Kindle OS environment (LIPC, Framebuffer, Mesquite Browser, KOReader)."""

    KINDLE_COOKIE_PATHS = [
        "/var/local/mesquite/browser/cookies.db",
        "/var/local/mesquite/browser/cookies.sqlite",
        "/var/local/mesquite/cookies.db",
        "/var/local/browser/cookies.sqlite",
        "/var/local/browser/cookies.db",
        "/var/local/mesquite/shared/cookies.sqlite",
        "/var/local/mesquite/browser/cookies.txt"
    ]

    KOREADER_LAUNCH_PATHS = [
        "/mnt/us/koreader/koreader.sh",
        "/mnt/base-us/koreader/koreader.sh",
        "/mnt/us/extensions/koreader/koreader.sh"
    ]

    @staticmethod
    def is_kindle() -> bool:
        """Check if currently executing on a Kindle hardware device."""
        return (
            os.path.exists("/etc/kobo-release") or
            os.path.exists("/etc/version.txt") or
            os.path.exists("/mnt/us/documents") or
            shutil.which("lipc-set-prop") is not None
        )

    @classmethod
    def open_browser(cls, url: str = "https://learning.oreilly.com") -> bool:
        """Launch the Kindle native WebKit/Mesquite browser to the given URL."""
        if not cls.is_kindle():
            # Fallback on PC/Mac
            import webbrowser
            return webbrowser.open(url)

        commands = [
            # Standard Lab126 appmgrd start browser URI
            ["lipc-set-prop", "-s", "com.lab126.appmgrd", "start", f"app://com.lab126.browser?url={url}"],
            # Alternative direct browser launch
            ["lipc-set-prop", "-s", "com.lab126.browser", "launchBrowser", url],
            # Mesquite direct command
            ["/usr/bin/mesquite", f"--url={url}"]
        ]

        for cmd in commands:
            if shutil.which(cmd[0]):
                try:
                    subprocess.run(cmd, check=True, timeout=5)
                    return True
                except Exception:
                    continue
        return False

    @classmethod
    def extract_kindle_browser_cookies(cls) -> Dict[str, str]:
        """Extract O'Reilly cookies from Kindle native browser database."""
        found_cookies: Dict[str, str] = {}

        for db_path in cls.KINDLE_COOKIE_PATHS:
            if not os.path.exists(db_path):
                continue

            # Check if it's SQLite DB
            if db_path.endswith((".db", ".sqlite")):
                tmp_dir = tempfile.mkdtemp()
                tmp_db = os.path.join(tmp_dir, "cookies.db")
                try:
                    shutil.copy2(db_path, tmp_db)
                    conn = sqlite3.connect(tmp_db)
                    cur = conn.cursor()
                    
                    # Try common Kindle WebKit cookie table names
                    for table in ["cookies", "moz_cookies"]:
                        try:
                            cur.execute(
                                f"SELECT name, value FROM {table} WHERE (host LIKE '%oreilly.com%' OR domain LIKE '%oreilly.com%') "
                                "AND name IN ('orm-jwt', 'sessionid', 'groot_sessionid', 'orm-rt', '_safari_session')"
                            )
                            for name, val in cur.fetchall():
                                if val and name not in found_cookies:
                                    found_cookies[name] = val
                        except sqlite3.OperationalError:
                            continue
                    conn.close()
                except Exception:
                    pass
                finally:
                    shutil.rmtree(tmp_dir, ignore_errors=True)

            # Check if it's Netscape cookies.txt format
            elif db_path.endswith(".txt"):
                try:
                    with open(db_path, "r", encoding="utf-8", errors="ignore") as f:
                        for line in f:
                            if "oreilly.com" in line and not line.startswith("#"):
                                parts = line.strip().split("\t")
                                if len(parts) >= 7:
                                    c_name, c_val = parts[5], parts[6]
                                    if c_name in ["orm-jwt", "sessionid", "groot_sessionid", "orm-rt"]:
                                        found_cookies[c_name] = c_val
                except Exception:
                    pass

        return found_cookies

    @classmethod
    def launch_in_koreader(cls, epub_path: str) -> bool:
        """Launch KOReader with the specified EPUB file on Kindle."""
        abs_epub = os.path.abspath(epub_path)
        
        # Check running environment
        for koreader_sh in cls.KOREADER_LAUNCH_PATHS:
            if os.path.exists(koreader_sh) and os.access(koreader_sh, os.X_OK):
                try:
                    # Stop framework if needed or run koreader script directly
                    subprocess.Popen([koreader_sh, abs_epub], start_new_session=True)
                    return True
                except Exception as e:
                    print(f"[Error] Failed to launch KOReader at {koreader_sh}: {e}")
                    return False

        # If on Mac / PC (or KOReader is not in standard path), try system open
        if sys.platform == "darwin":
            subprocess.Popen(["open", abs_epub])
            return True
        elif sys.platform.startswith("linux"):
            if shutil.which("xdg-open"):
                subprocess.Popen(["xdg-open", abs_epub])
                return True
        return False
