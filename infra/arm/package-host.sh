#!/bin/sh
# Run from the repository root after bootJar. No .env or database files are packaged.
set -eu
umask 077
output=${1:?provide an unused output path for the archive}
jar=services/api/build/libs/pokeailday-api-0.1.0-SNAPSHOT.jar
test -s "$jar"
if [ -e "$output" ]; then
    echo "Archive exists. Choose a new path." >&2
    exit 1
fi
# Prevent local extended attributes from entering a Linux release.
COPYFILE_DISABLE=1 tar -czf "$output" "$jar" \
    infra/arm/compose.yaml infra/arm/compose.host.yaml \
    infra/arm/nginx.conf.template infra/arm/host.sh
shasum -a 256 "$output"
