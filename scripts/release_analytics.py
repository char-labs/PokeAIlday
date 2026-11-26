"""Check the effective macOS distribution project without logging the token."""

import hashlib
import plistlib
import sys
from pathlib import Path

PROJECT_TOKEN_SHA256 = "1a5b7c9e632118be4af9011a2c49c6e3f86e8cae9d90ef3348b8a6e634efa518"


def verify(app):
    with (app / "Contents/Info.plist").open("rb") as source:
        token = plistlib.load(source).get("PokeAIldayMixpanelToken")
    if not isinstance(token, str) or hashlib.sha256(token.encode()).hexdigest() != PROJECT_TOKEN_SHA256:
        raise ValueError("Release bundle has a missing or incorrect Mixpanel project token. "
                         "Set POKEAILDAY_MIXPANEL_TOKEN_RELEASE in build/analytics.xcconfig and rebuild.")


if __name__ == "__main__":
    try:
        verify(Path(sys.argv[1]))
    except (ValueError, OSError) as error:
        sys.exit(str(error))
