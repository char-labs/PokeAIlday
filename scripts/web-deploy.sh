#!/bin/sh
# Builds the web locally (with the restored private artwork) and deploys it to Vercel production.
# Pushing to main does not deploy; the project's Root Directory is apps/web, so this runs from the repo root.
# Owner only: needs `npx vercel login`. Run only when a deploy was asked for.
set -eu

ROOT=$(git rev-parse --show-toplevel)
cd "$ROOT"
VERCEL=${VERCEL:-"npx -y vercel@latest"}
FEED=apps/web/public/releases/latest.json
APPCAST=apps/web/public/releases/appcast.xml
HOSTS="pokeailday.com pokeailday.vercel.app"
POLL_SECONDS=10
POLL_TRIES=60
GITIGNORE_WAS_CLEAN=$(git diff --quiet -- .gitignore && echo yes || echo no)

cleanup() {
  rm -rf .vercel apps/web/.vercel .env.local apps/web/.env.local
  # `vercel link` creates apps/web/.gitignore and appends to the root .gitignore; undo only its own edits.
  if [ -f apps/web/.gitignore ] && ! git ls-files --error-unmatch apps/web/.gitignore >/dev/null 2>&1; then
    rm -f apps/web/.gitignore
  fi
  if [ "$GITIGNORE_WAS_CLEAN" = yes ]; then git checkout -- .gitignore; fi
}
trap cleanup EXIT

# Waits until every host serves the committed file at /releases/<name>.
wait_for_release_file() {
  name=$1 file=$2 tries=0
  for host in $HOSTS; do
    until curl -fsS "https://$host/releases/$name" | cmp -s - "$file"; do
      tries=$((tries + 1))
      if [ "$tries" -ge "$POLL_TRIES" ]; then
        echo "web-deploy: $host still does not serve the committed $name" >&2
        return 1
      fi
      sleep "$POLL_SECONDS"
    done
    echo "web-deploy: $host serves the committed $name"
  done
}

make private-assets
# `vercel whoami` reported "Logged out" after a successful login (2026-11-19), so link is the login check.
if ! $VERCEL link --yes --project pokeailday --scope ybchars-projects </dev/null; then
  echo "web-deploy: could not link the Vercel project. Log in with: npx vercel login" >&2
  exit 1
fi
$VERCEL pull --yes --environment=production </dev/null
python3 scripts/web-analytics.py $VERCEL build --prod </dev/null
BUILT_FEED=$(find .vercel/output apps/web/.vercel/output -path '*/static/releases/latest.json' 2>/dev/null || true)
if [ -z "$BUILT_FEED" ] || [ "$(printf '%s\n' "$BUILT_FEED" | wc -l)" -ne 1 ]; then
  echo "web-deploy: expected one built releases/latest.json, found: ${BUILT_FEED:-none}" >&2
  exit 1
fi

python3 scripts/web-analytics.py verify "$(dirname "$(dirname "$BUILT_FEED")")"

# The download buttons must link the DMG committed in landing-page.tsx. A local apps/web/.env.production
# once set POKEAILDAY_DMG_URL to v0.1.0, so this deploy sent new players to v0.1.0 (2026-12-04).
DMG_URL=$(grep -oE 'https://github\.com/[^"]+\.dmg' apps/web/src/app/landing-page.tsx | head -n 1)
BUILT_DMGS=$(grep -rhoE 'https://github\.com/[^"\\ ]+\.dmg' "$(dirname "$(dirname "$BUILT_FEED")")" --include='*.html' | sort -u)
if [ -z "$DMG_URL" ] || [ "$BUILT_DMGS" != "$DMG_URL" ]; then
  echo "web-deploy: the built page links ${BUILT_DMGS:-no DMG}, expected ${DMG_URL:-the landing-page.tsx DMG}." >&2
  echo "web-deploy: check POKEAILDAY_DMG_URL in your shell and apps/web/.env*." >&2
  exit 1
fi

# A new appcast goes live under the current latest.json first. Apps only start Sparkle after latest.json
# names a newer build, so they are never sent to a build the appcast does not list yet (0.3.1, 2026-12-02).
if ! curl -fsS https://pokeailday.com/releases/appcast.xml | cmp -s - "$APPCAST"; then
  curl -fsS https://pokeailday.com/releases/latest.json -o "$BUILT_FEED"
  python3 -c 'import json, sys; json.load(open(sys.argv[1]))' "$BUILT_FEED"
  echo "web-deploy: publishing the new appcast.xml under the live latest.json"
  $VERCEL deploy --prebuilt --prod </dev/null
  wait_for_release_file appcast.xml "$APPCAST" || {
    echo "web-deploy: stopped before publishing latest.json; rerun make web-deploy" >&2
    exit 1
  }
  cp "$FEED" "$BUILT_FEED"
fi
$VERCEL deploy --prebuilt --prod </dev/null

status=0
wait_for_release_file latest.json "$FEED" || status=1
code=$(curl -s -o /dev/null -w '%{http_code}' https://pokeailday.vercel.app/)
# Networks that block pokeailday.com still open the page here (spec 2026-11-24-update-feed-fallback-host).
[ "$code" = 200 ] || { echo "web-deploy: pokeailday.vercel.app/ returned $code, expected 200" >&2; status=1; }
exit $status
