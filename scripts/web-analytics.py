"""Supply the existing public project setting only to the static production build."""
import hashlib
import os
from pathlib import Path
import re
import sys

from release_analytics import PROJECT_TOKEN_SHA256

key = "NEXT_PUBLIC_POKEAILDAY_MIXPANEL_TOKEN"
token = os.environ.get(key, "").strip()
if not token:
    config = Path("build/analytics.xcconfig")
    if not config.is_file():
        config = Path.home() / "Library/Application Support/PokeAIlday-release/analytics.xcconfig"
    if config.is_file():
        match = re.search(r"(?m)^\s*POKEAILDAY_MIXPANEL_TOKEN_RELEASE\s*=\s*(\S+)", config.read_text())
        if match:
            token = match[1]
if hashlib.sha256(token.encode()).hexdigest() != PROJECT_TOKEN_SHA256:
    sys.exit(f"Missing or incorrect {key}. Check the production analytics configuration.")

if sys.argv[1] == "verify":
    chunks = (Path(sys.argv[2]) / "_next/static").rglob("*.js")
    for chunk in chunks:
        source = chunk.read_text()
        if "web_page_viewed" in source and "download_clicked" in source and token in source:
            break
    else:
        sys.exit("Web analytics missing from the built download component.")
else:
    os.environ[key] = token
    os.execvp(sys.argv[1], sys.argv[1:])
