#!/bin/sh
# Builds the web locally (with the restored private artwork) and deploys it to Vercel production.
# Pushing to main does not deploy; the project's Root Directory is apps/web, so this runs from the repo root.
# Owner only: needs `npx vercel login`. Run only when a deploy was asked for.
set -eu

ROOT=$(git rev-parse --show-toplevel)
cd "$ROOT"
VERCEL="npx -y vercel@latest"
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

make private-assets
# `vercel whoami` reported "Logged out" after a successful login (2026-11-19), so link is the login check.
if ! $VERCEL link --yes --project pokeailday --scope ybchars-projects </dev/null; then
  echo "web-deploy: could not link the Vercel project. Log in with: npx vercel login" >&2
  exit 1
fi
$VERCEL pull --yes --environment=production </dev/null
$VERCEL build --prod </dev/null
$VERCEL deploy --prebuilt --prod </dev/null

FEED=apps/web/public/releases/latest.json
status=0
for host in pokeailday.com pokeailday.vercel.app; do
  if curl -fsS "https://$host/releases/latest.json" | cmp -s - "$FEED"; then
    echo "web-deploy: $host serves the committed latest.json"
  else
    echo "web-deploy: $host latest.json differs from $FEED (CDN may still be updating)" >&2
    status=1
  fi
done
code=$(curl -s -o /dev/null -w '%{http_code}' https://pokeailday.vercel.app/)
# Networks that block pokeailday.com still open the page here (spec 2026-11-24-update-feed-fallback-host).
[ "$code" = 200 ] || { echo "web-deploy: pokeailday.vercel.app/ returned $code, expected 200" >&2; status=1; }
exit $status
