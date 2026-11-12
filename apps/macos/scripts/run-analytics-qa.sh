#!/bin/zsh
set -euo pipefail

if (( $# != 1 )) || [[ ! -x "$1/Contents/MacOS/PokeAIlday" ]]; then
  print -u2 "Usage: $0 /path/to/PokeAIlday.app"
  exit 2
fi

qa_home=$(mktemp -d "${TMPDIR:-/tmp}/pokeailday-analytics-qa.XXXXXX")
mkdir -p "$qa_home/Library/"{"Application Support",Caches,Preferences}
print "QA home: $qa_home"
exec env CFFIXED_USER_HOME="$qa_home" POKEAILDAY_ANALYTICS_QA=1 "$1/Contents/MacOS/PokeAIlday"
